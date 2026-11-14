<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['checklists_compliance']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const tipoFiltro = ref<string | undefined>()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const form = reactive({
  tipo: 'interno',
  titulo: '',
  terminal_id: undefined as string | undefined,
  data: dataHojeSaoPaulo(),
  resultado: 'ok',
  observacao: ''
})

const { data: terminais } = await useAsyncData('comp-check-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'compliance-checklists',
  async () => {
    let q = client.from('checklists_compliance').select('*').order('data', { ascending: false })
    if (tipoFiltro.value) q = q.eq('tipo', tipoFiltro.value)
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [tipoFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const tipoItems = [
  { label: 'Portaria', value: 'portaria' },
  { label: 'NR', value: 'nr' },
  { label: 'ANP', value: 'anp' },
  { label: 'Interno', value: 'interno' },
  { label: 'Outro', value: 'outro' }
]
const resultadoItems = [
  { label: 'OK', value: 'ok' },
  { label: 'Parcial', value: 'parcial' },
  { label: 'Não OK', value: 'nao_ok' }
]

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function labelTipo(t: string) {
  return tipoItems.find(i => i.value === t)?.label || t
}

function colorResultado(r: string) {
  if (r === 'ok') return 'success' as const
  if (r === 'parcial') return 'warning' as const
  return 'error' as const
}

function labelResultado(r: string) {
  return resultadoItems.find(i => i.value === r)?.label || r
}

function novo() {
  editId.value = null
  Object.assign(form, {
    tipo: 'interno',
    titulo: '',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    data: dataHojeSaoPaulo(),
    resultado: 'ok',
    observacao: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    tipo: r.tipo,
    titulo: r.titulo || '',
    terminal_id: r.terminal_id || undefined,
    data: r.data || dataHojeSaoPaulo(),
    resultado: r.resultado,
    observacao: r.observacao || ''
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
    if (editId.value) {
      const { error } = await client.from('checklists_compliance').update({
        tipo: form.tipo,
        titulo: form.titulo.trim(),
        terminal_id: form.terminal_id || null,
        data: form.data,
        resultado: form.resultado,
        observacao: form.observacao.trim() || null
      }).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('checklists_compliance').insert({
        tipo: form.tipo,
        titulo: form.titulo.trim(),
        terminal_id: form.terminal_id || null,
        data: form.data,
        resultado: form.resultado,
        itens: [{ item: 'Itens verificados', ok: true }],
        observacao: form.observacao.trim() || null,
        created_by: auth.usuario?.id || null
      })
      if (error) throw error
    }
    toast.add({ title: 'Checklist salvo', color: 'success' })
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
    description: 'Excluir checklist?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('checklists_compliance').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Checklists
        </h1>
        <p class="text-sm text-muted mt-1">
          Inspeções, portarias e verificações de compliance.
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
          Novo
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
        <UFormField label="Tipo">
          <USelect
            v-model="tipoFiltro"
            :items="tipoItems"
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
        Nenhum checklist cadastrado.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Data
              </th>
              <th class="py-2 pr-3 font-medium">
                Título
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
              </th>
              <th class="py-2 pr-3 font-medium">
                Resultado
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
              <td class="py-2.5 pr-3">
                {{ r.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3 font-medium">
                {{ r.titulo }}
              </td>
              <td class="py-2.5 pr-3">
                {{ labelTipo(r.tipo) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTerminal(r.terminal_id) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="colorResultado(r.resultado)"
                >
                  {{ labelResultado(r.resultado) }}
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
      :title="editId ? 'Editar checklist' : 'Novo checklist'"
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
          <UFormField label="Tipo">
            <USelect
              v-model="form.tipo"
              :items="tipoItems"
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
          <UFormField label="Data">
            <UInput
              v-model="form.data"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Resultado">
            <USelect
              v-model="form.resultado"
              :items="resultadoItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Obs.">
            <UTextarea
              v-model="form.observacao"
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
