import { acessoNegadoNoPerfil } from '~/utils/perfilAcesso'

export default defineNuxtRouteMiddleware(async () => {
  let userId: string | null
  try {
    userId = await recuperarAuthUserId()
  } catch {
    throw createError({
      statusCode: 503,
      statusMessage: 'Não foi possível confirmar sua sessão. Atualize a página para tentar novamente.'
    })
  }
  if (!userId) return

  const auth = useAuthStore()

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(userId)
    } catch (error) {
      if (acessoNegadoNoPerfil(error)) {
        await auth.encerrarSessao()
        return
      }
      throw createError({
        statusCode: 503,
        statusMessage: 'Não foi possível carregar seu perfil. Atualize a página para tentar novamente.'
      })
    }
  }

  if (!auth.usuario) {
    if (!auth.carregando) {
      throw createError({
        statusCode: 503,
        statusMessage: 'Não foi possível carregar seu perfil. Atualize a página para tentar novamente.'
      })
    }
    return
  }

  if (auth.precisaTrocarSenha) {
    return navigateTo('/escolher-senha')
  }

  return navigateTo('/')
})
