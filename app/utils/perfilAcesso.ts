export class PerfilAcessoNegado extends Error {
  constructor(message: string) {
    super(message)
    this.name = 'PerfilAcessoNegado'
  }
}

export function acessoNegadoNoPerfil(error: unknown): error is PerfilAcessoNegado {
  return error instanceof PerfilAcessoNegado
}
