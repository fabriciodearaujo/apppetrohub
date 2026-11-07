import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'
import { referenciaCliente, formatarDocumento } from '../app/utils/clientes.ts'

test('referência distingue códigos e preserva zeros', () => {
  assert.equal(referenciaCliente({ codigo: '001', nome: 'CLIENTE' }), '001 - CLIENTE')
  assert.notEqual(referenciaCliente({ codigo: '1', nome: 'CLIENTE' }), referenciaCliente({ codigo: '2', nome: 'CLIENTE' }))
  assert.equal(formatarDocumento('01234567890'), '012.345.678-90')
})

test('seletor aceita texto livre e preserva a busca sem cadastrar automaticamente', () => {
  const source = readFileSync(new URL('../app/components/ClienteBusca.vue', import.meta.url), 'utf8')
  assert.match(source, /mode="autocomplete"/)
  assert.match(source, /value-key="value"/)
  assert.match(source, /@update:model-value="emit\('update:modelValue', \$event \?\? ''\)"/)
  assert.match(source, /client\.rpc\('buscar_clientes'/)
  assert.doesNotMatch(source, /\.insert\(/)
})
test('templates de consulta e seleção compilam', () => {
  for (const file of ['components/ClienteBusca.vue', 'pages/vendas/clientes.vue', 'pages/vendas/pedidos.vue', 'pages/circuito/criar-ordem.vue']) {
    const { descriptor, errors } = parse(readFileSync(new URL('../app/' + file, import.meta.url), 'utf8'))
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: file, id: file }).errors, [])
  }
})
test('busca SQL: código, nome, fantasia, documento, duplicidades e RLS', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  try {
    await db.exec(`create role anon;create role authenticated;
      create function usuario_ativo() returns boolean language sql as $$ select current_setting('test.ativo',true)='sim' $$;
      create function is_admin() returns boolean language sql as $$ select current_setting('test.admin',true)='sim' $$;
      create table cards(tipo text,titulo text,sessao text,descricao text,icone text,ordem int);`)
    await db.exec(readFileSync(new URL('../supabase/migrations/112_clientes_erp.sql', import.meta.url), 'utf8'))
    await db.exec(`insert into clientes(codigo,nome,nome_fantasia,documento) values ('01','POSTO SÃO JOSÉ','CASA AZUL','01234567890'),('02','POSTO SÃO JOSÉ','CENTRO','01234567890');
      set test.ativo='sim';set test.admin='nao';set role authenticated;`)
    const buscar = async q => (await db.query('select codigo from buscar_clientes($1)', [q])).rows
    assert.equal((await buscar('01'))[0].codigo, '01')
    assert.equal((await buscar('SAO JOSE')).length, 2)
    assert.equal((await buscar('são josé')).length, 2)
    assert.equal((await buscar('azul')).length, 1)
    assert.equal((await buscar('012.345.678-90')).length, 2)
    assert.equal((await buscar('')).length, 0)
    assert.equal((await buscar('%')).length, 0)
    await assert.rejects(db.exec('insert into clientes(codigo,nome) values(\'3\',\'Não autorizado\')'), /row-level security/)
    await db.exec('set test.ativo=\'nao\'')
    assert.equal((await buscar('01')).length, 0)
    await db.exec('reset role;set role anon')
    await assert.rejects(buscar('01'), /permission denied/)
  } finally { await db.close() }
})
