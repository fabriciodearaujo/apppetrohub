import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import ts from 'typescript'
import { ref } from 'vue'
import { ordemDisponivelNoCircuito } from '../app/utils/circuito.ts'
import { hojeOperacional, intervaloDiaOperacional } from '../app/utils/extratoTanque.ts'

test('venda futura fica fora do circuito até a data escolhida, sem alterar compras', () => {
  assert.equal(ordemDisponivelNoCircuito({ tipo: 'venda', data_ordem: '2026-11-06' }, '2026-11-05'), false)
  assert.equal(ordemDisponivelNoCircuito({ tipo: 'venda', data_ordem: '2026-11-06' }, '2026-11-06'), true)
  assert.equal(ordemDisponivelNoCircuito({ tipo: 'venda', data_ordem: '2026-11-05' }, '2026-11-06'), true)
  assert.equal(ordemDisponivelNoCircuito({ tipo: 'compra', data_ordem: '2026-11-06' }, '2026-11-05'), true)
})

test('consulta explícita de amanhã exibe a venda sem antecipá-la no circuito de hoje', () => {
  const venda = { tipo: 'venda', data_ordem: '2026-11-06' }
  assert.equal(ordemDisponivelNoCircuito(venda, '2026-11-05', '2026-11-06'), true)
  assert.equal(ordemDisponivelNoCircuito(venda, '2026-11-05', '2026-11-05'), false)
  assert.equal(ordemDisponivelNoCircuito(venda, '2026-11-05', '2026-11-07'), false)
})

test('agendamento considera o dia de Brasília, não a virada UTC', () => {
  assert.equal(hojeOperacional(new Date('2026-11-06T02:59:59Z')), '2026-11-05')
  assert.equal(hojeOperacional(new Date('2026-11-06T03:00:00Z')), '2026-11-06')
  assert.deepEqual(intervaloDiaOperacional('2026-11-06'), { inicio: '2026-11-06T03:00:00.000Z', fim: '2026-11-07T03:00:00.000Z' })
})

test('tela aberta acompanha a virada do dia e preserva consulta histórica', () => {
  const source = readFileSync(new URL('../app/composables/useDataCircuito.ts', import.meta.url), 'utf8')
    .replace(/^import .*\r?\n/gm, '').replace('export function', 'function')
  const js = ts.transpileModule(source + '\nreturn useDataCircuito;', { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText
  let dia = '2026-11-05'
  let tick, cleanup
  const usar = new Function('ref', 'hojeOperacional', 'onMounted', 'onBeforeUnmount', 'setInterval', 'clearInterval', 'window', js)(
    ref, () => dia, fn => fn(), (fn) => { cleanup = fn }, (fn) => {
      tick = fn
      return 1
    }, () => {}, { addEventListener() {}, removeEventListener() {} }
  )
  const estado = usar()
  dia = '2026-11-06'
  tick()
  assert.equal(estado.hoje.value, dia)
  assert.equal(estado.dataFiltro.value, dia)
  estado.dataFiltro.value = '2026-11-01'
  dia = '2026-11-07'
  tick()
  assert.equal(estado.hoje.value, dia)
  assert.equal(estado.dataFiltro.value, '2026-11-01')
  cleanup()
})

test('kanban, radar e acompanhamento aplicam a mesma disponibilidade', () => {
  for (const path of ['visao-geral.vue', 'radar.vue', 'acompanhamento/[status].vue']) {
    const source = readFileSync(new URL('../app/pages/circuito/' + path, import.meta.url), 'utf8')
    assert.match(source, /ordemDisponivelNoCircuito\(\w+, hoje\.value, dataFiltro\.value\)/)
    assert.match(source, /useDataCircuito\(/)
    assert.match(source, /\.eq\('data_ordem', dataFiltro.value\)/)
  }
})
