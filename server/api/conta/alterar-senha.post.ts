import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

interface Body {
  senhaAtual?: string
  novaSenha?: string
}

export default defineEventHandler(async (event) => {
  const usuario = await requireUser(event)
  const { senhaAtual, novaSenha } = await readBody<Body>(event) || {}

  if (!senhaAtual || !novaSenha) {
    throw createError({ statusCode: 400, message: 'Informe a senha atual e a nova senha.' })
  }
  if (novaSenha.length < 6) {
    throw createError({ statusCode: 400, message: 'A nova senha deve ter pelo menos 6 caracteres.' })
  }
  if (novaSenha === senhaAtual) {
    throw createError({ statusCode: 400, message: 'A nova senha deve ser diferente da atual.' })
  }

  const { url, key } = useRuntimeConfig(event).public.supabase

  // Valida a senha atual sem reemitir a sessão do navegador: chamada isolada
  // ao endpoint de token, cujo resultado é descartado.
  try {
    await $fetch(`${url}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: {
        'apikey': key,
        'Content-Type': 'application/json'
      },
      body: { email: usuario.email, password: senhaAtual }
    })
  } catch {
    throw createError({ statusCode: 400, message: 'Senha atual incorreta.' })
  }

  const service = serverSupabaseServiceRole<Database>(event)

  const { error: updateAuthError } = await service.auth.admin.updateUserById(usuario.id, {
    password: novaSenha
  })
  if (updateAuthError) {
    throw createError({ statusCode: 400, message: updateAuthError.message })
  }

  const { error: updatePerfilError } = await service
    .from('usuarios')
    .update({ senha_temporaria: false })
    .eq('id', usuario.id)

  if (updatePerfilError) {
    throw createError({ statusCode: 500, message: updatePerfilError.message })
  }

  return { ok: true }
})
