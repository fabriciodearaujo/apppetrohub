export default defineNuxtPlugin(async () => {
  const user = useSupabaseUser()
  const auth = useAuthStore()

  if (user.value?.id && !auth.usuario) {
    try {
      await auth.carregarPerfil(user.value.id)
    } catch {
      // perfil ausente / sem permissão — store já limpa / desloga
    }
  }

  watch(user, async (next, prev) => {
    if (next?.id && next.id !== prev?.id) {
      try {
        await auth.carregarPerfil(next.id)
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
