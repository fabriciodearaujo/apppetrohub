import type { Database } from '~/types/database.types'

export type UsuarioRow = Database['public']['Tables']['usuarios']['Row']

export interface UsuarioSessao {
  id: string
  nome: string
  email: string
  nivel: number
  empresaId: string | null
  empresaNome: string | null
  terminalId: string | null
  terminalNome: string | null
  filialId: string | null
  cardsPermitidosIds: string[]
  senhaTemporaria: boolean
  layout: number
  status: string
}

export const useAuthStore = defineStore('auth', () => {
  const usuario = ref<UsuarioSessao | null>(null)
  const carregando = ref(false)
  const erro = ref<string | null>(null)

  const isAuthenticated = computed(() => !!usuario.value)
  const precisaTrocarSenha = computed(() => !!usuario.value?.senhaTemporaria)
  const isAdmin = computed(() => (usuario.value?.nivel ?? 0) >= 3)

  function podeAcessarCard(cardId: string) {
    if (!usuario.value) return false
    if (usuario.value.nivel >= 3) return true
    return usuario.value.cardsPermitidosIds.includes(cardId)
  }

  function clear() {
    usuario.value = null
    erro.value = null
  }

  async function carregarPerfil(userId?: string) {
    const client = useSupabaseClient<Database>()
    const authUser = useSupabaseUser()
    const id = userId || authUser.value?.id

    if (!id) {
      clear()
      return null
    }

    carregando.value = true
    erro.value = null

    try {
      const { data: raw, error: perfilError } = await client
        .from('usuarios')
        .select(`
          id,
          nome,
          nome_apelido,
          email,
          nivel,
          empresa_id,
          terminal_id,
          filial_id,
          senha_temporaria,
          layout,
          status,
          empresas ( nome_dois ),
          terminais ( nome )
        `)
        .eq('id', id)
        .maybeSingle()

      if (perfilError) throw perfilError
      if (!raw) throw new Error('Usuário não encontrado no perfil da aplicação.')

      const { data: permissoes, error: permError } = await client
        .from('permissoes')
        .select('id_sessao')
        .eq('id_usuario', id)
        .eq('permitido', true)

      if (permError) throw permError

      const cardsPermitidosIds = (permissoes ?? [])
        .map(p => p.id_sessao)
        .filter(Boolean)

      if (raw.nivel < 3 && cardsPermitidosIds.length === 0) {
        await client.auth.signOut()
        clear()
        throw new Error('Você não tem permissão para acessar nenhuma funcionalidade.')
      }

      const row = raw as typeof raw & {
        empresas: { nome_dois: string | null } | null
        terminais: { nome: string | null } | null
      }

      usuario.value = {
        id: row.id,
        nome: row.nome_apelido || row.nome,
        email: row.email,
        nivel: row.nivel,
        empresaId: row.empresa_id,
        empresaNome: row.empresas?.nome_dois ?? null,
        terminalId: row.terminal_id,
        terminalNome: row.terminais?.nome ?? null,
        filialId: row.filial_id,
        cardsPermitidosIds,
        senhaTemporaria: row.senha_temporaria,
        layout: row.layout,
        status: row.status
      }

      return usuario.value
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Erro ao carregar perfil.'
      erro.value = message
      clear()
      throw e
    } finally {
      carregando.value = false
    }
  }

  async function login(email: string, password: string) {
    const client = useSupabaseClient<Database>()
    carregando.value = true
    erro.value = null

    try {
      const { data, error: authError } = await client.auth.signInWithPassword({
        email: email.trim(),
        password
      })

      if (authError) {
        const msg = authError.message.toLowerCase()
        if (msg.includes('invalid')) {
          throw new Error('E-mail ou senha incorretos.')
        }
        if (msg.includes('email not confirmed')) {
          throw new Error('E-mail não confirmado.')
        }
        throw new Error(authError.message || 'Erro ao fazer login.')
      }

      if (!data.user) throw new Error('Falha na autenticação.')

      return await carregarPerfil(data.user.id)
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Erro ao fazer login.'
      erro.value = message
      throw e
    } finally {
      carregando.value = false
    }
  }

  async function logout() {
    const client = useSupabaseClient<Database>()
    await client.auth.signOut()
    clear()
    await navigateTo('/login')
  }

  async function definirSenhaDefinitiva(novaSenha: string) {
    const client = useSupabaseClient<Database>()
    const authUser = useSupabaseUser()

    if (!authUser.value?.id) {
      throw new Error('Usuário não autenticado.')
    }

    const { error: updateAuthError } = await client.auth.updateUser({
      password: novaSenha
    })
    if (updateAuthError) throw updateAuthError

    const { error: updatePerfilError } = await client
      .from('usuarios')
      .update({ senha_temporaria: false })
      .eq('id', authUser.value.id)

    if (updatePerfilError) throw updatePerfilError

    if (usuario.value) {
      usuario.value = {
        ...usuario.value,
        senhaTemporaria: false
      }
    }
  }

  async function redefinirSenha(novaSenha: string) {
    const client = useSupabaseClient<Database>()
    const { error } = await client.auth.updateUser({ password: novaSenha })
    if (error) throw error
  }

  async function alterarSenha(senhaAtual: string, novaSenha: string) {
    const client = useSupabaseClient<Database>()
    const authUser = useSupabaseUser()
    const email = authUser.value?.email

    if (!email) {
      throw new Error('Usuário não autenticado.')
    }

    const { error: verifyError } = await client.auth.signInWithPassword({
      email,
      password: senhaAtual
    })

    if (verifyError) {
      throw new Error('Senha atual incorreta.')
    }

    const { error: updateError } = await client.auth.updateUser({
      password: novaSenha
    })

    if (updateError) throw updateError
  }

  async function solicitarResetSenha(email: string) {
    const client = useSupabaseClient<Database>()
    const config = useRuntimeConfig()
    const redirectTo = `${config.public.appUrl}/redefinir-senha`

    const { error } = await client.auth.resetPasswordForEmail(email.trim(), {
      redirectTo
    })
    if (error) throw error
  }

  async function solicitarCadastro(payload: {
    nome: string
    nome_apelido?: string
    email: string
    celular?: string
    funcao?: string
    empresa?: string
    terminal?: string
  }) {
    const client = useSupabaseClient<Database>()

    const timeBucket = Math.floor(Date.now() / (1000 * 600))
    let clientId = 'web'
    if (import.meta.client) {
      clientId = localStorage.getItem('petrohub_client_id') || crypto.randomUUID()
      localStorage.setItem('petrohub_client_id', clientId)
    }

    const { error } = await client.from('cadastros_pendentes').insert({
      nome: payload.nome.trim(),
      nome_apelido: payload.nome_apelido?.trim() || null,
      email: payload.email.trim(),
      celular: payload.celular?.trim() || null,
      funcao: payload.funcao?.trim() || null,
      empresa: payload.empresa?.trim() || null,
      terminal: payload.terminal?.trim() || null,
      status: 'pendente',
      time_bucket: timeBucket,
      client_id: clientId
    })

    if (error) {
      if (error.code === '23505') {
        throw new Error('Já existe uma solicitação de cadastro pendente para este e-mail.')
      }
      throw error
    }
  }

  return {
    usuario,
    carregando,
    erro,
    isAuthenticated,
    precisaTrocarSenha,
    isAdmin,
    podeAcessarCard,
    clear,
    carregarPerfil,
    login,
    logout,
    definirSenhaDefinitiva,
    redefinirSenha,
    alterarSenha,
    solicitarResetSenha,
    solicitarCadastro
  }
})
