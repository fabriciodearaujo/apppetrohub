import assert from 'node:assert/strict'
import test from 'node:test'
import { readFile } from 'node:fs/promises'
import { PDFDocument, PDFName } from 'pdf-lib'
import { gerarPdfSobrasPerdas, prepararSobrasPerdasPdf } from '../app/utils/sobrasPerdasPdf.ts'

const evento = (extra = {}) => ({
  tipo_resultado: 'tanque', evento_id: 'evento', movimentacao_id: null,
  ordem_id: null, analise_id: null, cacl_id: 'cacl', data_operacional: '2026-10-01',
  terminal_id: 'janauba', terminal_nome: 'Janaúba', empresa_id: 'petroserra', empresa_nome: 'Petroserra',
  produto_id: 's10', produto_nome: 'Diesel A S-10', tanque_id: 'tq6', tanque_referencia: 'TQ-06',
  referencia: '208', resultado_litros: 10, movimentacao_base_litros: 1000, percentual: 1,
  status: 'consolidado', detalhes: { abertura_20: 100000, entradas_20: 2000, saidas_20: 1000, fechamento_fisico_20: 101010 },
  ...extra
})
const filtros = { inicio: '2026-10-01', fim: '2026-10-31', base: 'Todas as bases autorizadas', produto: 'Todos os produtos', tanque: 'Todos os tanques', tipos: ['tanque', 'descarga', 'devolucao_armazenagem'] }

test('percentual líquido usa compras mais vendas a 20 C, sem repetir base do CACL', () => {
  const m = prepararSobrasPerdasPdf([
    evento({ resultado_litros: -50, movimentacao_base_litros: 10000 }),
    evento({ tipo_resultado: 'descarga', evento_id: 'compra', resultado_litros: -20, movimentacao_base_litros: 20000 }),
    evento({ tipo_resultado: 'devolucao_armazenagem', evento_id: 'venda', resultado_litros: 100, movimentacao_base_litros: 10100, detalhes: { volume_20: 10000 } }),
    evento({ tipo_resultado: 'descarga', status: 'provisorio', movimentacao_base_litros: 999999 })
  ])
  assert.equal(m.consolidado.liquido, 30)
  assert.equal(m.consolidado.compras20, 20000)
  assert.equal(m.consolidado.vendas20, 10000)
  assert.equal(m.consolidado.movimentacao20, 30000)
  assert.equal(m.consolidado.percentual, 0.1)
})

test('percentual líquido preserva sinal e não inventa base ausente ou zero', () => {
  assert.equal(prepararSobrasPerdasPdf([evento({ tipo_resultado: 'descarga', resultado_litros: -10 })]).consolidado.percentual, -1)
  for (const linhas of [[], [evento()], [evento({ tipo_resultado: 'descarga', movimentacao_base_litros: 0 })],
    [evento({ tipo_resultado: 'devolucao_armazenagem', detalhes: {} })]]) {
    assert.equal(prepararSobrasPerdasPdf(linhas).consolidado.percentual, null)
  }
})

test('consolidado soma os três líquidos com sinal e exclui registros não consolidados', () => {
  const m = prepararSobrasPerdasPdf([
    evento({ tipo_resultado: 'devolucao_armazenagem', resultado_litros: 100 }),
    evento({ resultado_litros: -40 }), evento({ resultado_litros: 10 }),
    evento({ tipo_resultado: 'descarga', resultado_litros: -20 }),
    ...['cancelado', 'provisorio', 'pendente_fechamento'].map(status => evento({ status, resultado_litros: 999 })),
    evento({ resultado_litros: null }), evento({ resultado_litros: Infinity })
  ])
  assert.deepEqual(m.consolidado.componentes.map(c => c.liquido), [100, -30, -20])
  assert.equal(m.consolidado.liquido, 50)
  assert.equal(prepararSobrasPerdasPdf([evento({ resultado_litros: -15 })]).consolidado.liquido, -15)
  assert.equal(prepararSobrasPerdasPdf([]).consolidado.liquido, 0)
})

test('omite empresa ausente sem substituir ou misturar empresas identificadas', () => {
  const m = prepararSobrasPerdasPdf([
    evento({ empresa_id: null, empresa_nome: null }),
    evento(),
    evento({ empresa_id: 'outra', empresa_nome: '   ' })
  ])
  assert.equal(m.grupos.length, 3)
  assert.equal(m.grupos.filter(g => g.empresa === '').length, 2)
  assert.ok(m.grupos.some(g => g.empresa === 'Petroserra'))
})

test('PDF exclui cancelados e não soma provisórios nem nulos', () => {
  const m = prepararSobrasPerdasPdf([evento(), evento({ status: 'cancelado', resultado_litros: 900 }),
    evento({ status: 'provisorio', resultado_litros: 800 }), evento({ resultado_litros: null }), evento({ movimentacao_base_litros: null })])
  assert.equal(m.validos.length, 1)
  assert.equal(m.pendentes.length, 3)
  assert.equal(m.grupos[0].resumo.liquido, 10)
})
test('PDF mantém sobras/perdas e bases/empresas/tipos separados por identidade', () => {
  const m = prepararSobrasPerdasPdf([evento(), evento({ resultado_litros: -4, movimentacao_base_litros: 9000 }),
    evento({ terminal_id: 'jequie' }), evento({ empresa_id: 'outra' }), evento({ tipo_resultado: 'descarga' })])
  assert.equal(m.grupos.length, 4)
  const r = m.grupos.find(g => g.resumo.eventos === 2).resumo
  assert.equal(r.sobra, 10)
  assert.equal(r.perda, 4)
  assert.equal(r.liquido, 6)
  assert.equal(r.percentual, 0.06)
})
test('resultado com saída zero permanece no total sem percentual inventado', () => {
  const m = prepararSobrasPerdasPdf([evento({ movimentacao_base_litros: 0 })])
  assert.equal(m.grupos[0].resumo.liquido, 10)
  assert.equal(m.grupos[0].resumo.percentual, null)
})

export const amostra = Array.from({ length: 72 }, (_, i) => evento({
  evento_id: `evento-${i}`, referencia: String(200 + i), data_operacional: `2026-10-${String(i % 30 + 1).padStart(2, '0')}`,
  resultado_litros: i % 3 === 0 ? -123.456 : 215.123, movimentacao_base_litros: 100000,
  produto_id: `p${i % 3}`, produto_nome: ['Diesel A S-10', 'Gasolina A', 'Biodiesel B100'][i % 3]
})).concat([
  evento({ tipo_resultado: 'descarga', detalhes: { nota_fiscal: '00102404/05/06', volume_fiscal_20: 62000, volume_fisico_20: 62010 } }),
  evento({ tipo_resultado: 'devolucao_armazenagem', detalhes: { notas_fiscais: ['000123456', '000123457', '000123458', '000123459'], nf_pendente: true, volume_ambiente: 1000, volume_20: 990 } }),
  evento({ status: 'pendente_fechamento', resultado_litros: null }),
  evento({ terminal_nome: 'Base com nome extenso para conferir a quebra de linha no relatório gerencial', terminal_id: 'outra', empresa_nome: 'Empresa com razão social extensa para validação do documento', produto_nome: 'Produto especial com descrição extensa', resultado_litros: 1234567.891 })
])

test('gera versões válidas, detalhada paginada e relatório vazio', async () => {
  const logo = await readFile(new URL('../public/images/petroserra-logo.png', import.meta.url))
  const resumido = await gerarPdfSobrasPerdas(amostra, filtros, 'resumido', new Date('2026-11-03T15:00:00Z'), logo)
  const detalhado = await gerarPdfSobrasPerdas(amostra, filtros, 'detalhado', new Date('2026-11-03T15:00:00Z'), logo)
  const vazio = await gerarPdfSobrasPerdas([], filtros, 'resumido')
  const a = await PDFDocument.load(resumido), b = await PDFDocument.load(detalhado)
  for (const pdf of [a, b]) {
    assert.equal(pdf.getAuthor(), 'PETROSERRA')
    for (const pagina of pdf.getPages()) assert.ok(pagina.node.Resources().get(PDFName.of('XObject')), 'logo incorporada em todas as páginas')
  }
  assert.equal(a.getPageCount(), 4, 'resumo apresenta consolidado e depois os três tipos separados')
  assert.ok(b.getPageCount() > a.getPageCount())
  assert.ok((await PDFDocument.load(vazio)).getPageCount() >= 1)
  if (process.env.PDF_QA_DIR) {
    const { mkdir, writeFile } = await import('node:fs/promises')
    await mkdir(process.env.PDF_QA_DIR, { recursive: true })
    for (const [nome, bytes] of [['resumido', resumido], ['detalhado', detalhado]]) {
      await writeFile(`${process.env.PDF_QA_DIR}/sobras-perdas-${nome}.pdf`, bytes)
    }
  }
})

test('resumo pagina listas extensas e aceita relatório apenas com pendências', async () => {
  const muitos = Array.from({ length: 60 }, (_, i) => evento({ produto_id: `produto-${i}`, produto_nome: `Produto ${i} com descricao longa para conferir a quebra de linha`, resultado_litros: -15 }))
  const pdf = await PDFDocument.load(await gerarPdfSobrasPerdas(muitos, filtros, 'resumido'))
  assert.ok(pdf.getPageCount() > 1)
  const pendente = await PDFDocument.load(await gerarPdfSobrasPerdas([evento({ status: 'pendente_fechamento', resultado_litros: null })], filtros, 'resumido'))
  assert.equal(pendente.getPageCount(), 2, 'consolidado e página de pendências')
})
