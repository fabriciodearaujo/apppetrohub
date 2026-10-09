import { acessoNegadoNoPerfil } from '~/utils/perfilAcesso'

export default defineNuxtRouteMiddleware(async (to) => {
  const auth = useAuthStore()
  let userId: string | null

  try {
    userId = await recuperarAuthUserId()
  } catch {
    throw createError({
      statusCode: 503,
      statusMessage: 'Não foi possível confirmar sua sessão. Atualize a página para tentar novamente.'
    })
  }

  if (!userId) {
    return navigateTo('/login')
  }

  if (!auth.usuario && !auth.carregando) {
    try {
      await auth.carregarPerfil(userId)
    } catch (error) {
      if (acessoNegadoNoPerfil(error)) {
        await auth.encerrarSessao()
        return navigateTo('/login')
      }
      throw createError({
        statusCode: 503,
        statusMessage: 'Não foi possível carregar seu perfil. Atualize a página para tentar novamente.'
      })
    }
  }

  // Uma consulta ainda em andamento não comprova que a sessão seja inválida.
  if (!auth.usuario && !auth.carregando) {
    throw createError({
      statusCode: 503,
      statusMessage: 'Não foi possível carregar seu perfil. Atualize a página para tentar novamente.'
    })
  }

  if (auth.precisaTrocarSenha && to.path !== '/escolher-senha') {
    return navigateTo('/escolher-senha')
  }

  if (!auth.precisaTrocarSenha && to.path === '/escolher-senha') {
    return navigateTo('/')
  }
})
