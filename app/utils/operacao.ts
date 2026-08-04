export const STATUS_CACL = [
  { value: 'pendente', label: 'Pendente', color: 'warning' as const },
  { value: 'aguardando', label: 'Aguardando', color: 'info' as const },
  { value: 'emitido', label: 'Emitido', color: 'success' as const },
  { value: 'cancelado', label: 'Cancelado', color: 'error' as const }
] as const

export function labelStatusCacl(status: string | null | undefined) {
  return STATUS_CACL.find(s => s.value === String(status || '').toLowerCase())?.label || status || '—'
}

export function colorStatusCacl(status: string | null | undefined) {
  return STATUS_CACL.find(s => s.value === String(status || '').toLowerCase())?.color || 'neutral'
}

export const TIPOS_CACL = [
  { label: 'Verificação', value: 'verificacao' },
  { label: 'Movimentação', value: 'movimentacao' }
]

export function numOrNull(v: string | number | null | undefined): number | null {
  if (v === '' || v == null) return null
  const n = Number(v)
  return Number.isNaN(n) ? null : n
}

/** Diff volume final − inicial (positivo = entrada / sobra). */
export function diffVolumes(
  inicial: number | null | undefined,
  final: number | null | undefined
) {
  if (inicial == null || final == null) return null
  return Number(final) - Number(inicial)
}

export function labelStatusBombeio(b: {
  medicao_inicial_id?: string | null
  medicao_final_id?: string | null
  qtd_total_faturada?: number | null
  rateio?: boolean
}) {
  if (b.rateio) return { label: 'Finalizado', color: 'success' as const }
  if (b.qtd_total_faturada != null && Number(b.qtd_total_faturada) > 0) {
    return { label: 'Aguarda rateio', color: 'warning' as const }
  }
  if (b.medicao_inicial_id && b.medicao_final_id) {
    return { label: 'Aguarda faturamento', color: 'info' as const }
  }
  if (b.medicao_inicial_id || b.medicao_final_id) {
    return { label: 'Em andamento', color: 'warning' as const }
  }
  return { label: 'Aberto', color: 'neutral' as const }
}
