import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

interface Body {
  novaSenha?: string
}

/**
 * Troca obrigatória da senha temporária. Não pede a senha atual porque o
 * usuário já está autenticado; a coluna `senha_temporaria` só pode ser
 * baixada aqui, nunca pelo browser.
 */
export default defineEventHandler(async (event) => {
  const usuario = await requireUser(event)
  const { novaSenha } = await readBody<Body>(event) || {}

  if (!novaSenha || novaSenha.length < 6) {
    throw createError({ statusCode: 400, message: 'A senha deve ter pelo menos 6 caracteres.' })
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
