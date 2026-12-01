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
  const componentes = (['devolucao_armazenagem', 'tanque', 'descarga'] as const).map((tipo) => {
    const linhas = validos.filter(e => e.tipo_resultado === tipo)
    return { tipo, eventos: linhas.length, liquido: linhas.reduce((soma, e) => soma + e.resultado_litros!, 0) }
  })
  const liquido = componentes.reduce((soma, c) => soma + c.liquido, 0)
  // As saídas do CACL já aparecem nas vendas: não somar novamente sua base.
  // A base da devolução é ambiente; aqui usamos exclusivamente volume_20.
  const operacoes = new Map(validos.filter(e => e.tipo_resultado === 'descarga'
    || e.tipo_resultado === 'devolucao_armazenagem').map(e => [`${e.tipo_resultado}:${e.evento_id}`, e]))
  let compras20 = 0
  let vendas20 = 0
  let baseCompleta = true
  for (const e of operacoes.values()) {
    const detalhes = e.detalhes
    const volume = e.tipo_resultado === 'descarga'
      ? e.movimentacao_base_litros
      : detalhes && typeof detalhes === 'object' && !Array.isArray(detalhes)
        ? detalhes.volume_20
        : null
    if (typeof volume !== 'number' || !Number.isFinite(volume) || volume < 0) {
      baseCompleta = false
    } else if (e.tipo_resultado === 'descarga') compras20 += volume
    else vendas20 += volume
  }
  const movimentacao20 = compras20 + vendas20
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
    consolidado: { componentes, liquido, compras20, vendas20, movimentacao20, baseCompleta,
      percentual: baseCompleta ? percentualDasSomas(liquido, movimentacao20) : null },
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
  modo: ModoPdfSobrasPerdas, emitidoEm = new Date(), logoPng?: Uint8Array
): Promise<Uint8Array> {
  const { PDFDocument, StandardFonts, rgb } = await import('pdf-lib')
  const modelo = prepararSobrasPerdasPdf(eventos)
  const pdf = await PDFDocument.create()
  const logo = logoPng ? await pdf.embedPng(logoPng) : null
  pdf.setTitle(`Sobras e perdas - ${filtros.inicio} a ${filtros.fim}`)
  pdf.setAuthor('PETROSERRA')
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
    if (logo) {
      const dimensoes = logo.scaleToFit(48, 48)
      pagina.drawRectangle({ x: margem, y: h - 59, width: 52, height: 52, color: rgb(1, 1, 1) })
      pagina.drawImage(logo, { x: margem + (52 - dimensoes.width) / 2, y: h - 59 + (52 - dimensoes.height) / 2, ...dimensoes })
    }
    const inicioTexto = margem + (logo ? 64 : 0)
    texto(`PETROSERRA / SOBRAS E PERDAS / ${modo.toUpperCase()}`, inicioTexto, h - 27, 15, true, rgb(1, 1, 1))
    texto(`${dataBr(filtros.inicio)} a ${dataBr(filtros.fim)} | Emissao: ${emitidoEm.toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })} (Brasilia)`, inicioTexto, h - 48, 9, false, rgb(1, 1, 1))
  }
  function novaPagina() {
    pagina = pdf.addPage([w, h])
    y = h - 88
    cabecalho()
  }
  function espaco(n: number) {
    if (y - n < (modo === 'resumido' ? 85 : 48)) novaPagina()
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
  function tabela(headers: string[], widths: number[], rows: string[][], gerencial = false) {
    function linha(cells: string[], header = false) {
      const partes = cells.map((c, i) => quebrar(c, widths[i]! - 12, 8))
      const altura = Math.max(...partes.map(p => p.length)) * 11 + 10
      if (y - altura < (modo === 'resumido' ? 85 : 48)) {
        novaPagina()
        if (contextoTabela) paragrafo(`${contextoTabela} (continuacao)`, true)
        if (!header) linha(headers, true)
      }
      pagina.drawRectangle({ x: margem, y: y - altura + 4, width: largura, height: altura, color: header ? cinza : rgb(1, 1, 1) })
      let x = margem
      partes.forEach((ls, i) => {
        ls.forEach((s, j) => {
          const direita = gerencial && i > 0
          const pos = direita ? x + widths[i]! - 6 - (header ? bold : fonte).widthOfTextAtSize(seguro(s), 8) : x + 6
          const cor = !header && gerencial
            ? i === 1 ? verde : i === 2 ? vermelho : i === 3 ? (s.startsWith('-') ? vermelho : verde) : tinta
            : tinta
          texto(s, pos, y - 9 - j * 11, 8, header, cor)
        })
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
  function resumoPorTipo() {
    const tipos = [...new Set(modelo.grupos.map(g => g.tipo))]
    if (!tipos.length) {
      paragrafo(`Base: ${filtros.base}`)
      paragrafo(`Filtros: ${filtros.produto} / ${filtros.tanque}`)
      paragrafo('Nenhum resultado consolidado para os filtros consultados.', true)
    }
    for (const [indice, tipo] of tipos.entries()) {
      if (indice > 0) novaPagina()
      const grupos = modelo.grupos.filter(g => g.tipo === tipo)
      const total = resumirSobrasPerdas(grupos.flatMap(g => g.linhas), 'tipo')[0]!
      contextoTabela = nomeTipoResultado(tipo)
      paragrafo(tipo === 'tanque' ? 'RESULTADO DOS TANQUES' : nomeTipoResultado(tipo).toUpperCase(), true)
      paragrafo(`Base: ${filtros.base} | ${filtros.produto} | ${filtros.tanque}`)
      paragrafo(`${total.eventos} eventos consolidados | ${modelo.pendentes.filter(e => e.tipo_resultado === tipo).length} pendentes fora dos totais`)
      const cards = [
        { titulo: 'SOBRAS', valor: total.sobra, cor: verde },
        { titulo: 'PERDAS', valor: total.perda, cor: vermelho },
        { titulo: 'SALDO LIQUIDO', valor: total.liquido, cor: total.liquido < 0 ? vermelho : verde }
      ]
      const cardW = (largura - 24) / 3
      cards.forEach((card, i) => {
        const x = margem + i * (cardW + 12)
        pagina.drawRectangle({ x, y: y - 63, width: cardW, height: 63, color: cinza })
        texto(card.titulo, x + 12, y - 17, 9, true)
        const valor = `${num(card.valor)} L`
        const size = Math.min(22, (cardW - 24) / bold.widthOfTextAtSize(seguro(valor), 1))
        texto(valor, x + 12, y - 45, size, true, card.cor)
      })
      y -= 83
      tabela(['Produto / base / empresa', 'Sobras (L)', 'Perdas (L)', 'Saldo (L)', '%'],
        [largura - 440, 115, 115, 120, 90], grupos.map(g => [
          [g.produto, g.base, g.empresa].filter(Boolean).join(' / '),
          num(g.resumo.sobra), num(g.resumo.perda), num(g.resumo.liquido), pct(g.resumo.percentual)
        ]), true)
      espaco(65)
      paragrafo(`Indice do tipo: ${pct(total.percentual)} | Movimentacao-base: ${num(total.movimentacaoBase)} L`, true)
      paragrafo(tipo === 'tanque'
        ? 'Tanques: fisico menos esperado, a 20 C. Percentual sobre as saidas a 20 C.'
        : tipo === 'descarga'
          ? 'Descargas: recebido menos nota fiscal, a 20 C. Percentual sobre o volume recebido.'
          : 'Armazenagem: ambiente menos 20 C. Percentual sobre as saidas ambiente; nao e perda fisica de tanque.')
    }
  }
  cabecalho()
  paragrafo('CONSOLIDADO LIQUIDO (L)', true)
  paragrafo(`Filtros: ${filtros.base} | ${filtros.produto} | ${filtros.tanque}`)
  paragrafo(`Tipos selecionados: ${filtros.tipos.map(nomeTipoResultado).join(', ')}.`)
  contextoTabela = 'Consolidado liquido'
  tabela(['Componente', 'Eventos consolidados', 'Liquido (L)'], [largura - 300, 150, 150],
    modelo.consolidado.componentes.map(c => [nomeTipoResultado(c.tipo), String(c.eventos), num(c.liquido)]))
  pagina.drawRectangle({ x: margem, y: y - 100, width: largura, height: 100, color: cinza })
  texto('CONSOLIDADO LIQUIDO (L)', margem + 12, y - 18, 10, true)
  const totalConsolidado = `${num(modelo.consolidado.liquido)} L`
  const tamanhoTotal = Math.min(24, (largura - 24) / bold.widthOfTextAtSize(seguro(totalConsolidado), 1))
  texto(totalConsolidado, margem + 12, y - 49, tamanhoTotal, true, modelo.consolidado.liquido < 0 ? vermelho : verde)
  texto(`PERCENTUAL LIQUIDO: ${pct(modelo.consolidado.percentual)}`, margem + 12, y - 74, 12, true,
    modelo.consolidado.liquido < 0 ? vermelho : verde)
  texto(`Base compras + vendas a 20 C: ${modelo.consolidado.baseCompleta ? `${num(modelo.consolidado.movimentacao20)} L` : 'indisponivel (dados incompletos)'}`, margem + 12, y - 90, 9)
  y -= 120
  paragrafo('Percentual liquido = consolidado liquido / (compras + vendas a 20 C) x 100. Cada operacao conta uma vez; a base dos CACLs nao e somada novamente.')
  paragrafo('Base restrita as compras e vendas consolidadas nos filtros selecionados. Sem base positiva ou com volume a 20 C ausente, percentual indisponivel.')
  paragrafo('Soma dos liquidos: devolucao de armazenagem + tanques + descargas. Valores negativos reduzem o total.')
  paragrafo('Somente eventos consolidados nos filtros consultados. Pendentes, provisorios e cancelados nao entram na soma.')
  paragrafo('Componente sem eventos consolidados contribui com zero; isso nao comprova ausencia de movimentacao ou cobertura completa.')
  paragrafo('Indicador combinado de apuracoes distintas: nao representa lucro financeiro nem exclusivamente ganho fisico.')
  novaPagina()
  contextoTabela = ''
  if (modo === 'resumido') {
    resumoPorTipo()
  } else {
    paragrafo(`Filtros: ${filtros.base} | ${filtros.produto} | ${filtros.tanque}`)
    paragrafo(`Tipos: ${filtros.tipos.map(nomeTipoResultado).join(', ')}. Empresas identificadas em cada grupo.`)
    paragrafo(`Situacao: ${modelo.validos.length} eventos consolidados; ${modelo.pendentes.length} pendentes/provisorios fora dos totais. Cancelados excluidos.`, true)
    paragrafo('Cobertura nao certificada: ausencia de CACL nao significa resultado zero. Sem calendario operacional, este relatorio nao declara o mes completo. Bombeios nao incluidos.')
    paragrafo('Percentual por tipo = saldo liquido / soma da movimentacao-base x 100; base zero: percentual indisponivel. O consolidado combina os liquidos, sem somar percentuais.')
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
    {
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
  }
  if (modelo.pendentes.length) {
    if (modo === 'resumido') {
      espaco(160)
      contextoTabela = 'Pendencias fora dos totais'
      paragrafo('PENDENCIAS FORA DOS TOTAIS', true)
      paragrafo(`Registros pendentes: ${modelo.pendentes.length}. Consulte o PDF detalhado para identificar cada ordem ou CACL.`)
      const gruposPendentes = new Map<string, { tipo: string, base: string, produto: string, status: string, quantidade: number }>()
      for (const e of modelo.pendentes) {
        const chave = JSON.stringify([e.tipo_resultado, e.terminal_id ?? e.terminal_nome, e.produto_id ?? e.produto_nome, e.status])
        const grupo = gruposPendentes.get(chave) ?? { tipo: e.tipo_resultado, base: e.terminal_nome || 'Base não informada', produto: e.produto_nome || 'Produto não informado', status: e.status, quantidade: 0 }
        grupo.quantidade++
        gruposPendentes.set(chave, grupo)
      }
      const situacoes: Record<string, string> = { pendente_fiscal: 'Volume fiscal pendente', pendente_certificado: 'Certificado pendente', historico_sem_certificado: 'Fisico registrado; certificado digital ausente', pendente_saida: 'Saida pendente', provisorio: 'Conversao provisoria', pendente_fechamento: 'Fechamento pendente', consolidado: 'Valores incompletos' }
      tabela(['Tipo', 'Base / produto', 'Pendencia', 'Registros'], [150, largura - 390, 170, 70],
        [...gruposPendentes.values()].map(g => [nomeTipoResultado(g.tipo), `${g.base} / ${g.produto}`, situacoes[g.status] || g.status, String(g.quantidade)]))
    } else {
      contextoTabela = 'Pendencias fora dos totais'
      paragrafo('PENDENCIAS - NAO INCLUIDAS NOS TOTAIS', true)
      tabela(['Data', 'Tipo', 'Base / produto / tanque', 'Referencia', 'NF / CACL', 'Situacao'], [65, 110, largura - 525, 80, 150, 120],
        modelo.pendentes.map(e => [dataBr(e.data_operacional), nomeTipoResultado(e.tipo_resultado),
          `${e.terminal_nome || '-'} / ${e.produto_nome || '-'} / ${e.tanque_referencia || '-'}`, e.referencia || '-', documentoSobraPerda(e), e.status]))
    }
  }
  const paginas = pdf.getPages()
  if (modo === 'resumido') paginas.forEach((p) => {
    p.drawText('Tipos de apuracao separados. Percentuais pela razao das somas; base zero: indisponivel. Bombeios nao incluidos.', { x: margem, y: 53, size: 8, font: fonte, color: tinta })
    p.drawText('Cancelados excluidos. Ausencia de CACL nao significa resultado zero nem confirma cobertura completa do periodo.', { x: margem, y: 40, size: 8, font: fonte, color: tinta })
  })
  paginas.forEach((p, i) => p.drawText(`PETROSERRA | Dados da consulta autorizada | Pagina ${i + 1}/${paginas.length}`, { x: margem, y: 24, size: 8, font: fonte, color: azul }))
  return pdf.save()
}
