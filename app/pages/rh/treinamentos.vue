<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['treinamentos_rh']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const tipoFiltro = ref<string | undefined>()

const form = reactive({
  colaborador_id: undefined as string | undefined,
  tipo: 'nr20',
  data_realizacao: '',
  validade: '',
  comprovante_url: '',
  observacao: ''
})

const { data: colaboradores } = await useAsyncData('rh-trein-colab', async () => {
  const { data, error } = await client.from('colaboradores').select('id, nome').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'rh-treinamentos',
  async () => {
    let q = client.from('treinamentos_rh').select('*').order('validade', { ascending: true, nullsFirst: false })
    if (tipoFiltro.value) q = q.eq('tipo', tipoFiltro.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [tipoFiltro] }
)

const colaboradorItems = computed(() =>
  (colaboradores.value ?? []).map(c => ({ label: c.nome, value: c.id }))
)

const tipoItems = [
  { label: 'NR-20', value: 'nr20' },
  { label: 'NR-33', value: 'nr33' },
  { label: 'NR-35', value: 'nr35' },
  { label: 'Brigada', value: 'brigada' },
  { label: 'CIPP', value: 'cipp' },
  { label: 'Outro', value: 'outro' }
]

function nomeColaborador(id: string) {
  return colaboradores.value?.find(c => c.id === id)?.nome || '—'
}

function labelTipo(t: string) {
  return tipoItems.find(i => i.value === t)?.label || t
}

function vencido(validade: string | null) {
  if (!validade) return false
  const hoje = new Date().toISOString().slice(0, 10)
  return validade < hoje
}

function novo() {
  editId.value = null
  Object.assign(form, {
    colaborador_id: undefined,
    tipo: 'nr20',
    data_realizacao: new Date().toISOString().slice(0, 10),
    validade: '',
    comprovante_url: '',
    observacao: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    colaborador_id: r.colaborador_id,
    tipo: r.tipo,
    data_realizacao: r.data_realizacao || '',
    validade: r.validade || '',
    comprovante_url: r.comprovante_url || '',
    observacao: r.observacao || ''
  })
  open.value = true
}

async function salvar() {
  if (!form.colaborador_id) {
    toast.add({ title: 'Selecione o colaborador.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      colaborador_id: form.colaborador_id,
      tipo: form.tipo,
      data_realizacao: form.data_realizacao || null,
      validade: form.validade || null,
      comprovante_url: form.comprovante_url.trim() || null,
      observacao: form.observacao.trim() || null
    }
    if (editId.value) {
      const { error } = await client.from('treinamentos_rh').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('treinamentos_rh').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Treinamento salvo', color: 'success' })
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
    description: "Excluir treinamento?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  await client.from('treinamentos_rh').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Treinamentos
        </h1>
        <p class="text-sm text-muted mt-1">
          NRs, brigada e validade de certificados.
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
      <UFormField
        label="Tipo"
        class="max-w-xs"
      >
        <USelect
          v-model="tipoFiltro"
          :items="tipoItems"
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
        Nenhum treinamento cadastrado.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Colaborador
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Realização
              </th>
              <th class="py-2 pr-3 font-medium">
                Validade
              </th>
              <th class="py-2 pr-3 font-medium">
                Comprovante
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
                {{ nomeColaborador(r.colaborador_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ labelTipo(r.tipo) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.data_realizacao?.split('-').reverse().join('/') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  v-if="r.validade"
                  variant="subtle"
                  :color="vencido(r.validade) ? 'error' : 'success'"
                >
                  {{ r.validade.split('-').reverse().join('/') }}
                  <span v-if="vencido(r.validade)"> · vencido</span>
                </UBadge>
                <span v-else>—</span>
              </td>
              <td class="py-2.5 pr-3">
                <a
                  v-if="r.comprovante_url"
                  :href="r.comprovante_url"
                  target="_blank"
                  rel="noopener"
                  class="text-primary underline"
                >
                  Abrir
                </a>
                <span v-else>—</span>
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
      :title="editId ? 'Editar treinamento' : 'Novo treinamento'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField
            label="Colaborador"
            required
          >
            <USelect
              v-model="form.colaborador_id"
              :items="colaboradorItems"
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
          <UFormField label="Data de realização">
            <UInput
              v-model="form.data_realizacao"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Validade">
            <UInput
              v-model="form.validade"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="URL do comprovante">
            <UInput
              v-model="form.comprovante_url"
              class="w-full"
              placeholder="https://"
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
