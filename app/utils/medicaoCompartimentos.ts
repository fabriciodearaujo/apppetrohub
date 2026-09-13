export type DadosLaboratoriais = {
  temp_amostra: number
  densid_obs: number
  temp_ct: number
}

export type EntradaMedicaoCompartimento = {
  numero: number
  temp_amostra: string | number
  densid_obs: string | number
  temp_ct: string | number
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

/** Média simples das amostras; não pondera volumes nem arredonda antes da conversão. */
export function calcularMedicaoCompartimentos(entradas: EntradaMedicaoCompartimento[]): {
  medias: DadosLaboratoriais
  medicoes: MedicaoCompartimento[]
} | null {
  if (!entradas.length) return null
  const numeros = new Set<number>()
  const medicoes: MedicaoCompartimento[] = []
  for (const entrada of entradas) {
    if (!Number.isInteger(entrada.numero) || entrada.numero < 1 || numeros.has(entrada.numero)) return null
    const dados = lerDadosLaboratoriais(entrada)
    if (!dados) return null
    numeros.add(entrada.numero)
    medicoes.push({ numero: entrada.numero, ...dados })
  }
  return {
    medias: {
      temp_amostra: medicoes.reduce((soma, item) => soma + item.temp_amostra, 0) / medicoes.length,
      densid_obs: medicoes.reduce((soma, item) => soma + item.densid_obs, 0) / medicoes.length,
      temp_ct: medicoes.reduce((soma, item) => soma + item.temp_ct, 0) / medicoes.length
    },
    medicoes
  }
}
