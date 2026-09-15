<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['colaboradores']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const statusFiltro = ref<string | undefined>()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const form = reactive({
  nome: '',
  cpf: '',
  cargo: '',
  terminal_id: undefined as string | undefined,
  status: 'ativo',
  admissao: '',
  email: '',
  telefone: ''
})

const { data: terminais } = await useAsyncData('rh-colab-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'rh-colaboradores',
  async () => {
    let q = client.from('colaboradores').select('*').order('nome')
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [statusFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const statusItems = [
  { label: 'Ativo', value: 'ativo' },
  { label: 'Inativo', value: 'inativo' },
  { label: 'Afastado', value: 'afastado' }
]

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function colorStatus(s: string) {
  if (s === 'ativo') return 'success' as const
  if (s === 'afastado') return 'warning' as const
  return 'neutral' as const
}

function novo() {
  editId.value = null
  Object.assign(form, {
    nome: '',
    cpf: '',
    cargo: '',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    status: 'ativo',
    admissao: '',
    email: '',
    telefone: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    nome: r.nome || '',
    cpf: r.cpf || '',
    cargo: r.cargo || '',
    terminal_id: r.terminal_id || undefined,
    status: r.status,
    admissao: r.admissao || '',
    email: r.email || '',
    telefone: r.telefone || ''
  })
  open.value = true
}

async function salvar() {
  if (!form.nome.trim()) {
    toast.add({ title: 'Informe o nome.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      nome: form.nome.trim(),
      cpf: form.cpf.trim() || null,
      cargo: form.cargo.trim() || null,
      terminal_id: form.terminal_id || null,
      status: form.status,
      admissao: form.admissao || null,
      email: form.email.trim() || null,
      telefone: form.telefone.trim() || null
    }
    if (editId.value) {
      const { error } = await client.from('colaboradores').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('colaboradores').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Colaborador salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(r: Row) {
  const ok = await confirmDialog({
    title: "Excluir",
    description: "Excluir colaborador?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  await client.from('colaboradores').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Colaboradores
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro de pessoas e status.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/rh"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="novo"
        >
          Novo
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
        <UFormField label="Status">
          <USelect
            v-model="statusFiltro"
            :items="statusItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum colaborador cadastrado.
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
                CPF
              </th>
              <th class="py-2 pr-3 font-medium">
                Cargo
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 pr-3 font-medium">
                Admissão
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in data"
              :key="r.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ r.nome }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.cpf || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.cargo || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTerminal(r.terminal_id) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="colorStatus(r.status)"
                >
                  {{ r.status }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ r.admissao?.split('-').reverse().join('/') || '—' }}
              </td>
              <td class="py-2.5 text-right whitespace-nowrap">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="editar(r)"
                >
                  Editar
                </UButton>
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(r)"
                >
                  Excluir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="editId ? 'Editar colaborador' : 'Novo colaborador'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField
            label="Nome"
            required
          >
            <UInput
              v-model="form.nome"
              class="w-full"
            />
          </UFormField>
          <UFormField label="CPF">
            <UInput
              v-model="form.cpf"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Cargo">
            <UInput
              v-model="form.cargo"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Status">
            <USelect
              v-model="form.status"
              :items="statusItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Admissão">
            <UInput
              v-model="form.admissao"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="E-mail">
            <UInput
              v-model="form.email"
              type="email"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Telefone">
            <UInput
              v-model="form.telefone"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            variant="ghost"
            color="neutral"
            @click="open = false"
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
  </div>
</template>
