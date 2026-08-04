export default defineNuxtRouteMiddleware(async (to) => {
  const userId = useAuthUserId()
  const auth = useAuthStore()

  if (!userId.value) {
    return navigateTo('/login')
  }

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(userId.value)
    } catch {
      await auth.encerrarSessao()
      return navigateTo('/login')
    }
  }

  // Rede de segurança: sem perfil e sem carregamento em curso, o JWT não pode
  // sobreviver à navegação.
  if (!auth.usuario && !auth.carregando) {
    await auth.encerrarSessao()
    return navigateTo('/login')
  }

  if (auth.precisaTrocarSenha && to.path !== '/escolher-senha') {
    return navigateTo('/escolher-senha')
  }

  if (!auth.precisaTrocarSenha && to.path === '/escolher-senha') {
    return navigateTo('/')
  }
})
