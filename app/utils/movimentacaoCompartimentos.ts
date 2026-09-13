type ReferenciaCompartimentos = {
  compartimentos?: unknown
  n_compartimento?: number | null
}

/** O número antigo permanece como referência para movimentações anteriores ao agrupamento. */
export function numerosCompartimentos(movimento: ReferenciaCompartimentos): number[] {
  const numeros = Array.isArray(movimento.compartimentos)
    ? movimento.compartimentos.flatMap((item: unknown) => {
        if (!item || typeof item !== 'object' || !('numero' in item)) return []
        const numero = item.numero
        return typeof numero === 'number' && Number.isInteger(numero) && numero > 0
          ? [numero]
          : []
      })
    : []
  if (!numeros.length && movimento.n_compartimento != null) {
    const numero = movimento.n_compartimento
    if (Number.isInteger(numero) && numero > 0) numeros.push(numero)
  }
  return [...new Set(numeros)].sort((a, b) => a - b)
}

export function numerosCompartimentosMovimentos(movimentos: ReferenciaCompartimentos[]): number[] {
  return [...new Set(movimentos.flatMap(numerosCompartimentos))].sort((a, b) => a - b)
}
