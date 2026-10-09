/**
 * ID do usuário autenticado.
 *
 * `useSupabaseUser()` do @nuxtjs/supabase v2 devolve as claims do JWT
 * (`sub`, `email`, `role`…), não o objeto `User`. Portanto o ID está em `sub`.
 */
export function useAuthUserId() {
  const user = useSupabaseUser()
  return computed(() => {
    const sub = user.value?.sub
    return typeof sub === 'string' && sub ? sub : null
  })
}

/** Recupera o ID da sessão válida quando as claims ainda não hidrataram. */
export async function recuperarAuthUserId(): Promise<string | null> {
  const userId = useAuthUserId()
  if (userId.value) return userId.value

  const session = useSupabaseSession()
  const client = useSupabaseClient()
  if (!session.value) {
    const { data, error } = await client.auth.getSession()
    if (error) throw error
    if (!data.session) return null
    session.value = data.session
  }

  const { data, error } = await client.auth.getUser()
  if (error) throw error
  return data.user?.id ?? null
}

export function useAuthUserEmail() {
  const user = useSupabaseUser()
  return computed(() => {
    const email = user.value?.email
    return typeof email === 'string' && email ? email : null
  })
}
