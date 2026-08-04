export default defineNuxtRouteMiddleware(async (to) => {
  const user = useSupabaseUser()
  const auth = useAuthStore()

  if (!user.value) {
    return navigateTo('/login')
  }

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(user.value.id)
    } catch {
      return navigateTo('/login')
    }
  }

  if (auth.precisaTrocarSenha && to.path !== '/escolher-senha') {
    return navigateTo('/escolher-senha')
  }

  if (!auth.precisaTrocarSenha && to.path === '/escolher-senha') {
    return navigateTo('/')
  }
})
