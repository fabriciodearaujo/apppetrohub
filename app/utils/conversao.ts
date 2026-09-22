/** Fallback CTL aproximado quando a tabela não cobre o ponto. */
export function fcvFormula(tempObs: number, dens20: number) {
  // Coeficiente térmico aproximado (petróleo leve) — não substitui ASTM oficial
  const alpha = dens20 < 780 ? 0.0011 : 0.0009
  const fcv = 1 - alpha * (tempObs - 20)
  return Number(Math.max(0.95, Math.min(1.05, fcv)).toFixed(4))
}

export function dens20Formula(tempObs: number, densObs: number) {
  const alpha = densObs < 780 ? 0.0011 : 0.0009
  const d20 = densObs * (1 + alpha * (tempObs - 20))
  return Number(d20.toFixed(1))
}

export function normalizarDens(d: number) {
  // Aceita 0.740 ou 740
  return d < 10 ? d * 1000 : d
}

export function isAlcoolProduto(produto: { tabela_alcool?: boolean | null } | null | undefined) {
  return !!produto?.tabela_alcool
}

/** Volume a 20°C a partir do ambiente × FCV. */
export function volume20FromAmb(volAmb: number, fcv: number) {
  return Number((volAmb * fcv).toFixed(3))
}

/**
 * O CACL segue a convenção operacional da planilha oficial da base:
 * primeiro arredonda a arqueação para litros inteiros e, depois de aplicar
 * o FCV, arredonda novamente o volume corrigido para litros inteiros.
 */
export function volume20CaclFromAmb(volAmb: number, fcv: number) {
  return Math.round(Math.round(volAmb) * fcv)
}
