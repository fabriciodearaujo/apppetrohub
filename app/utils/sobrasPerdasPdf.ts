import { documentoSobraPerda, nomeTipoResultado, percentualDasSomas, resumirSobrasPerdas, type EventoSobraPerda } from './sobrasPerdas.ts'

export interface FiltrosPdfSobrasPerdas {
  inicio: string
  fim: string
  base: string
  produto: string
  tanque: string
  tipos: string[]
}
export type ModoPdfSobrasPerdas = 'resumido' | 'detalhado'

export function prepararSobrasPerdasPdf(eventos: EventoSobraPerda[]) {
  const visiveis = eventos.filter(e => e.status !== 'cancelado')
  const validos = visiveis.filter(e => e.status === 'consolidado'
    && e.resultado_litros != null && Number.isFinite(e.resultado_litros)
    && e.movimentacao_base_litros != null && Number.isFinite(e.movimentacao_base_litros))
  const ids = new Set(validos)
  const pendentes = visiveis.filter(e => !ids.has(e))
  const grupos = new Map<string, EventoSobraPerda[]>()
  for (const e of validos) {
    const chave = JSON.stringify([e.tipo_resultado, e.terminal_id ?? e.terminal_nome,
      e.empresa_id ?? e.empresa_nome, e.produto_id ?? e.produto_nome])
    const grupo = grupos.get(chave)
    if (grupo) grupo.push(e)
    else grupos.set(chave, [e])
  }
  return {
    validos, pendentes,
    grupos: [...grupos.values()].map(linhas => ({
      tipo: linhas[0]!.tipo_resultado,
      base: linhas[0]!.terminal_nome || 'Base não informada',
      empresa: linhas[0]!.empresa_nome?.trim() || '',
      produto: linhas[0]!.produto_nome || 'Produto não informado',
      linhas: [...linhas].sort((a, b) => a.data_operacional.localeCompare(b.data_operacional)
        || (a.referencia || '').localeCompare(b.referencia || '', 'pt-BR', { numeric: true })),
      resumo: resumirSobrasPerdas(linhas, 'tipo')[0]!
    })).sort((a, b) => ['tanque', 'descarga', 'devolucao_armazenagem'].indexOf(a.tipo)
      - ['tanque', 'descarga', 'devolucao_armazenagem'].indexOf(b.tipo) || a.base.localeCompare(b.base)
      || a.empresa.localeCompare(b.empresa) || a.produto.localeCompare(b.produto))
  }
}

const num = (n: unknown) => typeof n === 'number' && Number.isFinite(n)
  ? n.toLocaleString('pt-BR', { maximumFractionDigits: 3 })
  : '-'
const pct = (n: number | null) => n == null ? '-' : `${n.toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 })}%`
const dataBr = (s: string) => s.split('-').reverse().join('/')
const seguro = (s: string) => s.normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
  .replace(/[–—−]/g, '-').replace(/[^\x20-\x7e]/g, '?')

export async function gerarPdfSobrasPerdas(
  eventos: EventoSobraPerda[], filtros: FiltrosPdfSobrasPerdas,
  modo: ModoPdfSobrasPerdas, emitidoEm = new Date()
): Promise<Uint8Array> {
  const { PDFDocument, StandardFonts, rgb } = await import('pdf-lib')
  const modelo = prepararSobrasPerdasPdf(eventos)
  const pdf = await PDFDocument.create()
  pdf.setTitle(`Sobras e perdas - ${filtros.inicio} a ${filtros.fim}`)
  pdf.setAuthor('PetroHub')
  const fonte = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  const azul = rgb(0.08, 0.24, 0.45), tinta = rgb(0.15, 0.19, 0.23)
  const cinza = rgb(0.94, 0.96, 0.98), verde = rgb(0.1, 0.48, 0.32), vermelho = rgb(0.72, 0.18, 0.18)
  const w = 841.89, h = 595.28, margem = 32, largura = w - 64
  let pagina = pdf.addPage([w, h]), y = h - 88
  let contextoTabela = ''
  const texto = (s: string, x: number, pos: number, size = 9, forte = false, cor = tinta) =>
    pagina.drawText(seguro(s), { x, y: pos, size, font: forte ? bold : fonte, color: cor })
  function cabecalho() {
    pagina.drawRectangle({ x: 0, y: h - 66, width: w, height: 66, color: azul })
    texto(`PETROHUB / SOBRAS E PERDAS / ${modo.toUpperCase()}`, margem, h - 27, 15, true, rgb(1, 1, 1))
    texto(`${dataBr(filtros.inicio)} a ${dataBr(filtros.fim)} | Emissao: ${emitidoEm.toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })} (Brasilia)`, margem, h - 48, 9, false, rgb(1, 1, 1))
  }
  function novaPagina() {
    pagina = pdf.addPage([w, h])
    y = h - 88
    cabecalho()
  }
  function espaco(n: number) {
    if (y - n < 48) novaPagina()
  }
  function quebrar(s: string, max: number, size = 9) {
    const linhas: string[] = []
    let atual = ''
    for (const palavra of seguro(s).split(/\s+/)) {
      const candidato = atual ? `${atual} ${palavra}` : palavra
      if (bold.widthOfTextAtSize(candidato, size) <= max) {
        atual = candidato
        continue
      }
      if (atual) linhas.push(atual)
      atual = ''
      for (const letra of palavra) {
        if (bold.widthOfTextAtSize(atual + letra, size) > max && atual) {
          linhas.push(atual)
          atual = ''
        }
        atual += letra
      }
    }
    linhas.push(atual)
    return linhas
  }
  function paragrafo(s: string, forte = false) {
    for (const linha of quebrar(s, largura)) {
      espaco(14)
      texto(linha, margem, y, 9, forte)
      y -= 14
    }
    y -= 5
  }
  function tabela(headers: string[], widths: number[], rows: string[][]) {
    function linha(cells: string[], header = false) {
      const partes = cells.map((c, i) => quebrar(c, widths[i]! - 12, 8))
      const altura = Math.max(...partes.map(p => p.length)) * 11 + 10
      if (y - altura < 48) {
        novaPagina()
        if (contextoTabela) paragrafo(`${contextoTabela} (continuacao)`, true)
        if (!header) linha(headers, true)
      }
      pagina.drawRectangle({ x: margem, y: y - altura + 4, width: largura, height: altura, color: header ? cinza : rgb(1, 1, 1) })
      let x = margem
      partes.forEach((ls, i) => {
        ls.forEach((s, j) => texto(s, x + 6, y - 9 - j * 11, 8, header))
        x += widths[i]!
      })
      y -= altura
      pagina.drawLine({ start: { x: margem, y: y + 4 }, end: { x: w - margem, y: y + 4 }, thickness: 0.3, color: rgb(0.8, 0.84, 0.88) })
    }
    espaco(60)
    linha(headers, true)
    rows.forEach(r => linha(r))
    y -= 16
  }
  cabecalho()
  paragrafo(`Filtros: ${filtros.base} | ${filtros.produto} | ${filtros.tanque}`)
  paragrafo(`Tipos: ${filtros.tipos.map(nomeTipoResultado).join(', ')}. Empresas identificadas em cada grupo.`)
  paragrafo(`Situacao: ${modelo.validos.length} eventos consolidados; ${modelo.pendentes.length} pendentes/provisorios fora dos totais. Cancelados excluidos.`, true)
  paragrafo('Cobertura nao certificada: ausencia de CACL nao significa resultado zero. Sem calendario operacional, este relatorio nao declara o mes completo. Bombeios nao incluidos.')
  paragrafo('Percentual = saldo liquido / soma da movimentacao-base x 100; base zero: percentual indisponivel. Nao ha soma geral entre tipos de apuracao.')
  if (!modelo.grupos.length) paragrafo('Nenhum resultado consolidado para os filtros consultados.')
  for (const tipo of [...new Set(modelo.grupos.map(g => g.tipo))]) {
    espaco(110)
    paragrafo(nomeTipoResultado(tipo).toUpperCase(), true)
    paragrafo(tipo === 'tanque'
      ? 'Litros a 20 C. Base percentual: saidas a 20 C. Resultado: estoque fisico menos estoque esperado.'
      : tipo === 'descarga'
        ? 'Litros a 20 C. Base percentual: volume fisico recebido. Resultado: recebido menos nota fiscal.'
        : 'Resultado: volume ambiente menos volume a 20 C. Base percentual: volume ambiente das saidas; nao e perda fisica de tanque.')
    const grupos = modelo.grupos.filter(g => g.tipo === tipo)
    contextoTabela = nomeTipoResultado(tipo)
    tabela(['Base / empresa / produto', 'Base (L)', 'Sobras (L)', 'Perdas (L)', 'Liquido (L)', '%', 'Eventos'],
      [largura - 460, 90, 75, 75, 80, 80, 60], grupos.map(g => [
        [g.base, g.empresa, g.produto].filter(Boolean).join(' / '), num(g.resumo.movimentacaoBase), num(g.resumo.sobra),
        num(g.resumo.perda), num(g.resumo.liquido), pct(g.resumo.percentual), String(g.resumo.eventos)
      ]))
    const total = resumirSobrasPerdas(grupos.flatMap(g => g.linhas), 'tipo')[0]!
    paragrafo(`Total ${nomeTipoResultado(tipo)}: sobras ${num(total.sobra)} L | perdas ${num(total.perda)} L | liquido ${num(total.liquido)} L | ${pct(total.percentual)}`, true)
    paragrafo('Comparativo por produto: verde = sobra; vermelho = perda (mesma escala neste tipo).')
    const maximo = Math.max(1, ...grupos.flatMap(g => [g.resumo.sobra, g.resumo.perda]))
    for (const g of grupos) {
      const labels = quebrar([g.base, g.produto, g.empresa].filter(Boolean).join(' / '), 310, 8)
      const altura = Math.max(32, labels.length * 11 + 8)
      espaco(altura)
      labels.forEach((s, i) => texto(s, margem, y - i * 11, 8))
      pagina.drawRectangle({ x: 355, y: y - 2, width: 270 * g.resumo.sobra / maximo, height: 7, color: verde })
      pagina.drawRectangle({ x: 355, y: y - 13, width: 270 * g.resumo.perda / maximo, height: 7, color: vermelho })
      texto(`+ ${num(g.resumo.sobra)} L`, 640, y - 1, 8)
      texto(`- ${num(g.resumo.perda)} L`, 640, y - 12, 8)
      y -= altura
    }
  }
  if (modo === 'detalhado') {
    for (const g of modelo.grupos) {
      novaPagina()
      contextoTabela = [nomeTipoResultado(g.tipo), g.base, g.empresa, g.produto].filter(Boolean).join(' / ')
      paragrafo(contextoTabela, true)
      const percentualEvento = (e: EventoSobraPerda) => pct(percentualDasSomas(e.resultado_litros!, e.movimentacao_base_litros!))
      const valor = (e: EventoSobraPerda, chave: string) => {
        const d = e.detalhes && typeof e.detalhes === 'object' && !Array.isArray(e.detalhes) ? e.detalhes : {}
        return num(d[chave])
      }
      if (g.tipo === 'tanque') {
        tabela(['Data', 'CACL / tanque', 'Inicial 20 C', 'Entradas 20 C', 'Saidas 20 C', 'Fisico final 20 C', 'Resultado (L)', '%'],
          [65, 145, 90, 90, 90, 100, 110, largura - 690], g.linhas.map(e => [dataBr(e.data_operacional), `${e.referencia || '-'} / ${e.tanque_referencia || '-'}`,
            valor(e, 'abertura_20'), valor(e, 'entradas_20'), valor(e, 'saidas_20'), valor(e, 'fechamento_fisico_20'), num(e.resultado_litros), percentualEvento(e)]))
      } else {
        tabela(['Data', 'Ordem', 'NF', g.tipo === 'descarga' ? 'Fiscal 20 C (L)' : 'Ambiente (L)', 'Fisico 20 C (L)', 'Resultado (L)', '%'],
          [65, 85, 180, 115, 115, 120, largura - 680], g.linhas.map(e => [dataBr(e.data_operacional), e.referencia || '-', documentoSobraPerda(e),
            valor(e, g.tipo === 'descarga' ? 'volume_fiscal_20' : 'volume_ambiente'), valor(e, g.tipo === 'descarga' ? 'volume_fisico_20' : 'volume_20'), num(e.resultado_litros), percentualEvento(e)]))
      }
      paragrafo(`Subtotal: sobras ${num(g.resumo.sobra)} L | perdas ${num(g.resumo.perda)} L | liquido ${num(g.resumo.liquido)} L | ${pct(g.resumo.percentual)}`, true)
    }
  }
  if (modelo.pendentes.length) {
    contextoTabela = 'Pendencias fora dos totais'
    paragrafo('PENDENCIAS - NAO INCLUIDAS NOS TOTAIS', true)
    tabela(['Data', 'Tipo', 'Base / produto / tanque', 'Referencia', 'NF / CACL', 'Situacao'], [65, 110, largura - 525, 80, 150, 120],
      modelo.pendentes.map(e => [dataBr(e.data_operacional), nomeTipoResultado(e.tipo_resultado),
        `${e.terminal_nome || '-'} / ${e.produto_nome || '-'} / ${e.tanque_referencia || '-'}`, e.referencia || '-', documentoSobraPerda(e), e.status]))
  }
  const paginas = pdf.getPages()
  paginas.forEach((p, i) => p.drawText(`PetroHub | Dados da consulta autorizada | Pagina ${i + 1}/${paginas.length}`, { x: margem, y: 24, size: 8, font: fonte, color: azul }))
  return pdf.save()
}
