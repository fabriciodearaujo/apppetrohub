import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'
import { cnpjValido, interpretarAnp } from '../app/utils/anp.ts'

const ler = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8')
const cnpj = '64330988000130'
const instante = '2026-11-05T15:00:00Z'
test('CNPJ válido e respostas ANP nunca inventam liberação de venda', () => {
  assert.equal(cnpjValido(cnpj), true)
  for (const invalido of ['11111111111111', '64330988000131', '12345678901', '']) assert.equal(cnpjValido(invalido), false)
  assert.equal(interpretarAnp(null, cnpj, instante).estado, 'indisponivel')
  assert.equal(interpretarAnp({ succeeded: false, status: 200, data: [] }, cnpj, instante).estado, 'indisponivel')
  assert.equal(interpretarAnp({ succeeded: true, status: 200, data: [] }, cnpj, instante).estado, 'nao_encontrado')
  const dados = { succeeded: true, status: 200, data: [{ cnpj, statusSIGAF: '', autorizacao: 'PR/123', produtos: [{ produto: 'GASOLINA' }] }] }
  const resultado = interpretarAnp(dados, cnpj, instante)
  assert.equal(resultado.estado, 'encontrado')
  assert.match(resultado.mensagem, /Conferência necessária/)
  assert.deepEqual(resultado.produtos, ['GASOLINA'])
  for (const status of ['INTERDITADO', 'DESINTERDITADO']) {
    dados.data[0].statusSIGAF = status
    assert.equal(interpretarAnp(dados, cnpj, instante).statusSIGAF, status)
  }
  assert.equal(interpretarAnp(dados, '00000000000000', instante).estado, 'indisponivel')
  dados.data.push(dados.data[0])
  assert.equal(interpretarAnp(dados, cnpj, instante).estado, 'indisponivel')
})

test('componentes ANP compilam; servidor autentica, valida cadastro e limita chamadas', () => {
  for (const arquivo of ['app/components/ConsultaAnp.vue', 'app/components/HistoricoAnp.vue', 'app/components/ClienteBusca.vue', 'app/pages/circuito/ordem/[id].vue']) {
    const { descriptor, errors } = parse(ler(arquivo))
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: arquivo, id: arquivo }).errors, [])
  }
  const api = ler('server/api/anp/consulta.post.ts')
  assert.ok(api.indexOf('requireUser(event)') < api.indexOf('$fetch<unknown>'))
  assert.match(api, /cnpjValido\(cnpj\)/)
  assert.match(api, /timeout: 12_000, retry: 0, redirect: 'error'/)
  assert.match(api, /count \?\? 0\) >= 30/)
  assert.match(api, /mov.cliente !== referencia/)
  assert.match(api, /client.from\('movimentacoes'\)/)
})

test('auditoria ANP: vínculo recente correto, imutabilidade e RLS', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const u = '00000000-0000-0000-0000-000000000001'
  const outro = '00000000-0000-0000-0000-000000000002'
  const cid = '00000000-0000-0000-0000-000000000003'
  try {
    await db.exec(`create role anon; create role authenticated; create role service_role bypassrls; create schema auth;
      create function auth.uid() returns uuid language sql as $$ select current_setting('test.uid')::uuid $$;
      create function usuario_ativo() returns boolean language sql as $$ select true $$;
      create function is_admin() returns boolean language sql as $$ select coalesce(current_setting('test.admin',true),'')='sim' $$;
      create table usuarios(id uuid primary key); insert into usuarios values('${u}'),('${outro}');
      create table clientes(id uuid primary key,documento text); insert into clientes values('${cid}','${cnpj}');
      create table movimentacoes(id uuid primary key default gen_random_uuid(),tipo_op text,cliente text);
      set test.uid='${u}';`)
    await db.exec(ler('supabase/migrations/118_consultas_anp.sql'))
    const consulta = async (usuario, minutos = 0) => (await db.query(`insert into anp_consultas(usuario_id,cliente_id,cliente_referencia,cnpj,consultado_em,resultado)
      values($1,$2,'1 - Posto',$3,now()-make_interval(mins=>$4),'{}') returning id`, [usuario, cid, cnpj, minutos])).rows[0].id
    const vencida = await consulta(u, 20)
    const alheia = await consulta(outro)
    const mov = async (cliente = '1 - Posto', tipo = 'venda') => (await db.query('insert into movimentacoes(cliente,tipo_op,anp_consulta_id) values($1,$2,$3) returning id,anp_consulta_id', [cliente, tipo, alheia])).rows[0]
    assert.equal((await mov()).anp_consulta_id, null)
    const propria = await consulta(u)
    const venda = await mov()
    assert.equal(venda.anp_consulta_id, propria)
    assert.equal((await mov('Outro cliente')).anp_consulta_id, null)
    assert.equal((await mov('1 - Posto', 'compra')).anp_consulta_id, null)
    await db.query('update movimentacoes set anp_consulta_id=$1 where id=$2', [vencida, venda.id])
    assert.equal((await db.query('select anp_consulta_id from movimentacoes where id=$1', [venda.id])).rows[0].anp_consulta_id, propria)
    await db.query('update movimentacoes set cliente=\'Outro\' where id=$1', [venda.id])
    assert.equal((await db.query('select anp_consulta_id from movimentacoes where id=$1', [venda.id])).rows[0].anp_consulta_id, null)
    await db.exec('set role authenticated')
    assert.equal((await db.query('select count(*)::int n from anp_consultas')).rows[0].n, 2)
    await assert.rejects(db.exec('delete from anp_consultas'), /permission denied/)
    await assert.rejects(db.exec('insert into anp_consultas default values'), /permission denied/)
    await db.exec('set test.admin=\'sim\'')
    assert.equal((await db.query('select count(*)::int n from anp_consultas')).rows[0].n, 3)
  } finally {
    await db.close()
  }
})
