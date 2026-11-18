import { createHash } from 'node:crypto'
import { serverSupabaseServiceRole } from '#supabase/server'
import { parseVeederInventory } from '../../../shared/veeder'
import type { Database } from '~/types/database.types'

export default defineEventHandler(async (event) => {
  setHeader(event, 'Cache-Control', 'no-store')
  const token = getHeader(event, 'authorization')?.match(/^Bearer (phc_[a-f0-9]{64})$/)?.[1]
  if (!token) throw createError({ statusCode: 401, message: 'Credencial do coletor inválida.' })
  const service = serverSupabaseServiceRole<Database>(event)
  const { data: collector, error: authError } = await service.from('telemetria_coletores')
    .select('id,terminal_id').eq('token_hash', createHash('sha256').update(token).digest('hex')).eq('ativo', true).maybeSingle()
  if (authError) throw createError({ statusCode: 503, message: 'Recepção indisponível.' })
  if (!collector) throw createError({ statusCode: 401, message: 'Coletor desativado ou credencial inválida.' })
  const chunks: Buffer[] = []
  let size = 0
  for await (const chunk of event.node.req) {
    const bytes = Buffer.from(chunk)
    size += bytes.length
    if (size > 100000) throw createError({ statusCode: 413, message: 'Leitura grande demais.' })
    chunks.push(bytes)
  }
  let body
  try {
    body = JSON.parse(Buffer.concat(chunks).toString('utf8'))
  } catch {
    throw createError({ statusCode: 400, message: 'JSON inválido.' })
  }
  if (!body || typeof body.id !== 'string' || !/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(body.id)
    || typeof body.coletado_em !== 'string' || !/^\d{4}-\d{2}-\d{2}T.*Z$/.test(body.coletado_em)
    || !Number.isFinite(Date.parse(body.coletado_em)) || Date.parse(body.coletado_em) > Date.now() + 120000
    || typeof body.relatorio !== 'string') {
    throw createError({ statusCode: 400, message: 'Leitura inválida ou relógio do PC adiantado.' })
  }
  let parsed
  try {
    parsed = parseVeederInventory(body.relatorio)
  } catch {
    throw createError({ statusCode: 400, message: 'Relatório I20100 incompleto ou inválido.' })
  }
  const { error } = await service.from('telemetria_leituras').upsert({
    id: body.id, coletor_id: collector.id, terminal_id: collector.terminal_id,
    coletado_em: body.coletado_em, relogio_equipamento: parsed.deviceClock,
    tanques: parsed.tanks, relatorio: body.relatorio
  }, { onConflict: 'coletor_id,id', ignoreDuplicates: true })
  if (error) throw createError({ statusCode: 503, message: 'Não foi possível armazenar a leitura.' })
  return { accepted: true, id: body.id }
})
