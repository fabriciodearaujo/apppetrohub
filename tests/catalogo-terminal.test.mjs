import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'

test('telas de compra, pedido e programação usam catálogo do terminal', () => {
  for (const file of ['circuito/criar-ordem.vue', 'vendas/pedidos.vue', 'vendas/nova.vue']) {
    const source = readFileSync(new URL('../app/pages/' + file, import.meta.url), 'utf8')
    assert.match(source, /useProdutosOperacao/)
    const { descriptor, errors } = parse(source)
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: file, id: file }).errors, [])
  }
})

test('catálogo Teixeira: quatro produtos, compra de composto, isolamento e histórico', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const t = '54f7f5f0-f19e-4cfd-b40e-202dda3cd14c'
  const outra = '00000000-0000-0000-0000-000000000001'
  const produto = n => `00000000-0000-0000-0001-${String(n).padStart(12, '0')}`
  try {
    await db.exec(`create role anon;create role authenticated;create schema auth;
      create function auth.uid() returns uuid language sql as $$ select '${outra}'::uuid $$;
      create function usuario_ativo() returns boolean language sql as $$ select current_setting('test.ativo',true)='sim' $$;
      create function escopo_terminal(uuid) returns boolean language sql as $$ select $1='${t}'::uuid $$;
      create table terminais(id uuid primary key,nome text,ativo boolean,modo_produtos_compostos text);
      create table produtos(id uuid primary key,nome text,ativo boolean,permite_compra boolean,permite_venda boolean,permite_transferencia boolean);
      create table ordens(id uuid primary key,terminal_id uuid,terminal_id_dest uuid,terminal_id_orig uuid);
      create table movimentacoes(id uuid primary key default gen_random_uuid(),produto_id uuid,tipo_op text,terminal_orig_id uuid,terminal_dest_id uuid,ordem_id uuid,status text);
      create table pedidos_venda(id uuid primary key default gen_random_uuid(),terminal_id uuid,itens jsonb,status text);
      create function validar_produto_por_operacao() returns trigger language plpgsql as $$ begin return new; end $$;
      create trigger movimentacoes_validar_produto_operacao before insert on movimentacoes for each row execute function validar_produto_por_operacao();
      insert into terminais values('${t}','TEIXEIRA DE FREITAS',true,'componentes_separados'),('${outra}','OUTRA BASE',true,'componentes_separados');
      insert into produtos values
      ('${produto(1)}','Gasolina C',true,false,true,false),('${produto(2)}','Etanol Hidratado',true,true,true,true),
      ('${produto(3)}','Diesel B S-10',true,false,true,false),('${produto(4)}','Diesel B S-500',true,false,true,false),
      ('${produto(5)}','Gasolina A',true,true,true,true);
      insert into movimentacoes(produto_id,tipo_op,terminal_orig_id,status) values('${produto(5)}','venda','${t}','historico');
      insert into pedidos_venda(terminal_id,itens,status) values('${t}','[{"produto_id":"${produto(5)}"}]','rascunho');
      set test.ativo='sim';`)
    await db.exec(readFileSync(new URL('../supabase/migrations/114_catalogo_comercial_por_terminal.sql', import.meta.url), 'utf8'))
    assert.equal((await db.query('select count(*) n from listar_produtos_operacao($1,$2)', [t, 'compra'])).rows[0].n, 4)
    assert.equal((await db.query('select count(*) n from listar_produtos_operacao($1,$2)', [t, 'venda'])).rows[0].n, 4)
    const insert = (pid, tipo, terminal) => db.query('insert into movimentacoes(produto_id,tipo_op,terminal_orig_id,terminal_dest_id) values($1,$2,$3,$3)', [pid, tipo, terminal])
    await insert(produto(1), 'compra', t)
    await insert(produto(4), 'venda', t)
    await assert.rejects(insert(produto(5), 'compra', t), /não disponível/)
    await assert.rejects(insert(produto(5), 'venda', t), /não disponível/)
    await insert(produto(5), 'compra', outra)
    await insert(produto(5), 'venda', outra)
    await assert.rejects(insert(produto(1), 'compra', outra), /não disponível/)
    await assert.rejects(db.exec(`insert into pedidos_venda(terminal_id,itens) values('${t}','[{"produto_id":"${produto(5)}"}]')`), /não disponível/)
    await db.exec(`update pedidos_venda set status='cancelado',itens=itens; update movimentacoes set status='liberado',produto_id=produto_id where status='historico'`)
    await assert.rejects(db.exec(`update movimentacoes set terminal_orig_id='${t}' where tipo_op='venda' and terminal_orig_id='${outra}'`), /não disponível/)
    assert.equal((await db.query('select modo_produtos_compostos modo from terminais where id=$1', [t])).rows[0].modo, 'produto_misturado')
    assert.equal((await db.query('select modo_produtos_compostos modo from terminais where id=$1', [outra])).rows[0].modo, 'componentes_separados')
    await db.exec('set role authenticated')
    assert.equal((await db.query('select count(*) n from listar_produtos_operacao($1,$2)', [t, 'compra'])).rows[0].n, 4)
    await assert.rejects(db.query('select * from listar_produtos_operacao($1,$2)', [outra, 'venda']), /não autorizado/)
    await assert.rejects(db.exec('delete from terminal_produtos_comerciais'), /permission denied/)
    await db.exec('set test.ativo=\'nao\'')
    await assert.rejects(db.query('select * from listar_produtos_operacao($1,$2)', [t, 'venda']), /não autorizado/)
  } finally { await db.close() }
})
