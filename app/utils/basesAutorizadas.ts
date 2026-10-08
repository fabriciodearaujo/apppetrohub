export interface BaseAutorizada {
  id: string
  nome: string
}

export function escolherBaseAtiva(
  bases: BaseAutorizada[],
  baseSalvaId: string | null | undefined,
  basePrincipalId: string | null | undefined
): BaseAutorizada | undefined {
  return bases.find(base => base.id === baseSalvaId)
    ?? bases.find(base => base.id === basePrincipalId)
    ?? bases[0]
}
