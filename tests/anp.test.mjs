import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync, existsSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'

const arquivo = path => new URL('../' + path, import.meta.url)
const ler = path => readFileSync(arquivo(path), 'utf8')

test('integração ANP removida das telas e do servidor', () => {
  for (const path of ['app/components/ConsultaAnp.vue', 'app/components/HistoricoAnp.vue', 'app/utils/anp.ts', 'server/api/anp/consulta.post.ts']) assert.equal(existsSync(arquivo(path)), false)
  for (const path of ['app/components/ClienteBusca.vue', 'app/pages/circuito/criar-ordem.vue', 'app/pages/circuito/ordem/[id].vue', 'app/pages/vendas/nova.vue']) {
    const source = ler(path)
    assert.doesNotMatch(source, /ConsultaAnp|HistoricoAnp|consultar-anp|consultarAnp/)
    const { descriptor, errors } = parse(source)
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: path, id: path }).errors, [])
  }
})

test('desativação ANP preserva histórico e impede novos vínculos', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const uid = '00000000-0000-0000-0000-000000000001'
  const cid = '00000000-0000-0000-0000-000000000002'
  try {
    await db.exec(`create role anon; create role authenticated; create role service_role bypassrls; create schema auth;
      create function auth.uid() returns uuid language sql as $$ select '${uid}'::uuid $$;
      create function usuario_ativo() returns boolean language sql as $$ select true $$;
      create function is_admin() returns boolean language sql as $$ select false $$;
      create table usuarios(id uuid primary key); insert into usuarios values('${uid}');
      create table clientes(id uuid primary key,documento text); insert into clientes values('${cid}','64330988000130');
      create table movimentacoes(id uuid primary key default gen_random_uuid(),tipo_op text,cliente text);`)
    await db.exec(ler('supabase/migrations/118_consultas_anp.sql'))
    const consulta = (await db.query(`insert into anp_consultas(usuario_id,cliente_id,cliente_referencia,cnpj,resultado)
      values($1,$2,'1 - Posto','64330988000130','{}') returning id`, [uid, cid])).rows[0].id
    const anterior = (await db.query('insert into movimentacoes(tipo_op,cliente) values(\'venda\',\'1 - Posto\') returning id,anp_consulta_id')).rows[0]
    assert.equal(anterior.anp_consulta_id, consulta)
    await db.exec(ler('supabase/migrations/119_desativar_integracao_anp.sql'))
    assert.equal((await db.query('select count(*)::int n from anp_consultas')).rows[0].n, 1)
    assert.equal((await db.query('select anp_consulta_id from movimentacoes where id=$1', [anterior.id])).rows[0].anp_consulta_id, consulta)
    const nova = (await db.query('insert into movimentacoes(tipo_op,cliente,anp_consulta_id) values(\'venda\',\'1 - Posto\',$1) returning id,anp_consulta_id', [consulta])).rows[0]
    assert.equal(nova.anp_consulta_id, null)
    await db.query('update movimentacoes set anp_consulta_id=$1 where id=$2', [consulta, nova.id])
    assert.equal((await db.query('select anp_consulta_id from movimentacoes where id=$1', [nova.id])).rows[0].anp_consulta_id, null)
  } finally {
    await db.close()
  }
})
