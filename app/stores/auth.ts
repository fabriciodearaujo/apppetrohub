import type { Database } from '~/types/database.types'
import { escolherBaseAtiva } from '~/utils/basesAutorizadas'
import { acessoNegadoNoPerfil, PerfilAcessoNegado } from '~/utils/perfilAcesso'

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
  basesAutorizadas: { id: string, nome: string }[]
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

  function selecionarBase(terminalId: string) {
    const base = usuario.value?.basesAutorizadas.find(item => item.id === terminalId)
    if (!usuario.value || !base) {
      throw new Error('Você não tem acesso a essa base.')
    }
    const baseSalva = useCookie<string | null>('petrohub_base_ativa', { sameSite: 'lax' })
    baseSalva.value = base.id
    usuario.value = { ...usuario.value, terminalId: base.id, terminalNome: base.nome }
  }

  async function carregarPerfil(userId?: string) {
    const client = useSupabaseClient<Database>()
    const authUserId = useAuthUserId()
    const id = userId || authUserId.value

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
          empresas ( nome_dois )
        `)
        .eq('id', id)
        .maybeSingle()

      if (perfilError) throw perfilError
      if (!raw) throw new PerfilAcessoNegado('Usuário não encontrado no perfil da aplicação.')

      if (raw.status !== 'ativo') {
        throw new PerfilAcessoNegado(
          raw.status === 'bloqueado'
            ? 'Seu acesso está bloqueado. Procure o administrador.'
            : 'Seu usuário está inativo. Procure o administrador.'
        )
      }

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
        throw new PerfilAcessoNegado('Você não tem permissão para acessar nenhuma funcionalidade.')
      }

      const row = raw as typeof raw & {
        empresas: { nome_dois: string | null } | null
      }

      const basesPermitidas: string[] = []
      if (row.nivel < 3) {
        const { data: vinculos, error: vinculosError } = await client
          .from('usuario_terminais')
          .select('terminal_id')
          .eq('usuario_id', id)
        if (vinculosError) throw vinculosError
        basesPermitidas.push(...(vinculos ?? []).map(item => item.terminal_id))
      }

      let basesAutorizadas: { id: string, nome: string }[] = []
      if (row.nivel >= 3 || basesPermitidas.length > 0) {
        let consulta = client.from('terminais').select('id, nome').eq('ativo', true).order('nome')
        if (row.nivel < 3) consulta = consulta.in('id', basesPermitidas)
        const { data: bases, error: basesError } = await consulta
        if (basesError) throw basesError
        basesAutorizadas = bases ?? []
      }

      const baseSalva = useCookie<string | null>('petrohub_base_ativa', { sameSite: 'lax' })
      const baseAtiva = escolherBaseAtiva(basesAutorizadas, baseSalva.value, row.terminal_id)
      baseSalva.value = baseAtiva?.id ?? null

      usuario.value = {
        id: row.id,
        nome: row.nome_apelido || row.nome,
        email: row.email,
        nivel: row.nivel,
        empresaId: row.empresa_id,
        empresaNome: row.empresas?.nome_dois ?? null,
        terminalId: baseAtiva?.id ?? null,
        terminalNome: baseAtiva?.nome ?? null,
        basesAutorizadas,
        filialId: row.filial_id,
        cardsPermitidosIds,
        senhaTemporaria: row.senha_temporaria,
        layout: row.layout,
        status: row.status
      }

      return usuario.value
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Erro ao carregar perfil.'
      usuario.value = null
      erro.value = message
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

      try {
        return await carregarPerfil(data.user.id)
      } catch (e) {
        // Só uma recusa comprovada revoga a sessão. Falha de rede ou consulta
        // não deve apagar o login válido durante a restauração do perfil.
        if (acessoNegadoNoPerfil(e)) {
          await client.auth.signOut()
          clear()
        }
        throw e
      }
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Erro ao fazer login.'
      erro.value = message
      throw e
    } finally {
      carregando.value = false
    }
  }

  /** Derruba a sessão sem navegar (o middleware cuida do redirecionamento). */
  async function encerrarSessao() {
    const client = useSupabaseClient<Database>()
    await client.auth.signOut()
    clear()
  }

  async function logout() {
    await encerrarSessao()
    await navigateTo('/login')
  }

  async function definirSenhaDefinitiva(novaSenha: string) {
    try {
      await $fetch('/api/conta/definir-senha', {
        method: 'POST',
        body: { novaSenha }
      })
    } catch (e) {
      throw new Error(mensagemDeErro(e, 'Erro ao definir senha.'), { cause: e })
    }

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
    try {
      await $fetch('/api/conta/alterar-senha', {
        method: 'POST',
        body: { senhaAtual, novaSenha }
      })
    } catch (e) {
      throw new Error(mensagemDeErro(e, 'Erro ao alterar senha.'), { cause: e })
    }

    if (usuario.value?.senhaTemporaria) {
      usuario.value = {
        ...usuario.value,
        senhaTemporaria: false
      }
    }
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
      // time_bucket é recalculado pelo trigger de rate limit (migration 017).
      client_id: clientId
    })

    if (error) {
      if (error.code === '23505') {
        throw new Error('Já existe uma solicitação de cadastro pendente para este e-mail.')
      }
      if (error.code === '54000') {
        throw new Error('Muitas solicitações de cadastro. Tente novamente em alguns minutos.')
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
    selecionarBase,
    clear,
    carregarPerfil,
    login,
    logout,
    encerrarSessao,
    definirSenhaDefinitiva,
    redefinirSenha,
    alterarSenha,
    solicitarResetSenha,
    solicitarCadastro
  }
})
