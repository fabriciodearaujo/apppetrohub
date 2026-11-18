import { randomBytes, createHash } from 'node:crypto'
import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

export default defineEventHandler(async (event) => {
  const user = await requireAdmin(event)
  setHeader(event, 'Cache-Control', 'no-store')
  const body = await readBody(event)
  const service = serverSupabaseServiceRole<Database>(event)
  if (body?.action === 'revoke' && typeof body.id === 'string') {
    const { error } = await service.from('telemetria_coletores').update({ ativo: false }).eq('id', body.id)
    if (error) throw createError({ statusCode: 500, message: 'Falha ao revogar coletor.' })
    return { token: null }
  }
  if (typeof body?.terminal_id !== 'string' || typeof body?.nome !== 'string' || !body.nome.trim() || body.nome.length > 100) {
    throw createError({ statusCode: 400, message: 'Informe terminal e nome do coletor.' })
  }
  const { data: terminal, error: terminalError } = await service.from('terminais').select('id').eq('id', body.terminal_id).eq('ativo', true).maybeSingle()
  if (terminalError || !terminal) throw createError({ statusCode: 400, message: 'Terminal inválido.' })
  const token = `phc_${randomBytes(32).toString('hex')}`
  const { error } = await service.from('telemetria_coletores').insert({
    terminal_id: terminal.id, nome: body.nome.trim(), criado_por: user.id,
    token_hash: createHash('sha256').update(token).digest('hex')
  })
  if (error) throw createError({ statusCode: 500, message: 'Não foi possível cadastrar o coletor.' })
  return { token }
})
