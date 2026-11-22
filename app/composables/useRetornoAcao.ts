/**
 * Mantém o retorno da última ação na tela, além do aviso temporário.
 * Cada chamada possui estado próprio, sem compartilhar avisos entre páginas.
 */
export function useRetornoAcao() {
  const toast = useToast()
  const retorno = ref<{ titulo: string, descricao?: string, erro: boolean } | null>(null)

  function notificar(aviso: Parameters<typeof toast.add>[0]) {
    retorno.value = {
      titulo: String(aviso.title ?? ''),
      descricao: typeof aviso.description === 'string' ? aviso.description : undefined,
      erro: aviso.color === 'error' || aviso.color === 'warning'
    }
    return toast.add(aviso)
  }

  function limparRetorno() {
    retorno.value = null
  }

  return { retorno, notificar, limparRetorno }
}
