export default defineNuxtRouteMiddleware(() => {
  const auth = useAuthStore()

  if (!auth.isAdmin) {
    throw createError({
      statusCode: 403,
      statusMessage: 'Acesso restrito a administradores',
      fatal: true
    })
  }
})
