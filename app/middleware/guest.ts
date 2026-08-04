export default defineNuxtRouteMiddleware(async () => {
  const userId = useAuthUserId()
  if (!userId.value) return

  const auth = useAuthStore()

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(userId.value)
    } catch {
      await auth.encerrarSessao()
      return
    }
  }

  if (!auth.usuario) {
    if (!auth.carregando) await auth.encerrarSessao()
    return
  }

  if (auth.precisaTrocarSenha) {
    return navigateTo('/escolher-senha')
  }

  return navigateTo('/')
})
