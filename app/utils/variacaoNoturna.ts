const horarioSaoPaulo = new Intl.DateTimeFormat('en-US', {
  timeZone: 'America/Sao_Paulo',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23'
})

export function deslocarDataISO(data: string, dias: number): string {
  const instante = new Date(`${data}T12:00:00Z`)
  instante.setUTCDate(instante.getUTCDate() + dias)
  return instante.toISOString().slice(0, 10)
}

export function dataHojeSaoPaulo(): string {
  return dataHoraSaoPaulo(new Date().toISOString()).slice(0, 10)
}

export function dataHoraSaoPaulo(instante: string): string {
  const partes = Object.fromEntries(
    horarioSaoPaulo.formatToParts(new Date(instante)).map(parte => [parte.type, parte.value])
  )
  return `${partes.year}-${partes.month}-${partes.day}T${partes.hour}:${partes.minute}:${partes.second}`
}

export function ocorreuNaNoite(
  instante: string,
  dataFechamento: string,
  horarioFechamento: string,
  dataAbertura: string,
  horarioAbertura: string
): boolean {
  const momento = dataHoraSaoPaulo(instante)
  const inicio = `${dataFechamento}T${horarioFechamento.slice(0, 8)}`
  const fim = `${dataAbertura}T${horarioAbertura.slice(0, 8)}`
  return momento > inicio && momento <= fim
}

export function calcularVariacaoNoturna(
  fechamento20: number,
  abertura20: number,
  entradas20: number,
  saidas20: number
): number {
  return Number((abertura20 - (fechamento20 + entradas20 - saidas20)).toFixed(3))
}
