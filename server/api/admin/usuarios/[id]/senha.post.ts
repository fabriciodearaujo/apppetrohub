import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

interface Body {
  senha?: string
}

/** Redefine a senha de outro usuário e força a troca no próximo acesso. */
export default defineEventHandler(async (event) => {
  await requireAdmin(event)

  const id = getRouterParam(event, 'id')
  if (!id) {
    throw createError({ statusCode: 400, message: 'Usuário não informado.' })
  }

  const { senha } = await readBody<Body>(event) || {}
  if (!senha || senha.length < 6) {
    throw createError({ statusCode: 400, message: 'A senha temporária deve ter pelo menos 6 caracteres.' })
  }

  const service = serverSupabaseServiceRole<Database>(event)

  const { data: alvo, error: buscaError } = await service
    .from('usuarios')
    .select('id')
    .eq('id', id)
    .maybeSingle()

  if (buscaError) {
    throw createError({ statusCode: 500, message: buscaError.message })
  }
  if (!alvo) {
    throw createError({ statusCode: 404, message: 'Usuário não encontrado.' })
  }

  const { error: authError } = await service.auth.admin.updateUserById(id, { password: senha })
  if (authError) {
    throw createError({ statusCode: 400, message: authError.message })
  }

  const { error: perfilError } = await service
    .from('usuarios')
    .update({ senha_temporaria: true })
    .eq('id', id)

  if (perfilError) {
    throw createError({ statusCode: 500, message: perfilError.message })
  }

  return { ok: true }
})
