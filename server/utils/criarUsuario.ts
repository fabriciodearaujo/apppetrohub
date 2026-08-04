import type { H3Event } from 'h3'
import { serverSupabaseServiceRole } from '#supabase/server'
import type { Database } from '~/types/database.types'

export interface NovoUsuarioPayload {
  nome: string
  nome_apelido?: string | null
  email: string
  celular?: string | null
  funcao?: string | null
  nivel: number
  empresa_id?: string | null
  terminal_id?: string | null
  filial_id?: string | null
  senha: string
}

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

export function validarNovoUsuario(input: Partial<NovoUsuarioPayload> | undefined): NovoUsuarioPayload {
  const nome = input?.nome?.trim()
  const email = input?.email?.trim().toLowerCase()
  const senha = input?.senha
  const nivel = Number(input?.nivel ?? 1)

  if (!nome) {
    throw createError({ statusCode: 400, message: 'Informe o nome do usuário.' })
  }
  if (!email || !EMAIL_RE.test(email)) {
    throw createError({ statusCode: 400, message: 'Informe um e-mail válido.' })
  }
  if (!senha || senha.length < 6) {
    throw createError({ statusCode: 400, message: 'A senha temporária deve ter pelo menos 6 caracteres.' })
  }
  if (![1, 2, 3].includes(nivel)) {
    throw createError({ statusCode: 400, message: 'Nível inválido.' })
  }

  const texto = (valor: string | null | undefined) => valor?.trim() || null

  return {
    nome,
    nome_apelido: texto(input?.nome_apelido),
    email,
    celular: texto(input?.celular),
    funcao: texto(input?.funcao),
    nivel,
    empresa_id: input?.empresa_id || null,
    terminal_id: input?.terminal_id || null,
    filial_id: input?.filial_id || null,
    senha
  }
}

/**
 * Cria a conta em auth.users e o perfil em public.usuarios.
 * A conta é removida se o perfil não puder ser gravado, para não deixar
 * usuários de autenticação sem perfil na aplicação.
 */
export async function criarUsuarioApp(event: H3Event, payload: NovoUsuarioPayload) {
  const service = serverSupabaseServiceRole<Database>(event)

  const { data: existente } = await service
    .from('usuarios')
    .select('id')
    .eq('email', payload.email)
    .maybeSingle()

  if (existente) {
    throw createError({ statusCode: 409, message: 'Já existe um usuário com este e-mail.' })
  }

  const { data: criado, error: authError } = await service.auth.admin.createUser({
    email: payload.email,
    password: payload.senha,
    email_confirm: true
  })

  if (authError || !criado.user) {
    const msg = authError?.message || 'Erro ao criar a conta de autenticação.'
    const conflito = msg.toLowerCase().includes('already')
    throw createError({
      statusCode: conflito ? 409 : 400,
      message: conflito ? 'Já existe uma conta de autenticação com este e-mail.' : msg
    })
  }

  const { error: perfilError } = await service.from('usuarios').insert({
    id: criado.user.id,
    nome: payload.nome,
    nome_apelido: payload.nome_apelido,
    email: payload.email,
    celular: payload.celular,
    funcao: payload.funcao,
    nivel: payload.nivel,
    empresa_id: payload.empresa_id,
    terminal_id: payload.terminal_id,
    filial_id: payload.filial_id,
    senha_temporaria: true,
    status: 'ativo'
  })

  if (perfilError) {
    await service.auth.admin.deleteUser(criado.user.id)
    throw createError({ statusCode: 500, message: perfilError.message })
  }

  return { id: criado.user.id, email: payload.email }
}
