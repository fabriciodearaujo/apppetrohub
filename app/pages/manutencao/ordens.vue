<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['os_manutencao']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const statusFiltro = ref<string | undefined>()

const form = reactive({
  numero: '',
  ativo_id: undefined as string | undefined,
  prioridade: 'media',
  status: 'aberta',
  descricao: '',
  previsao: '',
  conclusao: '',
  responsavel: ''
})

const { data: ativos } = await useAsyncData('man-os-ativos', async () => {
  const { data, error } = await client.from('ativos').select('id, tag, tipo').order('tag')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'manutencao-ordens',
  async () => {
    let q = client.from('os_manutencao').select('*').order('created_at', { ascending: false })
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [statusFiltro] }
)

const ativoItems = computed(() =>
  (ativos.value ?? []).map(a => ({
    label: `${a.tag} (${a.tipo})`,
    value: a.id
  }))
)

const prioridadeItems = [
  { label: 'Baixa', value: 'baixa' },
  { label: 'Média', value: 'media' },
  { label: 'Alta', value: 'alta' },
  { label: 'Crítica', value: 'critica' }
]
const statusItems = [
  { label: 'Aberta', value: 'aberta' },
  { label: 'Em andamento', value: 'em_andamento' },
  { label: 'Concluída', value: 'concluida' },
  { label: 'Cancelada', value: 'cancelada' }
]

function nomeAtivo(id: string | null) {
  if (!id) return '—'
  const a = ativos.value?.find(x => x.id === id)
  return a ? a.tag : '—'
}

function colorPrioridade(p: string) {
  if (p === 'critica') return 'error' as const
  if (p === 'alta') return 'warning' as const
  if (p === 'media') return 'info' as const
  return 'neutral' as const
}

function colorStatus(s: string) {
  if (s === 'concluida') return 'success' as const
  if (s === 'em_andamento') return 'info' as const
  if (s === 'cancelada') return 'neutral' as const
  return 'warning' as const
}

function labelStatus(s: string) {
  return statusItems.find(i => i.value === s)?.label || s
}

function novo() {
  editId.value = null
  Object.assign(form, {
    numero: '',
    ativo_id: undefined,
    prioridade: 'media',
    status: 'aberta',
    descricao: '',
    previsao: '',
    conclusao: '',
    responsavel: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    numero: r.numero || '',
    ativo_id: r.ativo_id || undefined,
    prioridade: r.prioridade,
    status: r.status,
    descricao: r.descricao || '',
    previsao: r.previsao || '',
    conclusao: r.conclusao || '',
    responsavel: r.responsavel || ''
  })
  open.value = true
}

async function salvar() {
  if (!form.descricao.trim()) {
    toast.add({ title: 'Informe a descrição.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      numero: form.numero.trim() || null,
      ativo_id: form.ativo_id || null,
      prioridade: form.prioridade,
      status: form.status,
      descricao: form.descricao.trim(),
      previsao: form.previsao || null,
      conclusao: form.conclusao || null,
      responsavel: form.responsavel.trim() || null,
      created_by: auth.usuario?.id || null
    }
    if (editId.value) {
      const { created_by: _, ...upd } = body
      const { error } = await client.from('os_manutencao').update(upd).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('os_manutencao').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Ordem salva', color: 'success' })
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
    description: 'Excluir ordem de serviço?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('os_manutencao').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Ordens de serviço
        </h1>
        <p class="text-sm text-muted mt-1">
          OS de manutenção por ativo e prioridade.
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
          Nova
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
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhuma ordem cadastrada.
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
                Ativo
              </th>
              <th class="py-2 pr-3 font-medium">
                Prioridade
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 pr-3 font-medium">
                Descrição
              </th>
              <th class="py-2 pr-3 font-medium">
                Previsão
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
                {{ nomeAtivo(r.ativo_id) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="colorPrioridade(r.prioridade)"
                >
                  {{ r.prioridade }}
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
              <td class="py-2.5 pr-3 max-w-xs truncate">
                {{ r.descricao }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.previsao?.split('-').reverse().join('/') || '—' }}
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
      :title="editId ? 'Editar OS' : 'Nova OS'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Número">
            <UInput
              v-model="form.numero"
              class="w-full"
              placeholder="Gerado automaticamente se vazio"
            />
          </UFormField>
          <UFormField label="Ativo">
            <USelect
              v-model="form.ativo_id"
              :items="ativoItems"
              placeholder="Nenhum"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Prioridade">
            <USelect
              v-model="form.prioridade"
              :items="prioridadeItems"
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
          <UFormField
            label="Descrição"
            required
          >
            <UTextarea
              v-model="form.descricao"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Previsão">
            <UInput
              v-model="form.previsao"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Conclusão">
            <UInput
              v-model="form.conclusao"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Responsável">
            <UInput
              v-model="form.responsavel"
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
