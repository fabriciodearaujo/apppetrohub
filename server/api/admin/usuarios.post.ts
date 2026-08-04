import type { NovoUsuarioPayload } from '../../utils/criarUsuario'

export default defineEventHandler(async (event) => {
  await requireAdmin(event)

  const body = await readBody<Partial<NovoUsuarioPayload>>(event)
  const payload = validarNovoUsuario(body)

  return await criarUsuarioApp(event, payload)
})
