export default defineNuxtRouteMiddleware(async () => {
  const user = useSupabaseUser()
  if (!user.value) return

  const auth = useAuthStore()

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(user.value.id)
    } catch {
      return
    }
  }

  if (auth.precisaTrocarSenha) {
    return navigateTo('/escolher-senha')
  }

  return navigateTo('/')
})
