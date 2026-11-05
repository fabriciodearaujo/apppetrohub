import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

test('NF opcional somente na programação: isolamento, rollback e permissões', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const id = '00000000-0000-0000-0000-000000000001'
  try {
    await db.exec(`
      create role anon; create role authenticated; create schema auth;
      create function auth.uid() returns uuid language sql as $$ select '${id}'::uuid $$;
      create function usuario_ativo() returns boolean language sql as $$ select true $$;
      create function pode_escrever_tabela(text) returns boolean language sql as $$ select coalesce(current_setting('test.negado',true),'') <> 'sim' $$;
      create function escopo_terminal(uuid) returns boolean language sql as $$ select $1='${id}'::uuid $$;
      create table terminais(id uuid, ativo boolean); insert into terminais values('${id}',true);
      create table movimentacoes(id uuid default gen_random_uuid(), tipo_op text, nota_fiscal text);
      create table frota(id int);
      create function criar_ordens_por_alocacao(p_ordem jsonb,p_compartimentos jsonb)
      returns table(ordem_id uuid,n_controle bigint,produto_id uuid,movimentacao_id uuid)
      language plpgsql as $$ declare v_tipo text := p_ordem->>'tipo_op'; c jsonb; mid uuid; begin
  if v_tipo = 'venda' then
    if exists (
      select 1 from jsonb_array_elements(p_compartimentos) x where coalesce(x->>'nota_fiscal','') !~ '[^[:space:]]'
    ) then raise exception 'Informe a Nota Fiscal de cada compartimento da venda.'; end if;
  end if;
      for c in select value from jsonb_array_elements(p_compartimentos) loop
        if (c->>'quantidade')::numeric<=0 then raise exception 'Quantidade inválida'; end if;
        insert into movimentacoes(tipo_op,nota_fiscal) values(v_tipo,c->>'nota_fiscal') returning id into mid;
        return query select mid,1::bigint,mid,mid;
      end loop;
      end $$;
      create function criar_ordens_e_cadastrar_frota(p_ordem jsonb,p_compartimentos jsonb,p_frota jsonb)
      returns table(ordem_id uuid,n_controle bigint,produto_id uuid,movimentacao_id uuid)
      language plpgsql as $$ begin insert into frota values(1);
      return query select * from criar_ordens_por_alocacao(p_ordem,p_compartimentos); end $$;
    `)
    await db.exec(readFileSync(new URL('../supabase/migrations/117_nf_opcional_programacao.sql', import.meta.url), 'utf8'))
    await db.exec(`create trigger nf before insert or update of nota_fiscal,tipo_op on movimentacoes for each row execute function exigir_nota_fiscal_movimentacao();`)
    const ordem = { tipo_op: 'venda', sentido: 'saida', terminal_id: id }
    const call = (rpc, o = ordem, itens = [{ quantidade: 5000, nota_fiscal: '' }]) => db.query(`select * from ${rpc}($1::jsonb,$2::jsonb,'{}'::jsonb)`, [JSON.stringify(o), JSON.stringify(itens)])
    await assert.rejects(call('criar_ordens_e_cadastrar_frota'), /Nota Fiscal/)
    await call('programar_vendas_com_frota', ordem, [{ quantidade: 5000, nota_fiscal: '' }, { quantidade: 3000, nota_fiscal: '00592' }])
    assert.deepEqual((await db.query('select nota_fiscal from movimentacoes order by nota_fiscal nulls first')).rows.map(r => r.nota_fiscal), [null, '00592'])
    assert.equal((await db.query('select count(*)::int n from frota')).rows[0].n, 1)
    await assert.rejects(call('criar_ordens_e_cadastrar_frota'), /Nota Fiscal/)
    await assert.rejects(db.exec('insert into movimentacoes(tipo_op) values(\'compra\')'), /Nota Fiscal/)
    await assert.rejects(db.exec('update movimentacoes set nota_fiscal=\'\' where nota_fiscal=\'00592\''), /Nota Fiscal/)
    await assert.rejects(call('programar_vendas_com_frota', { ...ordem, tipo_op: 'compra' }), /Somente/)
    await assert.rejects(call('programar_vendas_com_frota', { ...ordem, terminal_id: null }), /Terminal/)
    await assert.rejects(call('programar_vendas_com_frota', ordem, [{ quantidade: 0 }]), /Quantidade/)
    assert.equal((await db.query('select count(*)::int n from frota')).rows[0].n, 1)
    await assert.rejects(call('criar_ordens_e_cadastrar_frota'), /Nota Fiscal/)
    await db.exec('set test.negado=\'sim\'')
    await assert.rejects(call('programar_vendas_com_frota'), /Sem permissão/)
  } finally {
    await db.close()
  }
})
