/** Tanques no DB em m³; na UI em litros. */
export function m3ParaLitros(m3: number[]) {
  return m3.map(v => Math.round(Number(v) * 1000))
}

export function litrosParaM3(litros: number[]) {
  return litros.map(v => Number((Number(v) / 1000).toFixed(3)))
}

export function parseTanquesLitros(texto: string): number[] {
  return texto
    .split(/[,;\s]+/)
    .map(s => s.trim())
    .filter(Boolean)
    .map(s => Number(s.replace(/\./g, '').replace(',', '.')))
    .filter(n => !Number.isNaN(n) && n > 0)
}

export function formatTanquesLitros(m3: number[] | null | undefined) {
  if (!m3?.length) return '—'
  return m3ParaLitros(m3)
    .map(litros => litros.toLocaleString('pt-BR'))
    .join(', ')
}

export function normalizarPlaca(placa: string) {
  return placa.replace(/[^a-zA-Z0-9]/g, '').toUpperCase()
}
