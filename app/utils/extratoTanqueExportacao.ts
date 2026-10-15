import type { MovimentoExtrato } from './extratoTanque'

export interface LinhaExportacao extends MovimentoExtrato {
  descricao: string | null
  entrada_amb: number
  saida_amb: number
  saldoAposVinte: number
}

export interface DadosExportacaoExtrato<T extends LinhaExportacao> {
  base: string
  tanque: string
  produto: string
  data: string
  saldoInicial: number
  saldoFinal: number
  implantacaoIncluida: number
  linhas: T[]
  origem: (movimento: T) => string
  referencia: (movimento: T) => string
}

export function montarLinhasExtratoXlsx<T extends LinhaExportacao>(dados: DadosExportacaoExtrato<T>) {
  const numero = (valor: number | null | undefined) => Number(valor || 0)
  const hora = new Intl.DateTimeFormat('pt-BR', {
    timeZone: 'America/Sao_Paulo', hour: '2-digit', minute: '2-digit', hour12: false
  })
  const entradasAmb = dados.linhas.reduce((soma, linha) => soma + numero(linha.entrada_amb), 0)
  const entradasVinte = dados.linhas.reduce((soma, linha) => soma + numero(linha.entrada_vinte), 0)
  const saidasAmb = dados.linhas.reduce((soma, linha) => soma + numero(linha.saida_amb), 0)
  const saidasVinte = dados.linhas.reduce((soma, linha) => soma + numero(linha.saida_vinte), 0)

  const linhas: Array<Array<string | number>> = [
    ['Extrato diário por tanque'],
    ['Base', dados.base, 'Tanque', dados.tanque],
    ['Produto', dados.produto, 'Data operacional', dados.data],
    ['Saldo inicial a 20 °C (L)', dados.saldoInicial],
    ['Implantação incluída na abertura (L)', dados.implantacaoIncluida],
    ['Movimentações', dados.linhas.length],
    [],
    ['Hora', 'Descrição', 'Origem', 'Referência', 'Entrada amb. (L)', 'Entrada 20 °C (L)', 'Saída amb. (L)', 'Saída 20 °C (L)', 'Saldo 20 °C (L)']
  ]

  for (const movimento of dados.linhas) {
    linhas.push([
      hora.format(new Date(movimento.data_mov)),
      movimento.descricao || movimento.tipo_mov || '—',
      dados.origem(movimento),
      dados.referencia(movimento),
      numero(movimento.entrada_amb),
      numero(movimento.entrada_vinte),
      numero(movimento.saida_amb),
      numero(movimento.saida_vinte),
      numero(movimento.saldoAposVinte)
    ])
  }

  linhas.push(['Totais', '', '', '', entradasAmb, entradasVinte, saidasAmb, saidasVinte, dados.saldoFinal])
  linhas.push(['Saldo final a 20 °C (L)', dados.saldoFinal])
  return { linhas, ultimaLinhaDados: 8 + dados.linhas.length }
}
