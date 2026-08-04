/** Status do circuito / terminal (Flutter: status_term_* / status_circuito_*). */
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

export const FORMAS_PAGAMENTO = [
  { label: 'À vista', value: 'avista' },
  { label: 'Prazo', value: 'prazo' },
  { label: 'Cartão', value: 'cartao' },
  { label: 'Outro', value: 'outro' }
]
