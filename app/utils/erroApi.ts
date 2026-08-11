/** Extrai a mensagem legível de um erro do `$fetch` (h3 devolve em `data`). */
export function mensagemDeErro(e: unknown, fallback: string) {
  const erro = e as {
    statusMessage?: string
    message?: string
    data?: { statusMessage?: string, message?: string }
  }

  return erro?.data?.message
    || erro?.data?.statusMessage
    || erro?.statusMessage
    || erro?.message
    || fallback
}
