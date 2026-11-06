/** Status do circuito / terminal (Flutter: status_term_* / status_circuito_*). */
export function ordemDisponivelNoCircuito(ordem: { tipo: string, data_ordem: string }, hoje: string, dataConsulta?: string) {
  // Uma consulta explícita à data futura deve mostrar sua programação,
  // sem antecipá-la na visão operacional de hoje.
  return ordem.tipo !== 'venda' || ordem.data_ordem <= hoje || ordem.data_ordem === dataConsulta
}

export const STATUS_CIRCUITO = [
  { value: '1', label: 'Programado', color: 'neutral' as const },
  { value: '2', label: 'Em fila', color: 'info' as const },
  { value: '3', label: 'Em operação', color: 'warning' as const },
  { value: '4', label: 'Liberado', color: 'success' as const }
] as const

export type StatusCircuito = (typeof STATUS_CIRCUITO)[number]['value']

export function labelStatusCircuito(status: string | null | undefined) {
  return STATUS_CIRCUITO.find(s => s.value === String(status ?? '1'))?.label || 'Programado'
}

export function colorStatusCircuito(status: string | null | undefined) {
  return STATUS_CIRCUITO.find(s => s.value === String(status ?? '1'))?.color || 'neutral'
}

export function proximoStatus(status: string | null | undefined): StatusCircuito | null {
  const n = Number(status ?? '1')
  if (n >= 4 || n < 1) return null
  return String(n + 1) as StatusCircuito
}

type OrdemComLado = {
  tipo?: string | null
  terminal_id_orig?: string | null
  terminal_id_dest?: string | null
  status_term_orig?: string | null
  status_term_dest?: string | null
}

type MovimentacaoComLado = {
  status_circuito_orig?: string | null
  status_circuito_dest?: string | null
}

/** Compra/entrada percorre o destino; venda/saída e demais ordens percorrem a origem. */
export function ordemEhEntrada(ordem: OrdemComLado) {
  return ordem.tipo === 'compra'
    || (!ordem.terminal_id_orig && Boolean(ordem.terminal_id_dest))
}

export function statusOrdemCircuito(ordem: OrdemComLado) {
  return ordemEhEntrada(ordem) ? ordem.status_term_dest : ordem.status_term_orig
}

export function statusMovimentacaoCircuito(
  movimento: MovimentacaoComLado,
  ordem: OrdemComLado
) {
  return ordemEhEntrada(ordem)
    ? movimento.status_circuito_dest
    : movimento.status_circuito_orig
}

export const FORMAS_PAGAMENTO = [
  { label: 'À vista', value: 'avista' },
  { label: 'Prazo', value: 'prazo' },
  { label: 'Cartão', value: 'cartao' },
  { label: 'Outro', value: 'outro' }
]
