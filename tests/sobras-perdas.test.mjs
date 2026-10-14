import assert from 'node:assert/strict'
import test from 'node:test'
import { eventosOperacionais, percentualDasSomas, resumirSobrasPerdas } from '../app/utils/sobrasPerdas.ts'

const evento = (resultado, base, produto = 'Gasolina') => ({
  tipo_resultado: 'tanque',
  evento_id: crypto.randomUUID(),
  movimentacao_id: null,
  ordem_id: null,
  analise_id: null,
  cacl_id: null,
  data_operacional: '2026-09-20',
  terminal_id: 'terminal',
  terminal_nome: 'Janaúba',
  empresa_id: null,
  empresa_nome: null,
  produto_id: produto,
  produto_nome: produto,
  tanque_id: 'tanque',
  tanque_referencia: 'TQ-01',
  referencia: '1',
  resultado_litros: resultado,
  movimentacao_base_litros: base,
  percentual: base > 0 && resultado != null ? resultado / base * 100 : null,
  status: resultado == null ? 'pendente_fechamento' : 'consolidado',
  detalhes: {}
})

test('percentual consolidado usa razão das somas, não média simples', () => {
  const resumo = resumirSobrasPerdas([
    evento(10, 100),
    evento(-10, 900)
  ], 'tipo')[0]

  assert.equal(resumo.liquido, 0)
  assert.equal(resumo.movimentacaoBase, 1000)
  assert.equal(resumo.percentual, 0)
  assert.notEqual(resumo.percentual, (10 + (-10 / 900 * 100)) / 2)
})

test('somas de sobra e perda preservam o sinal no resultado líquido', () => {
  const resumo = resumirSobrasPerdas([
    evento(18, 200),
    evento(-7, 100)
  ], 'produto')[0]

  assert.equal(resumo.sobra, 18)
  assert.equal(resumo.perda, 7)
  assert.equal(resumo.liquido, 11)
  assert.equal(resumo.percentual, 11 / 300 * 100)
})

test('base zero ou inexistente deixa o percentual indisponível', () => {
  assert.equal(percentualDasSomas(10, 0), null)

  const resumo = resumirSobrasPerdas([evento(null, null)], 'tipo')[0]
  assert.equal(resumo.pendentes, 1)
  assert.equal(resumo.percentual, null)
})

test('reemissões exibem apenas o CACL vigente e não criam pendências falsas', () => {
  const anteriores = [74, 78].map(numero => ({
    ...evento(null, null),
    evento_id: String(numero),
    referencia: String(numero),
    status: 'cancelado'
  }))
  const vigente = {
    ...evento(404, 30256),
    evento_id: '79',
    referencia: '79'
  }

  const visiveis = eventosOperacionais([...anteriores, vigente])
  const resumo = resumirSobrasPerdas(visiveis, 'tipo')[0]

  assert.deepEqual(visiveis.map(item => item.referencia), ['79'])
  assert.equal(resumo.eventos, 1)
  assert.equal(resumo.pendentes, 0)
  assert.equal(resumo.liquido, 404)
})
