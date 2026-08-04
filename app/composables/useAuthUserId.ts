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

export function useAuthUserEmail() {
  const user = useSupabaseUser()
  return computed(() => {
    const email = user.value?.email
    return typeof email === 'string' && email ? email : null
  })
}
