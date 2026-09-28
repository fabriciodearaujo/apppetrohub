<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['nao_conformidades']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const statusFiltro = ref<string | undefined>()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const form = reactive({
  origem: '',
  titulo: '',
  severidade: 'media',
  status: 'aberta',
  prazo: '',
  acao_corretiva: '',
  terminal_id: undefined as string | undefined
})

const { data: terminais } = await useAsyncData('comp-nc-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'compliance-nao-conformidades',
  async () => {
    let q = client.from('nao_conformidades').select('*').order('prazo', { ascending: true, nullsFirst: false })
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [statusFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const severidadeItems = [
  { label: 'Baixa', value: 'baixa' },
  { label: 'Média', value: 'media' },
  { label: 'Alta', value: 'alta' },
  { label: 'Crítica', value: 'critica' }
]
const statusItems = [
  { label: 'Aberta', value: 'aberta' },
  { label: 'Em tratamento', value: 'em_tratamento' },
  { label: 'Encerrada', value: 'encerrada' }
]

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function colorSeveridade(s: string) {
  if (s === 'critica') return 'error' as const
  if (s === 'alta') return 'warning' as const
  if (s === 'media') return 'info' as const
  return 'neutral' as const
}

function colorStatus(s: string) {
  if (s === 'encerrada') return 'success' as const
  if (s === 'em_tratamento') return 'info' as const
  return 'warning' as const
}

function labelStatus(s: string) {
  return statusItems.find(i => i.value === s)?.label || s
}

function novo() {
  editId.value = null
  Object.assign(form, {
    origem: '',
    titulo: '',
    severidade: 'media',
    status: 'aberta',
    prazo: '',
    acao_corretiva: '',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    origem: r.origem || '',
    titulo: r.titulo || '',
    severidade: r.severidade,
    status: r.status,
    prazo: r.prazo || '',
    acao_corretiva: r.acao_corretiva || '',
    terminal_id: r.terminal_id || undefined
  })
  open.value = true
}

async function salvar() {
  if (!form.titulo.trim()) {
    toast.add({ title: 'Informe o título.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      origem: form.origem.trim() || null,
      titulo: form.titulo.trim(),
      severidade: form.severidade,
      status: form.status,
      prazo: form.prazo || null,
      acao_corretiva: form.acao_corretiva.trim() || null,
      terminal_id: form.terminal_id || null,
      created_by: auth.usuario?.id || null
    }
    if (editId.value) {
      const { created_by: _, ...upd } = body
      const { error } = await client.from('nao_conformidades').update(upd).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('nao_conformidades').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Não conformidade salva', color: 'success' })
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
    title: 'Excluir',
    description: 'Excluir não conformidade?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('nao_conformidades').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Não conformidades
        </h1>
        <p class="text-sm text-muted mt-1">
          Tratamento de NCs por severidade e prazo.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/compliance"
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
          Nova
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
        Nenhuma não conformidade cadastrada.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Título
              </th>
              <th class="py-2 pr-3 font-medium">
                Origem
              </th>
              <th class="py-2 pr-3 font-medium">
                Severidade
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 pr-3 font-medium">
                Prazo
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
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
                {{ r.titulo }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.origem || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="colorSeveridade(r.severidade)"
                >
                  {{ r.severidade }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="colorStatus(r.status)"
                >
                  {{ labelStatus(r.status) }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ r.prazo?.split('-').reverse().join('/') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTerminal(r.terminal_id) }}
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
      :title="editId ? 'Editar NC' : 'Nova NC'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField
            label="Título"
            required
          >
            <UInput
              v-model="form.titulo"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Origem">
            <UInput
              v-model="form.origem"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Severidade">
            <USelect
              v-model="form.severidade"
              :items="severidadeItems"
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
          <UFormField label="Prazo">
            <UInput
              v-model="form.prazo"
              type="date"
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
          <UFormField label="Ação corretiva">
            <UTextarea
              v-model="form.acao_corretiva"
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
