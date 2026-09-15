<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['processos_juridicos']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const statusFiltro = ref<string | undefined>()

const form = reactive({
  numero: '',
  tipo: 'regulatorio',
  parte: '',
  terminal_id: undefined as string | undefined,
  status: 'aberto',
  prazo: '',
  responsavel: '',
  observacao: ''
})

const { data: terminais } = await useAsyncData('jur-proc-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'juridico-processos',
  async () => {
    let q = client.from('processos_juridicos').select('*').order('prazo', { ascending: true, nullsFirst: false })
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [statusFiltro] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const tipoItems = [
  { label: 'ANP', value: 'anp' },
  { label: 'Cível', value: 'civel' },
  { label: 'Trabalhista', value: 'trabalhista' },
  { label: 'Regulatório', value: 'regulatorio' },
  { label: 'Outro', value: 'outro' }
]
const statusItems = [
  { label: 'Aberto', value: 'aberto' },
  { label: 'Suspenso', value: 'suspenso' },
  { label: 'Encerrado', value: 'encerrado' }
]

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function novo() {
  editId.value = null
  Object.assign(form, {
    numero: '',
    tipo: 'regulatorio',
    parte: '',
    terminal_id: auth.usuario?.terminalId || undefined,
    status: 'aberto',
    prazo: '',
    responsavel: '',
    observacao: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    numero: r.numero || '',
    tipo: r.tipo,
    parte: r.parte || '',
    terminal_id: r.terminal_id || undefined,
    status: r.status,
    prazo: r.prazo || '',
    responsavel: r.responsavel || '',
    observacao: r.observacao || ''
  })
  open.value = true
}

async function salvar() {
  salvando.value = true
  try {
    const body = {
      numero: form.numero.trim() || null,
      tipo: form.tipo,
      parte: form.parte.trim() || null,
      terminal_id: form.terminal_id || null,
      status: form.status,
      prazo: form.prazo || null,
      responsavel: form.responsavel.trim() || null,
      observacao: form.observacao.trim() || null,
      created_by: auth.usuario?.id || null
    }
    if (editId.value) {
      const { error } = await client.from('processos_juridicos').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('processos_juridicos').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Processo salvo', color: 'success' })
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
    description: "Excluir processo?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  await client.from('processos_juridicos').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Processos jurídicos
        </h1>
        <p class="text-sm text-muted mt-1">
          Contencioso, ANP e prazos.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/juridico"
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
      <UFormField
        label="Status"
        class="max-w-xs"
      >
        <USelect
          v-model="statusFiltro"
          :items="statusItems"
          placeholder="Todos"
          class="w-full"
        />
      </UFormField>
    </UCard>

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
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
                Nº
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Parte
              </th>
              <th class="py-2 pr-3 font-medium">
                Prazo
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
                {{ r.numero || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.tipo }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.parte || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.prazo?.split('-').reverse().join('/') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="r.status === 'aberto' ? 'warning' : r.status === 'encerrado' ? 'success' : 'neutral'"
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
      :title="editId ? 'Editar processo' : 'Novo processo'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Número">
            <UInput
              v-model="form.numero"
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
          <UFormField label="Parte">
            <UInput
              v-model="form.parte"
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
          <UFormField label="Prazo">
            <UInput
              v-model="form.prazo"
              type="date"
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
          <UFormField label="Responsável">
            <UInput
              v-model="form.responsavel"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Obs.">
            <UTextarea
              v-model="form.observacao"
              class="w-full"
            />
          </UFormField>
          <p
            v-if="form.terminal_id"
            class="text-xs text-muted"
          >
            Base: {{ nomeTerminal(form.terminal_id) }}
          </p>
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
