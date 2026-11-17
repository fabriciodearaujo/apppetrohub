import assert from 'node:assert/strict'
import test from 'node:test'
import { PDFDocument } from 'pdf-lib'
import { gerarPdfContabilFisico, prepararContabilFisicoPdf } from '../app/utils/contabilFisicoPdf.ts'

const filtros = { inicio: '2026-11-01', fim: '2026-11-30', empresa: 'PETROSERRA', terminal: 'JANAÚBA', produto: 'Todos' }
const linha = (extra = {}) => ({
  id: 'mov-1', data: '2026-11-16', tipo: 'compra', sentido: 'entrada', produto: 'Diesel S-10',
  cliente: 'Distribuidora', nota: '588.707', placa: 'ABC-1234', entrada_amb: 100, saida_amb: 0,
  entrada_vinte: 99, saida_vinte: 0, saldo_amb: 100, saldo_vinte: 1099, ...extra
})
const descarga = (extra = {}) => ({
  data: '2026-11-16', base: 'JANAÚBA', ordem: 100, certificado: 101, produto: 'Diesel S-10',
  placa: 'ABC-1234', nota: '588.707', contabil_20: 100, fisico_20: 103, diferenca: 3,
  historicoSemCertificado: false, ...extra
})
const devolucao = (extra = {}) => ({
  data: '2026-11-16', base: 'JANAÚBA', ordem: 200, produto: 'Gasolina C', cliente: 'Posto A',
  nota: '1234', ambiente: 100, vinte: 98, residuo: 2, consolidado: true, ...extra
})

test('resumo mantém razão, descargas e devoluções separados e exclui pendentes', () => {
  const resumo = prepararContabilFisicoPdf({
    saldoInicial20: 1000,
    linhas: [linha(), linha({ id: 'mov-2', entrada_vinte: 0, saida_vinte: 40 })],
    descargas: [descarga(), descarga({ diferenca: -5 }), descarga({ contabil_20: null, diferenca: null })],
    devolucoes: [devolucao(), devolucao({ residuo: -1 }), devolucao({ consolidado: false, residuo: 50 })]
  })
  assert.equal(resumo.saldoFinal20, 1059)
  assert.deepEqual(resumo.descargas, { conciliadas: 2, pendentes: 1, liquido: -2 })
  assert.deepEqual(resumo.devolucoes, { consolidadas: 2, provisorias: 1, residuo: 1 })
})

test('PDF vazio e PDF multipágina são válidos', async () => {
  const vazio = await gerarPdfContabilFisico({ saldoInicial20: 0, linhas: [], descargas: [], devolucoes: [] }, filtros)
  const pdfVazio = await PDFDocument.load(vazio)
  assert.ok(pdfVazio.getPageCount() >= 1)
  assert.match(pdfVazio.getTitle() || '', /Contabil x fisico/)

  const grande = await gerarPdfContabilFisico({
    saldoInicial20: 1000,
    linhas: Array.from({ length: 80 }, (_, i) => linha({ id: `mov-${i}`, saldo_vinte: 1000 + i })),
    descargas: Array.from({ length: 45 }, (_, i) => descarga({ ordem: i, diferenca: i % 2 ? -2 : 2 })),
    devolucoes: Array.from({ length: 40 }, (_, i) => devolucao({ ordem: i }))
  }, filtros)
  const pdfGrande = await PDFDocument.load(grande)
  assert.ok(pdfGrande.getPageCount() >= 4)
})
