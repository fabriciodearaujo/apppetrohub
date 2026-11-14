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

export function dataHojeSaoPaulo(instante = new Date()): string {
  return dataHoraSaoPaulo(instante.toISOString()).slice(0, 10)
}

export function agoraSaoPauloInput(instante = new Date()): string {
  return dataHoraSaoPaulo(instante.toISOString()).slice(0, 16)
}

export function primeiroDiaMesSaoPaulo(instante = new Date()): string {
  return `${dataHojeSaoPaulo(instante).slice(0, 7)}-01`
}

export function dataHoraSaoPaulo(instante: string): string {
  const partes = Object.fromEntries(
    horarioSaoPaulo.formatToParts(new Date(instante)).map(parte => [parte.type, parte.value])
  )
  return `${partes.year}-${partes.month}-${partes.day}T${partes.hour}:${partes.minute}:${partes.second}`
}

/** Converte o valor sem fuso de um campo datetime-local para um instante UTC. */
export function dataHoraSaoPauloParaUtc(valor: string): string {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?$/.test(valor)) {
    throw new Error('Data e hora operacional inválidas.')
  }
  const baseUtc = Date.parse(`${valor}Z`)
  if (!Number.isFinite(baseUtc)) throw new Error('Data e hora operacional inválidas.')
  let instante = baseUtc
  for (let i = 0; i < 2; i++) {
    const nome = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Sao_Paulo',
      timeZoneName: 'shortOffset'
    }).formatToParts(new Date(instante)).find(parte => parte.type === 'timeZoneName')?.value
    const partes = /^GMT([+-])(\d{1,2})(?::(\d{2}))?$/.exec(nome || '')
    if (!partes) throw new Error('Fuso operacional indisponível.')
    const minutos = (Number(partes[2]) * 60 + Number(partes[3] || 0)) * (partes[1] === '+' ? 1 : -1)
    instante = baseUtc - minutos * 60_000
  }
  if (!dataHoraSaoPaulo(new Date(instante).toISOString()).startsWith(valor)) {
    throw new Error('Data e hora operacional inexistentes.')
  }
  return new Date(instante).toISOString()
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
  abertura20: number,
  fechamento20: number,
  entradas20: number,
  saidas20: number
): number {
  return Number((fechamento20 - (abertura20 + entradas20 - saidas20)).toFixed(3))
}
