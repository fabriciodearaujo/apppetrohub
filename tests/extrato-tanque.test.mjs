import assert from 'node:assert/strict'
import test from 'node:test'
import { hojeOperacional, intervaloDiaOperacional, montarExtratoDiario } from '../app/utils/extratoTanque.ts'
import { montarLinhasExtratoXlsx } from '../app/utils/extratoTanqueExportacao.ts'

const movimento = (id, data, entrada, saida, tipo = 'entrada') => ({
  id,
  data_mov: data,
  created_at: data,
  tipo_mov: tipo,
  entrada_vinte: entrada,
  saida_vinte: saida
})

test('extrato ordena movimentos e acumula saldo a 20 °C sem alterar os lançamentos', () => {
  const itens = [
    movimento('cacl', '2026-10-09T23:00:00Z', 0, 51, 'perda'),
    movimento('venda', '2026-10-09T19:00:00Z', 0, 8000, 'saida'),
    movimento('compra', '2026-10-09T15:00:00Z', 63000, 0)
  ]
  const extrato = montarExtratoDiario(100000, itens)

  assert.deepEqual(extrato.linhas.map(item => item.id), ['compra', 'venda', 'cacl'])
  assert.deepEqual(extrato.linhas.map(item => item.saldoAposVinte), [163000, 155000, 154949])
  assert.equal(extrato.saldoFinal, 154949)
  assert.equal(itens[0].id, 'cacl')
})

test('saldo de implantação do próprio dia não é contado duas vezes', () => {
  const extrato = montarExtratoDiario(15000, [
    movimento('implantacao', '2026-10-01T03:00:00Z', 15000, 0, 'saldo_inicial'),
    movimento('saida', '2026-10-01T16:00:00Z', 0, 1000, 'saida')
  ])

  assert.deepEqual(extrato.implantacoes.map(item => item.id), ['implantacao'])
  assert.deepEqual(extrato.linhas.map(item => item.saldoAposVinte), [14000])
  assert.equal(extrato.saldoFinal, 14000)
})

test('lançamentos no mesmo horário têm ordem estável pelo identificador', () => {
  const data = '2026-10-09T19:00:00Z'
  const extrato = montarExtratoDiario(100, [
    movimento('b', data, 0, 20, 'saida'),
    movimento('a', data, 50, 0)
  ])

  assert.deepEqual(extrato.linhas.map(item => item.id), ['a', 'b'])
  assert.deepEqual(extrato.linhas.map(item => item.saldoAposVinte), [150, 130])
})

test('limites do dia seguem America/Sao_Paulo e incluem segundos finais', () => {
  assert.deepEqual(intervaloDiaOperacional('2026-10-09'), {
    inicio: '2026-10-09T03:00:00.000Z',
    fim: '2026-10-10T03:00:00.000Z'
  })
  assert.equal(hojeOperacional(new Date('2026-10-10T02:30:00Z')), '2026-10-09')
})

test('exportação mantém volumes numéricos, origem e saldo sem duplicar implantação', () => {
  const movimentos = [
    { ...movimento('implantacao', '2026-10-01T03:00:00Z', 15000, 0, 'saldo_inicial'), descricao: 'Abertura', entrada_amb: 15000, saida_amb: 0 },
    { ...movimento('venda', '2026-10-01T19:00:00Z', 0, 1000, 'saida'), descricao: 'Venda', entrada_amb: 0, saida_amb: 1020 }
  ]
  const extrato = montarExtratoDiario(15000, movimentos)
  const dados = montarLinhasExtratoXlsx({
    base: 'Janaúba', tanque: 'TQ-01', produto: 'Etanol Hidratado', data: '2026-10-01',
    saldoInicial: 15000, saldoFinal: extrato.saldoFinal, implantacaoIncluida: 15000,
    linhas: extrato.linhas,
    origem: () => 'Ordem', referencia: item => item.id
  })

  assert.equal(dados.linhas[3][1], 15000)
  assert.equal(dados.linhas[4][1], 15000)
  assert.equal(dados.linhas[5][1], 1)
  assert.deepEqual(dados.linhas[8], ['16:00', 'Venda', 'Ordem', 'venda', 0, 0, 1020, 1000, 14000])
  assert.deepEqual(dados.linhas[9], ['Totais', '', '', '', 0, 0, 1020, 1000, 14000])
  assert.equal(dados.linhas[10][1], 14000)
})
