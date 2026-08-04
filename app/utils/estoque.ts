export function litros(n: number | null | undefined) {
  if (n == null || Number.isNaN(Number(n))) return '—'
  return new Intl.NumberFormat('pt-BR', { maximumFractionDigits: 0 }).format(Number(n))
}

export function hojeISO() {
  return new Date().toISOString().slice(0, 10)
}

export function ontemISO() {
  const d = new Date()
  d.setDate(d.getDate() - 1)
  return d.toISOString().slice(0, 10)
}
