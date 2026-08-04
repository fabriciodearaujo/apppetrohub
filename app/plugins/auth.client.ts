export default defineNuxtPlugin(async () => {
  const userId = useAuthUserId()
  const auth = useAuthStore()

  if (userId.value && !auth.usuario) {
    try {
      await auth.carregarPerfil(userId.value)
    } catch {
      // perfil ausente / sem permissão — store já limpa, middleware redireciona
    }
  }

  watch(userId, async (next, prev) => {
    if (next && next !== prev) {
      try {
        await auth.carregarPerfil(next)
      } catch {
        // ignore — redirecionamento tratado nas páginas/middleware
      }
      return
    }

    if (!next) {
      auth.clear()
    }
  })
})
