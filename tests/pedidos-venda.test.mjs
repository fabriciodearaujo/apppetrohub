import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'
import { conferirProgramacaoPedido, statusPedido } from '../app/utils/pedidosVenda.ts'

test('templates de pedidos e conferência compilam', () => {
  for (const arquivo of ['pages/vendas/pedidos.vue', 'pages/vendas/nova.vue', 'components/PedidoConferenciaOrdem.vue']) {
    const { descriptor, errors } = parse(readFileSync(new URL('../app/' + arquivo, import.meta.url), 'utf8'))
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: arquivo, id: arquivo }).errors, [])
  }
})

test('conferência agrega bocas, preserva saldo e bloqueia divergências', () => {
  const p = { id: 'p', numero: 1, terminal_id: 't', cliente: 'Cliente', status: 'confirmado', itens: [{ produto_id: 'g', aditivado: false, quantidade: 10000 }] }
  const b = { pedido_id: 'p', cliente: 'Cliente', produto_id: 'g', aditivado: false, quantidade_amb: 5000 }
  const conferir = (bocas, aloc = []) => conferirProgramacaoPedido(bocas, [p], aloc, 't')
  assert.equal(conferir([b, b]), null)
  assert.match(conferir([b, b, b]), /excede/)
  assert.match(conferir([{ ...b, cliente: 'Outro' }]), /Cliente/)
  assert.match(conferir([{ ...b, aditivado: true }]), /aditivação/)
  assert.match(conferir([{ ...b, produto_id: 'd' }]), /Produto/)
  const aloc = [{ pedido_id: 'p', produto_id: 'g', aditivado: false, quantidade: 6000 }]
  assert.match(conferir([b], aloc), /excede/)
  assert.equal(statusPedido(p, aloc), 'Parcialmente programado')
})

test('banco: pedidos, revisões, programação atômica, saldo e RLS', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const u = '00000000-0000-0000-0000-000000000001'
  const t = '00000000-0000-0000-0000-000000000002'
  const g = '00000000-0000-0000-0000-000000000003'
  try {
    await db.exec(`create role anon; create role authenticated; create schema auth;
      create function auth.uid() returns uuid language sql as $$ select nullif(current_setting('test.uid',true),'')::uuid $$;
      create table usuarios(id uuid primary key,nome text);
      create table terminais(id uuid primary key,nome text,ativo boolean);
      create table produtos(id uuid primary key,ativo boolean,permite_venda boolean);
      create table aditivo_regras(produto_id uuid,ativo boolean,padrao_aditivado boolean);
      create table cards(tipo text,titulo text,sessao text,descricao text,icone text,ordem int);
      create table card_tabela(card_tipo text,tabela text);
      create table ordens(id uuid primary key default gen_random_uuid());
      create table movimentacoes(id uuid primary key default gen_random_uuid(),ordem_id uuid,produto_id uuid,cliente text,qtd_faturada numeric,aditivado boolean,compartimentos jsonb,terminal_orig_id uuid,terminal_dest_id uuid,tipo_op text,status text);
      create table auditoria_eventos(usuario_id uuid,usuario_nome text,origem text,terminal_id uuid,terminal_nome text,tabela text,registro_id text,numero text,acao text,data_operacional text,antes jsonb,depois jsonb);
      create function usuario_ativo() returns boolean language sql as $$ select auth.uid() is not null $$;
      create function pode_escrever_tabela(text) returns boolean language sql as $$ select current_setting('test.permitido',true)='sim' $$;
      create function escopo_terminal(uuid) returns boolean language sql as $$ select $1='${t}'::uuid $$;
      create function criar_vendas_programadas_com_aditivacao(p_ordem jsonb,p_compartimentos jsonb)
      returns table(ordem_id uuid,n_controle bigint,produto_id uuid,movimentacao_id uuid) language plpgsql as $$
      declare c jsonb; oid uuid; mid uuid;
      begin
        for c in select value from jsonb_array_elements(p_compartimentos) loop
          if coalesce(c->>'nota_fiscal','')='' then raise exception 'NF obrigatória'; end if;
          if (c->>'quantidade_amb')::numeric<=0 then raise exception 'Quantidade inválida'; end if;
          insert into ordens default values returning id into oid;
          insert into movimentacoes(ordem_id,produto_id,cliente,qtd_faturada,aditivado,tipo_op)
          values(oid,(c->>'produto_id')::uuid,c->>'cliente',(c->>'quantidade_amb')::numeric,(c->>'aditivado')::boolean,'venda') returning id into mid;
          return query select oid,1::bigint,(c->>'produto_id')::uuid,mid;
        end loop;
      end $$;
      insert into usuarios values('${u}','Comercial'); insert into terminais values('${t}','Base',true); insert into produtos values('${g}',true,true);
      set test.uid='${u}'; set test.permitido='sim';`)
    await db.exec(readFileSync(new URL('../supabase/migrations/111_pedidos_venda.sql', import.meta.url), 'utf8'))
    const dados = { terminal_id: t, cliente: 'Cliente', data_prevista: '2026-11-05', status: 'rascunho', itens: [{ produto_id: g, aditivado: false, quantidade: 10000 }] }
    const salvar = async (d, id = null, rev = null) => (await db.query('select salvar_pedido_venda($1::jsonb,$2::uuid,$3::int) id', [JSON.stringify(d), id, rev])).rows[0].id
    const id = await salvar(dados)
    const boca = { pedido_id: id, produto_id: g, cliente: 'Cliente', aditivado: false, quantidade_amb: 4000, numero: 1, nota_fiscal: '123' }
    const programar = bocas => db.query('select * from criar_vendas_programadas_com_aditivacao($1::jsonb,$2::jsonb)', [JSON.stringify({ terminal_id: t, tipo_op: 'venda', sentido: 'saida' }), JSON.stringify(bocas)])
    await assert.rejects(programar([boca]), /confirmado/)
    await salvar({ ...dados, status: 'confirmado' }, id, 1)
    await assert.rejects(salvar({ ...dados, status: 'confirmado' }, id, 1), /outro usuário/)
    await assert.rejects(programar([{ ...boca, cliente: 'Errado' }]), /Cliente diverge/)
    await assert.rejects(programar([{ ...boca, aditivado: true }]), /aditivação diverge/)
    await programar([boca])
    await assert.rejects(programar([{ ...boca, quantidade_amb: 7000 }]), /excede/)
    await assert.rejects(salvar({ ...dados, status: 'confirmado', motivo: 'Revisão', itens: [{ produto_id: g, aditivado: false, quantidade: 3000 }] }, id, 2), /reduzir/)
    await assert.rejects(db.exec('update movimentacoes set cliente=\'Outro\''), /não pode/)
    await db.exec('update movimentacoes set status=\'liberado\'')
    await assert.rejects(programar([{ ...boca, quantidade_amb: 1000 }, { ...boca, numero: 2, quantidade_amb: 1000, nota_fiscal: '' }]), /NF/)
    assert.equal((await db.query('select count(*) n from pedidos_venda_programacoes')).rows[0].n, 1)
    await salvar({ ...dados, status: 'cancelado', motivo: 'Cliente cancelou saldo' }, id, 2)
    await assert.rejects(programar([boca]), /confirmado/)
    assert.equal((await db.query('select count(*) n from pedidos_venda_historico')).rows[0].n, 3)
    await db.exec('grant usage on schema auth to authenticated; set role authenticated')
    assert.equal((await db.query('select count(*) n from pedidos_venda')).rows[0].n, 1)
    await db.exec('set test.uid=\'\'')
    assert.equal((await db.query('select count(*) n from pedidos_venda')).rows[0].n, 0)
    await db.exec(`set test.uid='${u}'`)
    await assert.rejects(db.exec('delete from pedidos_venda_programacoes'), /permission denied/)
    await assert.rejects(db.query('select * from criar_vendas_programadas_sem_conferencia_interno($1,$2)', ['{}', '[]']), /permission denied/)
    await db.exec('reset role; set test.permitido=\'nao\'')
    await assert.rejects(salvar(dados), /Sem permissão/)
    // A migração de retirada libera programação direta e mantém vínculos antigos.
    await db.exec('alter table cards add column ativo boolean default true')
    await db.exec(readFileSync(new URL('../supabase/migrations/116_programacao_direta_sem_rascunhos.sql', import.meta.url), 'utf8'))
    await assert.rejects(programar([{ ...boca, pedido_id: undefined }]), /Sem permissão/)
    await db.exec('set test.permitido=\'sim\'')
    await programar([{ ...boca, pedido_id: undefined, cliente: 'Cliente direto' }])
    assert.equal((await db.query('select count(*) n from ordens')).rows[0].n, 2)
    assert.equal((await db.query('select count(*) n from pedidos_venda_programacoes')).rows[0].n, 1)
    await assert.rejects(programar([{ ...boca, pedido_id: undefined, nota_fiscal: '' }]), /NF/)
    await assert.rejects(programar([boca, boca]), /repetido/)
    await db.exec('set role authenticated')
    await assert.rejects(salvar(dados), /permission denied/)
  } finally { await db.close() }
})
