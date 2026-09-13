export type DadosLaboratoriais = {
  temp_amostra: number
  densid_obs: number
  temp_ct: number
}

export type MedicaoCompartimento = DadosLaboratoriais & { numero: number }

/** Campos vazios não representam uma medição de zero. Aceita vírgula decimal. */
export function numeroLaboratorial(valor: unknown): number | null {
  if (typeof valor !== 'string' && typeof valor !== 'number') return null
  const texto = String(valor).trim()
  if (!/^-?\d+(?:[.,]\d+)?$/.test(texto)) return null
  const numero = Number(texto.replace(',', '.'))
  return Number.isFinite(numero) ? numero : null
}

export function lerDadosLaboratoriais(entrada: {
  temp_amostra: unknown
  densid_obs: unknown
  temp_ct: unknown
}): DadosLaboratoriais | null {
  const tempAmostra = numeroLaboratorial(entrada.temp_amostra)
  const densidade = numeroLaboratorial(entrada.densid_obs)
  const tempCt = numeroLaboratorial(entrada.temp_ct)
  if (tempAmostra === null || densidade === null || densidade <= 0 || tempCt === null) return null
  return {
    temp_amostra: tempAmostra,
    densid_obs: densidade < 10 ? densidade * 1000 : densidade,
    temp_ct: tempCt
  }
}
