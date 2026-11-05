import { serverSupabaseClient, serverSupabaseServiceRole } from '#supabase/server'
import type { Database, Json } from '~/types/database.types'
import { API_ANP, cnpjValido, interpretarAnp } from '~/utils/anp'
import type { ResultadoAnp } from '~/utils/anp'

export default defineEventHandler(async (event) => {
  setResponseHeader(event, 'Cache-Control', 'no-store')
  const usuario = await requireUser(event)
  const body = await readBody<{ cliente?: unknown, movimentacaoId?: unknown }>(event)
  if (typeof body?.cliente !== 'string' || body.cliente.length > 500) {
    throw createError({ statusCode: 400, message: 'Selecione um cliente cadastrado.' })
  }
  const referencia = body.cliente.trim()
  const codigo = referencia.split(' - ')[0]!
  const client = await serverSupabaseClient<Database>(event)
  const { data: cliente, error } = await client.from('clientes').select('id,codigo,nome,documento').eq('codigo', codigo).eq('ativo', true).maybeSingle()
  if (error) throw createError({ statusCode: 503, message: 'Não foi possível conferir o cadastro do cliente.' })
  if (!cliente || `${cliente.codigo} - ${cliente.nome}` !== referencia) {
    return { estado: 'nao_aplicavel', mensagem: 'Selecione um cliente do cadastro com CNPJ para consultar a ANP.', cnpj: '', consultadoEm: new Date().toISOString() } satisfies ResultadoAnp
  }
  const cnpj = cliente.documento.replace(/\D/g, '')
  if (!cnpjValido(cnpj)) {
    return { estado: 'nao_aplicavel', mensagem: 'Consulta de postos disponível apenas para CNPJ válido. CPF ou cadastro sem CNPJ exige conferência adequada ao cliente.', cnpj: '', consultadoEm: new Date().toISOString() } satisfies ResultadoAnp
  }
  let movimentacaoId: string | null = null
  if (body.movimentacaoId !== undefined) {
    if (typeof body.movimentacaoId !== 'string' || !/^[0-9a-f-]{36}$/i.test(body.movimentacaoId)) throw createError({ statusCode: 400, message: 'Movimentação inválida.' })
    const { data: mov, error: movError } = await client.from('movimentacoes').select('id,cliente,tipo_op').eq('id', body.movimentacaoId).maybeSingle()
    if (movError || !mov || mov.tipo_op !== 'venda' || mov.cliente !== referencia) throw createError({ statusCode: 403, message: 'Movimentação não autorizada para este cliente.' })
    movimentacaoId = mov.id
  }
  const service = serverSupabaseServiceRole<Database>(event)
  const { count, error: limiteErro } = await service.from('anp_consultas').select('id', { count: 'exact', head: true }).eq('usuario_id', usuario.id).gte('consultado_em', new Date(Date.now() - 60_000).toISOString())
  if (limiteErro) throw createError({ statusCode: 503, message: 'Registro de consultas ANP indisponível.' })
  if ((count ?? 0) >= 30) throw createError({ statusCode: 429, message: 'Aguarde um minuto para consultar novamente.' })
  let resposta: unknown = null
  let resultado: ResultadoAnp
  const consultadoEm = new Date().toISOString()
  try {
    resposta = await $fetch<unknown>(API_ANP, { query: { cnpj }, timeout: 12_000, retry: 0, redirect: 'error' })
    resultado = interpretarAnp(resposta, cnpj, consultadoEm)
  } catch {
    resultado = { estado: 'indisponivel', mensagem: 'Não foi possível consultar a ANP. Confira no CDP; esta falha não libera nem bloqueia a venda automaticamente.', cnpj, consultadoEm }
  }
  const { data: registro, error: registroErro } = await service.from('anp_consultas').insert({
    usuario_id: usuario.id, cliente_id: cliente.id, cliente_referencia: referencia,
    cnpj, consultado_em: consultadoEm, movimentacao_id: movimentacaoId,
    resultado: resultado as unknown as Json, resposta: resposta as Json
  }).select('id').single()
  if (registroErro) throw createError({ statusCode: 503, message: 'A consulta não pôde ser registrada. Confira no CDP e tente novamente.' })
  return { ...resultado, consultaId: registro.id }
})
