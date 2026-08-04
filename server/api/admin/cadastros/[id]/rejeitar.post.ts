import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

export default defineEventHandler(async (event) => {
  await requireAdmin(event)

  const id = getRouterParam(event, 'id')
  if (!id) {
    throw createError({ statusCode: 400, message: 'Solicitação não informada.' })
  }

  const service = serverSupabaseServiceRole<Database>(event)

  const { data, error } = await service
    .from('cadastros_pendentes')
    .update({ status: 'rejeitado' })
    .eq('id', id)
    .eq('status', 'pendente')
    .select('id')
    .maybeSingle()

  if (error) {
    throw createError({ statusCode: 500, message: error.message })
  }
  if (!data) {
    throw createError({ statusCode: 409, message: 'Solicitação não encontrada ou já tratada.' })
  }

  return { ok: true }
})
