<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({
  middleware: ['auth', 'admin']
})

const client = useSupabaseClient<Database>()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type UsuarioLista = Database['public']['Tables']['usuarios']['Row']
type CadastroPendente = Database['public']['Tables']['cadastros_pendentes']['Row']

const aba = ref<'usuarios' | 'pendentes'>('usuarios')

const { data, pending, refresh } = await useAsyncData('config-usuarios', async () => {
  const { data, error } = await client
    .from('usuarios')
    .select('*')
    .order('nome', { ascending: true })
  if (error) throw error
  return data as UsuarioLista[]
})

const { data: pendentes, pending: loadingPendentes, refresh: refreshPendentes }
  = await useAsyncData('config-cadastros-pendentes', async () => {
    const { data, error } = await client
      .from('cadastros_pendentes')
      .select('*')
      .eq('status', 'pendente')
      .order('created_at', { ascending: true })
    if (error) throw error
    return data as CadastroPendente[]
  })

const { data: empresas } = await useAsyncData('config-empresas', async () => {
  const { data, error } = await client
    .from('empresas')
    .select('id, nome, nome_dois, ativo')
    .order('nome')
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('config-terminais', async () => {
  const { data, error } = await client
    .from('terminais')
    .select('id, nome, ativo')
    .order('nome')
  if (error) throw error
  return data
})

const { data: vinculosBases, refresh: refreshVinculosBases } = await useAsyncData('config-usuario-terminais', async () => {
  const { data, error } = await client.from('usuario_terminais').select('usuario_id, terminal_id')
  if (error) throw error
  return data
})

const { data: filiais } = await useAsyncData('config-filiais', async () => {
  const { data, error } = await client
    .from('filiais')
    .select('id, nome, terminal_id, ativo')
    .order('nome')
  if (error) throw error
  return data
})

const editando = ref<UsuarioLista | null>(null)
const basesEditando = ref<string[]>([])
const salvando = ref(false)

const niveis = [
  { label: '1 — Operacional', value: 1 },
  { label: '2 — Gerência', value: 2 },
  { label: '3 — Admin', value: 3 }
]

const statusOpts = [
  { label: 'Ativo', value: 'ativo' },
  { label: 'Inativo', value: 'inativo' },
  { label: 'Bloqueado', value: 'bloqueado' }
]

const empresaItems = computed(() =>
  (empresas.value ?? []).filter(e => e.ativo).map(e => ({
    label: e.nome_dois || e.nome,
    value: e.id
  }))
)

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({
    label: t.nome,
    value: t.id
  }))
)

const filialItems = computed(() =>
  (filiais.value ?? []).filter(f => f.ativo).map(f => ({
    label: f.nome,
    value: f.id
  }))
)

function abrirEdicao(u: UsuarioLista) {
  editando.value = { ...u }
  basesEditando.value = [...new Set([
    ...(vinculosBases.value ?? []).filter(item => item.usuario_id === u.id).map(item => item.terminal_id),
    ...(u.terminal_id ? [u.terminal_id] : [])
  ])]
}

function alternarBase(lista: string[], id: string, marcada: boolean) {
  const proximas = marcada ? [...new Set([...lista, id])] : lista.filter(base => base !== id)
  return proximas
}

function alternarBaseEditando(id: string, marcada: boolean) {
  basesEditando.value = alternarBase(basesEditando.value, id, marcada)
  if (editando.value && (!editando.value.terminal_id || !basesEditando.value.includes(editando.value.terminal_id))) {
    editando.value.terminal_id = basesEditando.value[0] ?? null
  }
}

watch(() => editando.value?.terminal_id, (id) => {
  if (id && !basesEditando.value.includes(id)) basesEditando.value = [...basesEditando.value, id]
})

async function salvar() {
  if (!editando.value) return
  if (basesEditando.value.length && !editando.value.terminal_id) {
    toast.add({ title: 'Selecione uma base principal.', color: 'warning' })
    return
  }
  if (editando.value.terminal_id && !basesEditando.value.includes(editando.value.terminal_id)) {
    toast.add({ title: 'A base principal precisa estar entre as autorizadas.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client
      .from('usuarios')
      .update({
        nome: editando.value.nome,
        nome_apelido: editando.value.nome_apelido,
        celular: editando.value.celular,
        funcao: editando.value.funcao,
        nivel: editando.value.nivel,
        status: editando.value.status,
        senha_temporaria: editando.value.senha_temporaria,
        empresa_id: editando.value.empresa_id,
        filial_id: editando.value.filial_id
      })
      .eq('id', editando.value.id)

    if (error) throw error
    const { error: basesError } = await client.rpc('salvar_bases_usuario', {
      p_usuario_id: editando.value.id,
      p_terminal_ids: basesEditando.value,
      p_terminal_principal_id: editando.value.terminal_id
    })
    if (basesError) throw basesError
    toast.add({ title: 'Usuário atualizado', color: 'success' })
    editando.value = null
    await Promise.all([refresh(), refreshVinculosBases()])
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao salvar',
      color: 'error'
    })
  } finally {
    salvando.value = false
  }
}

/* ---------- Novo usuário ---------- */

const ALFABETO = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'

function gerarSenha(tamanho = 10) {
  const bytes = new Uint32Array(tamanho)
  crypto.getRandomValues(bytes)
  return [...bytes].map(n => ALFABETO[n % ALFABETO.length]).join('')
}

const criando = ref(false)
const criandoLoading = ref(false)
const mostrarSenha = ref(true)

const novo = reactive({
  nome: '',
  nome_apelido: '',
  email: '',
  celular: '',
  funcao: '',
  nivel: 1,
  empresa_id: undefined as string | undefined,
  terminal_id: undefined as string | undefined,
  terminal_ids: [] as string[],
  filial_id: undefined as string | undefined,
  senha: ''
})

watch(() => novo.terminal_id, (id) => {
  if (id && !novo.terminal_ids.includes(id)) novo.terminal_ids = [...novo.terminal_ids, id]
})

function alternarBaseNova(id: string, marcada: boolean) {
  novo.terminal_ids = alternarBase(novo.terminal_ids, id, marcada)
  if (!novo.terminal_id || !novo.terminal_ids.includes(novo.terminal_id)) {
    novo.terminal_id = novo.terminal_ids[0]
  }
}

function abrirCriacao(prefill?: Partial<typeof novo>) {
  Object.assign(novo, {
    nome: '',
    nome_apelido: '',
    email: '',
    celular: '',
    funcao: '',
    nivel: 1,
    empresa_id: undefined,
    terminal_id: undefined,
    terminal_ids: [],
    filial_id: undefined,
    senha: gerarSenha(),
    ...prefill
  })
  mostrarSenha.value = true
  criando.value = true
}

async function criarUsuario() {
  criandoLoading.value = true
  try {
    await $fetch('/api/admin/usuarios', {
      method: 'POST',
      body: {
        nome: novo.nome,
        nome_apelido: novo.nome_apelido,
        email: novo.email,
        celular: novo.celular,
        funcao: novo.funcao,
        nivel: novo.nivel,
        empresa_id: novo.empresa_id ?? null,
        terminal_id: novo.terminal_id ?? null,
        terminal_ids: novo.terminal_ids,
        filial_id: novo.filial_id ?? null,
        senha: novo.senha
      }
    })

    toast.add({
      title: 'Usuário criado',
      description: 'Informe a senha temporária ao usuário. Ele será obrigado a trocá-la no primeiro acesso.',
      color: 'success'
    })
    criando.value = false
    await Promise.all([refresh(), refreshPendentes()])
  } catch (e) {
    toast.add({
      title: mensagemDeErro(e, 'Erro ao criar usuário'),
      color: 'error'
    })
  } finally {
    criandoLoading.value = false
  }
}

/* ---------- Redefinir senha ---------- */

const redefinindo = ref<UsuarioLista | null>(null)
const redefinindoLoading = ref(false)
const senhaRedefinicao = ref('')

function abrirRedefinicao(u: UsuarioLista) {
  senhaRedefinicao.value = gerarSenha()
  redefinindo.value = u
}

async function redefinirSenha() {
  if (!redefinindo.value) return
  redefinindoLoading.value = true
  try {
    await $fetch(`/api/admin/usuarios/${redefinindo.value.id}/senha`, {
      method: 'POST',
      body: { senha: senhaRedefinicao.value }
    })
    toast.add({
      title: 'Senha redefinida',
      description: 'Informe a senha temporária ao usuário. Ele será obrigado a trocá-la no próximo acesso.',
      color: 'success'
    })
    redefinindo.value = null
    await refresh()
  } catch (e) {
    toast.add({
      title: mensagemDeErro(e, 'Erro ao redefinir senha'),
      color: 'error'
    })
  } finally {
    redefinindoLoading.value = false
  }
}

/* ---------- Cadastros pendentes ---------- */

const aprovando = ref<CadastroPendente | null>(null)
const aprovandoLoading = ref(false)
const senhaAprovacao = ref('')
const nivelAprovacao = ref(1)

function abrirAprovacao(c: CadastroPendente) {
  aprovando.value = c
  senhaAprovacao.value = gerarSenha()
  nivelAprovacao.value = 1
}

async function aprovar() {
  if (!aprovando.value) return
  aprovandoLoading.value = true
  try {
    await $fetch(`/api/admin/cadastros/${aprovando.value.id}/aprovar`, {
      method: 'POST',
      body: {
        nivel: nivelAprovacao.value,
        senha: senhaAprovacao.value
      }
    })
    toast.add({
      title: 'Cadastro aprovado',
      description: 'Informe a senha temporária ao usuário.',
      color: 'success'
    })
    aprovando.value = null
    await Promise.all([refresh(), refreshPendentes()])
  } catch (e) {
    toast.add({
      title: mensagemDeErro(e, 'Erro ao aprovar cadastro'),
      color: 'error'
    })
  } finally {
    aprovandoLoading.value = false
  }
}

async function rejeitar(c: CadastroPendente) {
  const ok = await confirmDialog({
    title: 'Rejeitar solicitação',
    description: `A solicitação de ${c.nome} (${c.email}) será marcada como rejeitada.`,
    confirmLabel: 'Rejeitar'
  })
  if (!ok) return

  try {
    await $fetch(`/api/admin/cadastros/${c.id}/rejeitar`, { method: 'POST' })
    toast.add({ title: 'Solicitação rejeitada', color: 'success' })
    await refreshPendentes()
  } catch (e) {
    toast.add({
      title: mensagemDeErro(e, 'Erro ao rejeitar solicitação'),
      color: 'error'
    })
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold">
          Usuários
        </h1>
        <p class="text-sm text-muted mt-1">
          Gestão de perfis da aplicação e aprovação de solicitações de acesso.
        </p>
      </div>
      <div class="flex items-center gap-2">
        <UButton
          icon="i-lucide-user-plus"
          @click="abrirCriacao()"
        >
          Novo usuário
        </UButton>
        <UButton
          to="/sessoes/configuracoes"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
      </div>
    </div>

    <div class="flex items-center gap-2">
      <UButton
        :variant="aba === 'usuarios' ? 'solid' : 'ghost'"
        :color="aba === 'usuarios' ? 'primary' : 'neutral'"
        size="sm"
        @click="aba = 'usuarios'"
      >
        Usuários
      </UButton>
      <UButton
        :variant="aba === 'pendentes' ? 'solid' : 'ghost'"
        :color="aba === 'pendentes' ? 'primary' : 'neutral'"
        size="sm"
        @click="aba = 'pendentes'"
      >
        Solicitações pendentes
        <UBadge
          v-if="(pendentes || []).length"
          color="warning"
          variant="subtle"
          size="sm"
        >
          {{ (pendentes || []).length }}
        </UBadge>
      </UButton>
    </div>

    <UCard v-if="aba === 'usuarios'">
      <div
        v-if="pending"
        class="text-muted text-sm"
      >
        Carregando…
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Nome
              </th>
              <th class="py-2 pr-3 font-medium">
                E-mail
              </th>
              <th class="py-2 pr-3 font-medium">
                Nível
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="u in data || []"
              :key="u.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3">
                {{ u.nome_apelido || u.nome }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ u.email }}
              </td>
              <td class="py-3 pr-3">
                {{ u.nivel }}
              </td>
              <td class="py-3 pr-3">
                <div class="flex items-center gap-2">
                  <UBadge
                    :color="u.status === 'ativo' ? 'success' : 'neutral'"
                    variant="subtle"
                  >
                    {{ u.status }}
                  </UBadge>
                  <UBadge
                    v-if="u.senha_temporaria"
                    color="warning"
                    variant="subtle"
                  >
                    senha temporária
                  </UBadge>
                </div>
              </td>
              <td class="py-3 text-right">
                <div class="flex justify-end gap-2">
                  <UButton
                    size="sm"
                    variant="soft"
                    color="neutral"
                    icon="i-lucide-key-round"
                    @click="abrirRedefinicao(u)"
                  >
                    Redefinir senha
                  </UButton>
                  <UButton
                    size="sm"
                    variant="soft"
                    icon="i-lucide-pencil"
                    @click="abrirEdicao(u)"
                  >
                    Editar
                  </UButton>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UCard v-else>
      <div
        v-if="loadingPendentes"
        class="text-muted text-sm"
      >
        Carregando…
      </div>
      <div
        v-else-if="!(pendentes || []).length"
        class="text-muted text-sm"
      >
        Nenhuma solicitação pendente.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Nome
              </th>
              <th class="py-2 pr-3 font-medium">
                E-mail
              </th>
              <th class="py-2 pr-3 font-medium">
                Função
              </th>
              <th class="py-2 pr-3 font-medium">
                Empresa / terminal
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="c in pendentes || []"
              :key="c.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3">
                {{ c.nome_apelido || c.nome }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ c.email }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ c.funcao || '—' }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ [c.empresa, c.terminal].filter(Boolean).join(' / ') || '—' }}
              </td>
              <td class="py-3 text-right">
                <div class="flex justify-end gap-2">
                  <UButton
                    size="sm"
                    variant="soft"
                    icon="i-lucide-check"
                    @click="abrirAprovacao(c)"
                  >
                    Aprovar
                  </UButton>
                  <UButton
                    size="sm"
                    variant="ghost"
                    color="error"
                    icon="i-lucide-x"
                    @click="rejeitar(c)"
                  >
                    Rejeitar
                  </UButton>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      :open="!!editando"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Editar usuário"
      @update:open="(v: boolean) => { if (!v) editando = null }"
    >
      <template #body>
        <div
          v-if="editando"
          class="grid grid-cols-1 sm:grid-cols-2 gap-4"
        >
          <UFormField
            label="Nome"
            class="sm:col-span-2"
          >
            <UInput
              v-model="editando.nome"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Apelido">
            <UInput
              :model-value="editando.nome_apelido ?? ''"
              class="w-full"
              @update:model-value="editando.nome_apelido = String($event || '') || null"
            />
          </UFormField>
          <UFormField label="Celular">
            <UInput
              :model-value="editando.celular ?? ''"
              placeholder="(99) 9 9999-9999"
              class="w-full"
              @update:model-value="editando.celular = String($event || '') || null"
            />
          </UFormField>
          <UFormField label="Função">
            <UInput
              :model-value="editando.funcao ?? ''"
              class="w-full"
              @update:model-value="editando.funcao = String($event || '') || null"
            />
          </UFormField>
          <UFormField label="Nível">
            <USelect
              v-model="editando.nivel"
              :items="niveis"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Status">
            <USelect
              v-model="editando.status"
              :items="statusOpts"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Empresa"
            help="Sem empresa o usuário não enxerga dados vinculados a empresa."
          >
            <USelect
              :model-value="editando.empresa_id ?? undefined"
              :items="empresaItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
              @update:model-value="editando.empresa_id = ($event as string) || null"
            />
          </UFormField>
          <UFormField
            label="Base principal"
            help="Será a base aberta automaticamente após o login."
          >
            <USelect
              :model-value="editando.terminal_id ?? undefined"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
              @update:model-value="editando.terminal_id = ($event as string) || null"
            />
          </UFormField>
          <UFormField
            label="Bases autorizadas"
            class="sm:col-span-2"
          >
            <div class="grid max-h-36 grid-cols-1 gap-2 overflow-y-auto rounded-lg border border-default p-3 sm:grid-cols-2">
              <UCheckbox
                v-for="base in terminalItems"
                :key="base.value"
                :model-value="basesEditando.includes(base.value)"
                :label="base.label"
                @update:model-value="alternarBaseEditando(base.value, Boolean($event))"
              />
            </div>
          </UFormField>
          <UFormField label="Filial">
            <USelect
              :model-value="editando.filial_id ?? undefined"
              :items="filialItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
              @update:model-value="editando.filial_id = ($event as string) || null"
            />
          </UFormField>
          <UCheckbox
            v-model="editando.senha_temporaria"
            label="Senha temporária (forçar troca no próximo login)"
            class="sm:col-span-2"
          />
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="editando = null"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvando"
            @click="salvar"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>

    <UModal
      v-model:open="criando"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Novo usuário"
      description="A conta é criada com senha temporária e a troca é exigida no primeiro acesso."
    >
      <template #body>
        <form
          class="grid grid-cols-1 sm:grid-cols-2 gap-4"
          @submit.prevent="criarUsuario"
        >
          <UFormField
            label="Nome completo"
            required
            class="sm:col-span-2"
          >
            <UInput
              v-model="novo.nome"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Apelido">
            <UInput
              v-model="novo.nome_apelido"
              class="w-full"
            />
          </UFormField>

          <UFormField
            label="E-mail"
            required
          >
            <UInput
              v-model="novo.email"
              type="email"
              autocomplete="off"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Celular">
            <UInput
              v-model="novo.celular"
              placeholder="(99) 9 9999-9999"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Função">
            <UInput
              v-model="novo.funcao"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Nível">
            <USelect
              v-model="novo.nivel"
              :items="niveis"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Empresa">
            <USelect
              v-model="novo.empresa_id"
              :items="empresaItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Base principal">
            <USelect
              v-model="novo.terminal_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
            />
          </UFormField>

          <UFormField
            label="Bases autorizadas"
            class="sm:col-span-2"
          >
            <div class="grid max-h-36 grid-cols-1 gap-2 overflow-y-auto rounded-lg border border-default p-3 sm:grid-cols-2">
              <UCheckbox
                v-for="base in terminalItems"
                :key="base.value"
                :model-value="novo.terminal_ids.includes(base.value)"
                :label="base.label"
                @update:model-value="alternarBaseNova(base.value, Boolean($event))"
              />
            </div>
          </UFormField>

          <UFormField
            label="Filial"
            class="sm:col-span-2"
          >
            <USelect
              v-model="novo.filial_id"
              :items="filialItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
            />
          </UFormField>

          <UFormField
            label="Senha temporária"
            required
            class="sm:col-span-2"
            help="Anote e informe ao usuário: ela não poderá ser consultada depois."
          >
            <div class="flex items-center gap-2">
              <UInput
                v-model="novo.senha"
                :type="mostrarSenha ? 'text' : 'password'"
                autocomplete="new-password"
                class="flex-1"
              />
              <UButton
                type="button"
                color="neutral"
                variant="soft"
                :icon="mostrarSenha ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                @click="mostrarSenha = !mostrarSenha"
              />
              <UButton
                type="button"
                color="neutral"
                variant="soft"
                icon="i-lucide-refresh-cw"
                @click="novo.senha = gerarSenha()"
              >
                Gerar
              </UButton>
            </div>
          </UFormField>
        </form>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="criando = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="criandoLoading"
            icon="i-lucide-user-plus"
            @click="criarUsuario"
          >
            Criar usuário
          </UButton>
        </div>
      </template>
    </UModal>

    <UModal
      :open="!!redefinindo"
      title="Redefinir senha"
      description="A nova senha é temporária: a troca será exigida no próximo acesso."
      @update:open="(v: boolean) => { if (!v) redefinindo = null }"
    >
      <template #body>
        <div
          v-if="redefinindo"
          class="flex flex-col gap-4"
        >
          <div class="text-sm">
            <p class="font-medium">
              {{ redefinindo.nome_apelido || redefinindo.nome }}
            </p>
            <p class="text-muted">
              {{ redefinindo.email }}
            </p>
          </div>

          <UFormField
            label="Nova senha temporária"
            help="Anote e informe ao usuário: ela não poderá ser consultada depois."
          >
            <div class="flex items-center gap-2">
              <UInput
                v-model="senhaRedefinicao"
                class="flex-1"
              />
              <UButton
                type="button"
                color="neutral"
                variant="soft"
                icon="i-lucide-refresh-cw"
                @click="senhaRedefinicao = gerarSenha()"
              >
                Gerar
              </UButton>
            </div>
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="redefinindo = null"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="redefinindoLoading"
            icon="i-lucide-key-round"
            @click="redefinirSenha"
          >
            Redefinir senha
          </UButton>
        </div>
      </template>
    </UModal>

    <UModal
      :open="!!aprovando"
      title="Aprovar solicitação"
      @update:open="(v: boolean) => { if (!v) aprovando = null }"
    >
      <template #body>
        <div
          v-if="aprovando"
          class="flex flex-col gap-4"
        >
          <div class="text-sm">
            <p class="font-medium">
              {{ aprovando.nome }}
            </p>
            <p class="text-muted">
              {{ aprovando.email }}
            </p>
            <p
              v-if="aprovando.empresa || aprovando.terminal"
              class="text-muted"
            >
              {{ [aprovando.empresa, aprovando.terminal].filter(Boolean).join(' / ') }}
            </p>
          </div>

          <UFormField label="Nível">
            <USelect
              v-model="nivelAprovacao"
              :items="niveis"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>

          <UFormField
            label="Senha temporária"
            help="Anote e informe ao usuário."
          >
            <div class="flex items-center gap-2">
              <UInput
                v-model="senhaAprovacao"
                class="flex-1"
              />
              <UButton
                type="button"
                color="neutral"
                variant="soft"
                icon="i-lucide-refresh-cw"
                @click="senhaAprovacao = gerarSenha()"
              >
                Gerar
              </UButton>
            </div>
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="aprovando = null"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="aprovandoLoading"
            icon="i-lucide-check"
            @click="aprovar"
          >
            Aprovar e criar acesso
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
