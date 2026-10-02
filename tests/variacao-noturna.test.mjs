import assert from 'node:assert/strict'
import test from 'node:test'
import { calcularVariacaoNoturna, deslocarDataISO, ocorreuNaNoite } from '../app/utils/variacaoNoturna.ts'

test('usa o fechamento do CACL como abertura da noite e a leitura da manhã como fechamento', () => {
  assert.equal(calcularVariacaoNoturna(56_506, 56_388, 0, 0), -118)
  assert.equal(calcularVariacaoNoturna(121_835, 121_750, 0, 0), -85)
  assert.equal(calcularVariacaoNoturna(123_407, 123_407, 0, 0), 0)
})

test('desconta entradas e saídas registradas entre as duas leituras', () => {
  assert.equal(calcularVariacaoNoturna(1_000, 1_100, 150, 50), 0)
  assert.equal(calcularVariacaoNoturna(1_000, 1_090, 150, 50), -10)
})

test('respeita o intervalo noturno em America/Sao_Paulo', () => {
  assert.equal(deslocarDataISO('2026-10-02', -1), '2026-10-01')
  assert.equal(ocorreuNaNoite('2026-10-01T23:00:00Z', '2026-10-01', '20:00:00', '2026-10-02', '06:00:00'), false)
  assert.equal(ocorreuNaNoite('2026-10-01T23:00:01Z', '2026-10-01', '20:00:00', '2026-10-02', '06:00:00'), true)
  assert.equal(ocorreuNaNoite('2026-10-02T09:00:00Z', '2026-10-01', '20:00:00', '2026-10-02', '06:00:00'), true)
  assert.equal(ocorreuNaNoite('2026-10-02T09:00:01Z', '2026-10-01', '20:00:00', '2026-10-02', '06:00:00'), false)
})
