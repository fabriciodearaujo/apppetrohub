import { dataHojeSaoPaulo, deslocarDataISO } from './variacaoNoturna.ts'

export function litros(n: number | null | undefined) {
  if (n == null || Number.isNaN(Number(n))) return '—'
  return new Intl.NumberFormat('pt-BR', { maximumFractionDigits: 0 }).format(Number(n))
}

export function hojeISO() {
  return dataHojeSaoPaulo()
}

export function ontemISO() {
  return deslocarDataISO(dataHojeSaoPaulo(), -1)
}
