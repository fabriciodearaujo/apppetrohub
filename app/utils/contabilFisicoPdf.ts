import type { LinhaFiscal } from './estoqueFiscal.ts'

export interface FiltrosContabilFisicoPdf {
  inicio: string
  fim: string
  empresa: string
  terminal: string
  produto: string
}

export interface DescargaContabilFisicoPdf {
  data: string
  base: string
  ordem: number | null
  certificado: number | null
  produto: string
  placa: string
  nota: string
  contabil_20: number | null
  fisico_20: number | null
  diferenca: number | null
  historicoSemCertificado: boolean
}

export interface DevolucaoContabilFisicoPdf {
  data: string
  base: string
  ordem: number | null
  produto: string
  cliente: string
  nota: string
  ambiente: number | null
  vinte: number | null
  residuo: number | null
  consolidado: boolean
}

export interface DadosContabilFisicoPdf {
  saldoInicial20: number
  linhas: LinhaFiscal[]
  descargas: DescargaContabilFisicoPdf[]
  devolucoes: DevolucaoContabilFisicoPdf[]
}

export function prepararContabilFisicoPdf(dados: DadosContabilFisicoPdf) {
  const entradas20 = dados.linhas.reduce((soma, item) => soma + item.entrada_vinte, 0)
  const saidas20 = dados.linhas.reduce((soma, item) => soma + item.saida_vinte, 0)
  const descargasConciliadas = dados.descargas.filter(item => item.contabil_20 != null
    && item.fisico_20 != null && item.diferenca != null && Number.isFinite(item.diferenca))
  const devolucoesConsolidadas = dados.devolucoes.filter(item => item.consolidado
    && item.residuo != null && Number.isFinite(item.residuo))
  return {
    entradas20,
    saidas20,
    saldoFinal20: dados.saldoInicial20 + entradas20 - saidas20,
    descargas: {
      conciliadas: descargasConciliadas.length,
      pendentes: dados.descargas.length - descargasConciliadas.length,
      liquido: descargasConciliadas.reduce((soma, item) => soma + item.diferenca!, 0)
    },
    devolucoes: {
      consolidadas: devolucoesConsolidadas.length,
      provisorias: dados.devolucoes.length - devolucoesConsolidadas.length,
      residuo: devolucoesConsolidadas.reduce((soma, item) => soma + item.residuo!, 0)
    }
  }
}

const number = (n: number | null | undefined) => n == null || !Number.isFinite(n)
  ? '-'
  : n.toLocaleString('pt-BR', { maximumFractionDigits: 3 })
const date = (s: string) => /^\d{4}-\d{2}-\d{2}$/.test(s) ? s.split('-').reverse().join('/') : s
const safe = (s: string) => String(s).normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
  .replace(/[–—−]/g, '-').replace(/[^\x20-\x7e]/g, '?')

export async function gerarPdfContabilFisico(
  dados: DadosContabilFisicoPdf,
  filtros: FiltrosContabilFisicoPdf,
  emitidoEm = new Date(),
  logoPng?: Uint8Array
): Promise<Uint8Array> {
  const { PDFDocument, StandardFonts, rgb } = await import('pdf-lib')
  const pdf = await PDFDocument.create()
  pdf.setTitle(`Contabil x fisico - ${filtros.inicio} a ${filtros.fim}`)
  pdf.setAuthor('PETROSERRA')
  const regular = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  const logo = logoPng ? await pdf.embedPng(logoPng) : null
  const w = 841.89, h = 595.28, margin = 30, contentWidth = w - 2 * margin
  const navy = rgb(0.08, 0.20, 0.38), ink = rgb(0.16, 0.20, 0.25)
  const muted = rgb(0.43, 0.48, 0.53), pale = rgb(0.94, 0.96, 0.98)
  const red = rgb(0.70, 0.18, 0.18)
  const pages: ReturnType<typeof pdf.addPage>[] = []
  let page = pdf.addPage([w, h]), y = h - 82
  pages.push(page)

  const text = (value: string, x: number, baseline: number, size = 8, strong = false, color = ink) => {
    page.drawText(safe(value), { x, y: baseline, size, font: strong ? bold : regular, color })
  }
  function header() {
    page.drawRectangle({ x: 0, y: h - 64, width: w, height: 64, color: navy })
    if (logo) {
      const size = logo.scaleToFit(46, 46)
      page.drawRectangle({ x: margin, y: h - 56, width: 48, height: 48, color: rgb(1, 1, 1) })
      page.drawImage(logo, { x: margin + (48 - size.width) / 2, y: h - 56 + (48 - size.height) / 2, ...size })
    }
    const hx = margin + (logo ? 61 : 0)
    text('PETROSERRA  /  CONTABIL X FISICO', hx, h - 27, 15, true, rgb(1, 1, 1))
    text(`${date(filtros.inicio)} a ${date(filtros.fim)}  |  Emitido em ${emitidoEm.toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })} (Brasilia)`, hx, h - 47, 8, false, rgb(1, 1, 1))
  }
  header()
  function newPage() {
    page = pdf.addPage([w, h])
    pages.push(page)
    y = h - 82
    header()
  }
  function ensure(height: number) {
    if (y - height < 42) newPage()
  }
  function line(value: string, size = 8, strong = false, color = ink) {
    ensure(size + 7)
    text(value, margin, y, size, strong, color)
    y -= size + 7
  }
  function section(title: string, subtitle: string) {
    // Mantém o título junto da legenda, do cabeçalho e da primeira linha da tabela.
    ensure(90)
    y -= 6
    page.drawRectangle({ x: margin, y: y - 23, width: contentWidth, height: 28, color: pale })
    text(title, margin + 9, y - 7, 10, true, navy)
    y -= 34
    line(subtitle, 7.3, false, muted)
  }
  function fit(value: string, width: number, size = 7.2, strong = false) {
    let s = safe(value)
    const font = strong ? bold : regular
    while (s.length && font.widthOfTextAtSize(s, size) > width - 10) s = s.slice(0, -1)
    return s === safe(value) ? s : `${s.slice(0, -3)}...`
  }
  type Column = { title: string, width: number, right?: boolean }
  function table(columns: Column[], rows: string[][], colors?: Array<'normal' | 'pending' | 'negative'>) {
    const headerHeight = 21, rowHeight = 19
    const drawHeader = () => {
      ensure(headerHeight + rowHeight)
      page.drawRectangle({ x: margin, y: y - headerHeight + 4, width: contentWidth, height: headerHeight, color: pale })
      let x = margin
      columns.forEach((col) => {
        const label = fit(col.title, col.width, 7.1, true)
        const dx = col.right ? col.width - 5 - bold.widthOfTextAtSize(label, 7.1) : 5
        text(label, x + dx, y - 9, 7.1, true, navy)
        x += col.width
      })
      y -= headerHeight
    }
    drawHeader()
    if (!rows.length) {
      ensure(rowHeight)
      text('Nenhum registro no periodo.', margin + 5, y - 9, 7.5, false, muted)
      y -= rowHeight
      return
    }
    rows.forEach((cells, index) => {
      if (y - rowHeight < 42) {
        newPage()
        drawHeader()
      }
      if (index % 2 === 1) page.drawRectangle({ x: margin, y: y - rowHeight + 4, width: contentWidth, height: rowHeight, color: rgb(0.985, 0.989, 0.994) })
      let x = margin
      cells.forEach((cell, i) => {
        const col = columns[i]!
        const value = fit(cell || '-', col.width)
        const dx = col.right ? col.width - 5 - regular.widthOfTextAtSize(value, 7.2) : 5
        const color = i === cells.length - 1 && colors?.[index] !== 'normal' && colors?.[index] != null
          ? red
          : ink
        text(value, x + dx, y - 8, 7.2, false, color)
        x += col.width
      })
      page.drawLine({ start: { x: margin, y: y - rowHeight + 4 }, end: { x: w - margin, y: y - rowHeight + 4 }, thickness: 0.25, color: rgb(0.83, 0.87, 0.91) })
      y -= rowHeight
    })
    y -= 6
  }

  const summary = prepararContabilFisicoPdf(dados)
  line(`Empresa: ${filtros.empresa}   |   Base: ${filtros.terminal}   |   Produto: ${filtros.produto}`, 8, true)
  line('Unidade dos volumes: litros. Positivo = sobra/residuo; negativo = perda, conforme cada secao.', 7.5, false, muted)
  section('Resumo do razao contabil a 20 C', 'Saldo final = saldo inicial + entradas - saidas. Este saldo nao representa a medicao fisica do tanque.')
  table([
    { title: 'Saldo inicial', width: 195.5, right: true }, { title: 'Entradas', width: 195.5, right: true },
    { title: 'Saidas', width: 195.5, right: true }, { title: 'Saldo final', width: 195.5, right: true }
  ], [[number(dados.saldoInicial20), number(summary.entradas20), number(summary.saidas20), number(summary.saldoFinal20)]])
  line(`Descargas: ${summary.descargas.conciliadas} conciliadas, ${summary.descargas.pendentes} pendentes, liquido ${number(summary.descargas.liquido)} L.`, 8, true)
  line(`Devolucao de armazenagem: ${summary.devolucoes.consolidadas} consolidadas, ${summary.devolucoes.provisorias} provisorias, residuo ${number(summary.devolucoes.residuo)} L.`, 8, true)
  line('Os dois resultados acima sao calculos distintos e nao entram no saldo do razao.', 7.3, false, muted)

  section('Conciliacao das descargas', 'Diferenca = recebido fisico a 20 C - volume fiscal informado na NF. Pendentes ficam fora do liquido.')
  const dischargeRows = dados.descargas.map((item) => {
    let status = 'Conciliada'
    if (item.contabil_20 == null) status = 'Fiscal pend.'
    else if (item.fisico_20 == null) status = 'Cert. pend.'
    else if (item.diferenca == null) status = 'Pendente'
    else if (item.historicoSemCertificado) status = 'Historico'
    return [
      date(item.data), item.base, `${item.ordem == null ? '-' : `#${item.ordem}`}${item.certificado == null ? '' : ` / #${item.certificado}`}`, item.produto,
      item.nota, item.placa, number(item.contabil_20), number(item.fisico_20), number(item.diferenca), status
    ]
  })
  table([
    { title: 'Data', width: 54 }, { title: 'Base', width: 69 }, { title: 'Ordem / cert.', width: 72 },
    { title: 'Produto', width: 112 }, { title: 'NF', width: 65 }, { title: 'Placa', width: 84 },
    { title: 'Fiscal 20 C', width: 80, right: true }, { title: 'Fisico 20 C', width: 80, right: true },
    { title: 'Diferenca', width: 80, right: true }, { title: 'Status', width: 85 }
  ], dischargeRows, dados.descargas.map(item => item.diferenca == null ? 'pending' : item.diferenca < 0 ? 'negative' : 'normal'))

  section('Devolucao de armazenagem - vendas', 'Residuo = volume carregado ambiente - saida convertida a 20 C. Nao e sobra fisica do tanque.')
  table([
    { title: 'Data', width: 60 }, { title: 'Base', width: 70 }, { title: 'Ordem', width: 44 },
    { title: 'Produto', width: 113 }, { title: 'Cliente', width: 124 }, { title: 'NF', width: 72 },
    { title: 'Ambiente', width: 83, right: true }, { title: '20 C', width: 83, right: true },
    { title: 'Residuo', width: 72, right: true }, { title: 'Status', width: 60 }
  ], dados.devolucoes.map(item => [
    date(item.data), item.base, item.ordem == null ? '-' : `#${item.ordem}`, item.produto,
    item.cliente, item.nota, number(item.ambiente), number(item.vinte), number(item.residuo), item.consolidado ? 'Consol.' : 'Provisorio'
  ]), dados.devolucoes.map(item => item.consolidado ? item.residuo != null && item.residuo < 0 ? 'negative' : 'normal' : 'pending'))

  section('Razao contabil - movimentacoes', 'Entradas e saidas a 20 C por movimentacao. Saldos corridos seguem a ordem exibida na rotina.')
  table([
    { title: 'Data', width: 60 }, { title: 'Tipo', width: 63 }, { title: 'Produto', width: 126 },
    { title: 'Cliente', width: 169 }, { title: 'NF', width: 83 },
    { title: 'Entrada 20 C', width: 95, right: true }, { title: 'Saida 20 C', width: 95, right: true },
    { title: 'Saldo 20 C', width: 90, right: true }
  ], dados.linhas.map(item => [
    date(item.data), item.tipo, item.produto, item.cliente, item.nota,
    item.entrada_vinte ? number(item.entrada_vinte) : '-',
    item.saida_vinte ? number(item.saida_vinte) : '-', number(item.saldo_vinte)
  ]))

  pages.forEach((item, index) => {
    item.drawLine({ start: { x: margin, y: 32 }, end: { x: w - margin, y: 32 }, thickness: 0.4, color: rgb(0.77, 0.81, 0.85) })
    item.drawText(safe(`PETROSERRA - Contabil x fisico | Pagina ${index + 1} de ${pages.length}`), { x: margin, y: 19, size: 7, font: regular, color: muted })
  })
  return pdf.save()
}
