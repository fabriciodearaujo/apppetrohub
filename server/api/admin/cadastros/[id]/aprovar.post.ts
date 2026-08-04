import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

interface Body {
  nivel?: number
  senha?: string
}

export default defineEventHandler(async (event) => {
  await requireAdmin(event)

  const id = getRouterParam(event, 'id')
  if (!id) {
    throw createError({ statusCode: 400, message: 'Solicitação não informada.' })
  }

  const body = await readBody<Body>(event) || {}
  const service = serverSupabaseServiceRole<Database>(event)

  const { data: solicitacao, error: buscaError } = await service
    .from('cadastros_pendentes')
    .select('*')
    .eq('id', id)
    .maybeSingle()

  if (buscaError) {
    throw createError({ statusCode: 500, message: buscaError.message })
  }
  if (!solicitacao) {
    throw createError({ statusCode: 404, message: 'Solicitação não encontrada.' })
  }
  if (solicitacao.status !== 'pendente') {
    throw createError({ statusCode: 409, message: 'Esta solicitação já foi tratada.' })
  }

  const payload = validarNovoUsuario({
    nome: solicitacao.nome,
    nome_apelido: solicitacao.nome_apelido,
    email: solicitacao.email,
    celular: solicitacao.celular,
    funcao: solicitacao.funcao,
    nivel: body.nivel ?? 1,
    senha: body.senha
  })

  const criado = await criarUsuarioApp(event, payload)

  const { error: statusError } = await service
    .from('cadastros_pendentes')
    .update({ status: 'aprovado' })
    .eq('id', id)

  if (statusError) {
    throw createError({ statusCode: 500, message: statusError.message })
  }

  return criado
})
