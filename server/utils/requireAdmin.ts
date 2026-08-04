import type { H3Event } from 'h3'
import { serverSupabaseServiceRole, serverSupabaseUser } from '#supabase/server'
import type { Database } from '~/types/database.types'

export interface UsuarioAutenticado {
  id: string
  email: string
  nivel: number
  status: string
}

/** Usuário da sessão atual. O id vem da claim `sub` do JWT. */
export async function requireUser(event: H3Event): Promise<UsuarioAutenticado> {
  const claims = await serverSupabaseUser(event)
  const id = typeof claims?.sub === 'string' ? claims.sub : null

  if (!id) {
    throw createError({ statusCode: 401, message: 'Não autenticado.' })
  }

  const service = serverSupabaseServiceRole<Database>(event)
  const { data, error } = await service
    .from('usuarios')
    .select('id, email, nivel, status')
    .eq('id', id)
    .maybeSingle()

  if (error) {
    throw createError({ statusCode: 500, message: error.message })
  }
  if (!data) {
    throw createError({ statusCode: 403, message: 'Perfil da aplicação não encontrado.' })
  }
  if (data.status !== 'ativo') {
    throw createError({ statusCode: 403, message: 'Usuário inativo ou bloqueado.' })
  }

  return data
}

/**
 * Exige nível de administrador. O nível é lido do banco com a chave de serviço,
 * nunca do payload da requisição.
 */
export async function requireAdmin(event: H3Event): Promise<UsuarioAutenticado> {
  const usuario = await requireUser(event)

  if (usuario.nivel < 3) {
    throw createError({ statusCode: 403, message: 'Acesso restrito a administradores.' })
  }

  return usuario
}
