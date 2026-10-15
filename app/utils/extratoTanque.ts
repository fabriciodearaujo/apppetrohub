const FUSO_OPERACIONAL = 'America/Sao_Paulo'
const DIA_MS = 24 * 60 * 60 * 1000

export interface MovimentoExtrato {
  id: string
  data_mov: string
  created_at: string
  tipo_mov: string | null
  entrada_vinte: number
  saida_vinte: number
}

function dataUtc(data: string) {
  const partes = /^(\d{4})-(\d{2})-(\d{2})$/.exec(data)
  if (!partes) throw new Error('Data operacional inválida.')
  const instante = Date.UTC(Number(partes[1]), Number(partes[2]) - 1, Number(partes[3]))
  if (new Date(instante).toISOString().slice(0, 10) !== data) {
    throw new Error('Data operacional inválida.')
  }
  return instante
}

function deslocamentoMinutos(instante: number) {
  const nome = new Intl.DateTimeFormat('en-US', {
    timeZone: FUSO_OPERACIONAL,
    timeZoneName: 'shortOffset'
  }).formatToParts(new Date(instante)).find(parte => parte.type === 'timeZoneName')?.value
  const partes = /^GMT([+-])(\d{1,2})(?::(\d{2}))?$/.exec(nome || '')
  if (!partes) throw new Error('Não foi possível determinar o fuso operacional.')
  const minutos = Number(partes[2]) * 60 + Number(partes[3] || 0)
  return partes[1] === '+' ? minutos : -minutos
}

function meiaNoiteOperacionalUtc(data: string) {
  const meiaNoiteUtc = dataUtc(data)
  let instante = meiaNoiteUtc
  // A segunda consulta cobre a eventual mudança de offset perto da meia-noite.
  for (let i = 0; i < 2; i++) {
    instante = meiaNoiteUtc - deslocamentoMinutos(instante) * 60_000
  }
  return new Date(instante).toISOString()
}

export function hojeOperacional(instante = new Date()) {
  const partes = new Intl.DateTimeFormat('en-US', {
    timeZone: FUSO_OPERACIONAL,
    year: 'numeric', month: '2-digit', day: '2-digit'
  }).formatToParts(instante)
  const valor = (tipo: string) => partes.find(parte => parte.type === tipo)?.value
  return `${valor('year')}-${valor('month')}-${valor('day')}`
}

/** Limite final exclusivo, alinhado ao dia operacional usado pelo CACL. */
export function intervaloDiaOperacional(data: string) {
  const proximoDia = new Date(dataUtc(data) + DIA_MS).toISOString().slice(0, 10)
  return { inicio: meiaNoiteOperacionalUtc(data), fim: meiaNoiteOperacionalUtc(proximoDia) }
}

/** O saldo de implantação do próprio dia já integra o saldo inicial da RPC. */
export function montarExtratoDiario<T extends MovimentoExtrato>(saldoInicial: number, movimentos: T[]) {
  const implantacoes = movimentos.filter(movimento => movimento.tipo_mov === 'saldo_inicial')
  const operacionais = movimentos
    .filter(movimento => movimento.tipo_mov !== 'saldo_inicial')
    .sort((a, b) => Date.parse(a.data_mov) - Date.parse(b.data_mov)
      || Date.parse(a.created_at) - Date.parse(b.created_at)
      || a.id.localeCompare(b.id))

  let saldo = saldoInicial
  const linhas = operacionais.map((movimento) => {
    saldo += Number(movimento.entrada_vinte || 0) - Number(movimento.saida_vinte || 0)
    return { ...movimento, saldoAposVinte: saldo }
  })

  return { linhas, implantacoes, saldoFinal: saldo }
}
