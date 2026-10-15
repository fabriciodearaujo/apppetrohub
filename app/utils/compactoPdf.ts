import type { RelatorioCompacto } from './compactoFinal.ts'
import { totaisPorProduto } from './compactoFinal.ts'

function seguro(valor: string): string {
  return valor.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').replace(/[–—−]/g, '-').replace(/[^\x20-\x7e]/g, '?')
}

function numero(valor: number): string {
  return valor.toLocaleString('pt-BR', { maximumFractionDigits: 2 })
}

function dataBr(valor: string): string {
  const [ano, mes, dia] = valor.split('-')
  return ano && mes && dia ? `${dia}/${mes}/${ano}` : valor
}

export async function gerarPdfCompacto(relatorio: RelatorioCompacto): Promise<Uint8Array> {
  const { PDFDocument, StandardFonts, rgb } = await import('pdf-lib')
  const pdf = await PDFDocument.create()
  const regular = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  const azul = rgb(0.08, 0.24, 0.45)
  const texto = rgb(0.16, 0.21, 0.28)
  const discreto = rgb(0.39, 0.44, 0.5)
  const borda = rgb(0.79, 0.83, 0.88)
  const cinza = rgb(0.96, 0.97, 0.98)
  const verde = rgb(0.16, 0.53, 0.35)
  const vermelho = rgb(0.68, 0.17, 0.17)
  const largura = 595.28
  const altura = 841.89
  const margem = 40
  let pagina = pdf.addPage([largura, altura])
  let y = 0

  function desenhar(valor: string, x: number, posY: number, tamanho = 9, negrito = false, cor = texto) {
    pagina.drawText(seguro(valor), { x, y: posY, size: tamanho, font: negrito ? bold : regular, color: cor })
  }
  function direita(valor: string, xFinal: number, posY: number, tamanho = 9, negrito = false, cor = texto) {
    const fonte = negrito ? bold : regular
    const seguroValor = seguro(valor)
    desenhar(seguroValor, xFinal - fonte.widthOfTextAtSize(seguroValor, tamanho), posY, tamanho, negrito, cor)
  }
  function cabecalho() {
    pagina.drawRectangle({ x: 0, y: altura - 90, width: largura, height: 90, color: azul })
    desenhar('PETROHUB  /  ESTOQUES', margem, altura - 37, 9, true, rgb(1, 1, 1))
    desenhar(`Relatorio compacto - ${dataBr(relatorio.data)}`, margem, altura - 66, 17, true, rgb(1, 1, 1))
    y = altura - 123
  }
  function novaPagina(sePrecisa: number) {
    if (y - sePrecisa >= 72) return
    pagina = pdf.addPage([largura, altura])
    cabecalho()
  }
  cabecalho()

  for (const base of relatorio.bases) {
    const alturaBloco = 58 + Math.max(base.linhas.length, 1) * 21
    novaPagina(alturaBloco + 18)
    const topo = y
    pagina.drawRectangle({ x: margem, y: topo - alturaBloco, width: largura - margem * 2, height: alturaBloco, borderColor: borda, borderWidth: 0.8, color: rgb(1, 1, 1) })
    desenhar(base.nome, margem + 13, topo - 21, 11, true, azul)
    pagina.drawRectangle({ x: margem + 9, y: topo - 48, width: largura - margem * 2 - 18, height: 18, color: cinza })
    desenhar('Produto', margem + 16, topo - 42, 8, true, discreto)
    direita('Tanque', 306, topo - 42, 8, true, discreto)
    direita('Transito', 408, topo - 42, 8, true, discreto)
    direita('Total', 538, topo - 42, 8, true, discreto)

    if (!base.linhas.length) desenhar('Sem produtos em operacao nesta data.', margem + 16, topo - 67, 9, false, discreto)
    for (const [indice, linha] of base.linhas.entries()) {
      const posY = topo - 67 - indice * 21
      desenhar(linha.produto_nome.slice(0, 34), margem + 16, posY, 9)
      direita(numero(linha.estoque_final), 306, posY)
      desenhar('+', 326, posY, 9, true, discreto)
      direita(numero(linha.transito), 408, posY)
      desenhar('=', 430, posY, 9, true, discreto)
      direita(numero(linha.finalDoDia), 538, posY, 9, true, azul)
    }
    y = topo - alturaBloco - 15

    if (base.linhas.length) {
      const alturaDetalhe = 57 + base.linhas.length * 20
      novaPagina(alturaDetalhe + 18)
      const topoDetalhe = y
      pagina.drawRectangle({ x: margem, y: topoDetalhe - alturaDetalhe, width: largura - margem * 2, height: alturaDetalhe, borderColor: borda, borderWidth: 0.8, color: rgb(1, 1, 1) })
      desenhar(`Movimentacao detalhada - ${base.nome}`, margem + 13, topoDetalhe - 21, 10, true, azul)
      pagina.drawRectangle({ x: margem + 9, y: topoDetalhe - 49, width: largura - margem * 2 - 18, height: 19, color: cinza })
      desenhar('Produto', margem + 13, topoDetalhe - 43, 7, true, discreto)
      direita('Inicial', 230, topoDetalhe - 43, 7, true, discreto)
      direita('Entradas', 294, topoDetalhe - 43, 7, true, discreto)
      direita('Saidas', 360, topoDetalhe - 43, 7, true, discreto)
      direita('Capacidade', 445, topoDetalhe - 43, 7, true, discreto)
      direita('Espaco', 535, topoDetalhe - 43, 7, true, discreto)
      for (const [indice, linha] of base.linhas.entries()) {
        const posY = topoDetalhe - 66 - indice * 20
        desenhar(linha.produto_nome.slice(0, 23), margem + 13, posY, 8)
        direita(numero(linha.estoque_inicial), 230, posY, 8)
        direita(numero(linha.entradas), 294, posY, 8)
        direita(numero(linha.saidas), 360, posY, 8)
        direita(numero(linha.capacidade), 445, posY, 8)
        direita(numero(linha.espaco), 535, posY, 8, linha.espaco < 0, linha.espaco < 0 ? vermelho : texto)
      }
      y = topoDetalhe - alturaDetalhe - 15
    }
  }

  const totais = totaisPorProduto(relatorio.bases)
  const alturaTotal = 50 + Math.max(totais.length, 1) * 19
  novaPagina(alturaTotal + 18)
  const topoTotal = y
  pagina.drawRectangle({ x: margem, y: topoTotal - alturaTotal, width: largura - margem * 2, height: alturaTotal, borderColor: azul, borderWidth: 1 })
  desenhar('TOTAL GERAL DAS BASES EXIBIDAS', margem + 13, topoTotal - 21, 10, true, azul)
  if (!totais.length) desenhar('Sem dados para o periodo.', margem + 13, topoTotal - 43, 9, false, discreto)
  for (const [indice, total] of totais.entries()) {
    const posY = topoTotal - 43 - indice * 19
    desenhar(total.nome.slice(0, 34), margem + 16, posY, 9)
    direita(numero(total.tanque), 306, posY)
    desenhar('+', 326, posY, 9, true, discreto)
    direita(numero(total.transito), 408, posY)
    desenhar('=', 430, posY, 9, true, discreto)
    direita(numero(total.total), 538, posY, 9, true, verde)
  }

  const paginas = pdf.getPages()
  paginas.forEach((item, indice) => {
    item.drawLine({ start: { x: margem, y: 54 }, end: { x: largura - margem, y: 54 }, thickness: 0.6, color: borda })
    item.drawText(seguro('Valores a 20 C em litros. Tanque + transito = total; detalhamento do dia abaixo de cada base.'), { x: margem, y: 37, size: 7, font: regular, color: discreto })
    const paginaTexto = `${indice + 1}/${paginas.length}`
    item.drawText(paginaTexto, { x: largura - margem - regular.widthOfTextAtSize(paginaTexto, 7), y: 37, size: 7, font: regular, color: discreto })
  })
  return pdf.save()
}
