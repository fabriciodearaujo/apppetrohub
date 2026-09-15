<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['ativos']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const statusFiltro = ref<string | undefined>()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const form = reactive({
  tag: '',
  tipo: 'bomba',
  descricao: '',
  terminal_id: undefined as string | undefined,
  status: 'operacional'
})

const { data: terminais } = await useAsyncData('man-ativos-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'manutencao-ativos',
  async () => {
    let q = client.from('ativos').select('*').order('tag')
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [statusFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const tipoItems = [
  { label: 'Bomba', value: 'bomba' },
  { label: 'Tanque', value: 'tanque' },
  { label: 'Preset', value: 'preset' },
  { label: 'Medidor', value: 'medidor' },
  { label: 'Válvula', value: 'valvula' },
  { label: 'Outro', value: 'outro' }
]
const statusItems = [
  { label: 'Operacional', value: 'operacional' },
  { label: 'Manutenção', value: 'manutencao' },
  { label: 'Inativo', value: 'inativo' }
]

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function labelTipo(t: string) {
  return tipoItems.find(i => i.value === t)?.label || t
}

function colorStatus(s: string) {
  if (s === 'operacional') return 'success' as const
  if (s === 'manutencao') return 'warning' as const
  return 'neutral' as const
}

function novo() {
  editId.value = null
  Object.assign(form, {
    tag: '',
    tipo: 'bomba',
    descricao: '',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    status: 'operacional'
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    tag: r.tag || '',
    tipo: r.tipo,
    descricao: r.descricao || '',
    terminal_id: r.terminal_id || undefined,
    status: r.status
  })
  open.value = true
}

async function salvar() {
  if (!form.tag.trim()) {
    toast.add({ title: 'Informe a tag.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      tag: form.tag.trim(),
      tipo: form.tipo,
      descricao: form.descricao.trim() || null,
      terminal_id: form.terminal_id || null,
      status: form.status
    }
    if (editId.value) {
      const { error } = await client.from('ativos').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('ativos').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Ativo salvo', color: 'success' })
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
    description: "Excluir ativo?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  await client.from('ativos').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Ativos
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro de equipamentos e status operacional.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/manutencao"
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
        Nenhum ativo cadastrado.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Tag
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Descrição
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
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
                {{ r.tag }}
              </td>
              <td class="py-2.5 pr-3">
                {{ labelTipo(r.tipo) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.descricao || '—' }}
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
      :title="editId ? 'Editar ativo' : 'Novo ativo'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField
            label="Tag"
            required
          >
            <UInput
              v-model="form.tag"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Tipo">
            <USelect
              v-model="form.tipo"
              :items="tipoItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Descrição">
            <UInput
              v-model="form.descricao"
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
