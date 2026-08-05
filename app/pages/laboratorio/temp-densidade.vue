<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Medicao = Database['public']['Tables']['temp_e_dens']['Row']

const buscaPlaca = ref('')
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  placa: '',
  temp_amostra: '',
  densid_obs: '',
  temp_ct: '',
  produto_id: undefined as string | undefined,
  terminal_id: undefined as string | undefined,
  data_hora_medicao: new Date().toISOString().slice(0, 16)
})

const { data: produtos } = await useAsyncData('lab-produtos', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('lab-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData('lab-temp-dens', async () => {
  let q = client.from('temp_e_dens').select('*').order('data_hora_medicao', { ascending: false }).limit(200)
  if (!auth.isAdmin && auth.usuario?.terminalId) {
    q = q.eq('terminal_id', auth.usuario.terminalId)
  }
  const { data, error } = await q
  if (error) throw error
  return data as Medicao[]
})

const filtradas = computed(() => {
  const q = buscaPlaca.value.trim().toLowerCase()
  if (!q) return data.value ?? []
  return (data.value ?? []).filter(m => (m.placa || '').toLowerCase().includes(q))
})

const medias = computed(() => {
  const list = filtradas.value
  if (!list.length) return null
  const avg = (fn: (m: Medicao) => number | null) => {
    const vals = list.map(fn).filter((v): v is number => v != null && !Number.isNaN(Number(v))).map(Number)
    if (!vals.length) return null
    return vals.reduce((a, b) => a + b, 0) / vals.length
  }
  return {
    temp_amostra: avg(m => m.temp_amostra),
    densid_obs: avg(m => m.densid_obs),
    temp_ct: avg(m => m.temp_ct),
    n: list.length
  }
})

const produtoItems = computed(() =>
  (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome, value: p.id }))
)
const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)

function nomeProduto(id: string | null) {
  if (!id) return '—'
  return produtos.value?.find(p => p.id === id)?.nome || '—'
}

function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function novo() {
  Object.assign(form, {
    placa: '',
    temp_amostra: '',
    densid_obs: '',
    temp_ct: '',
    produto_id: undefined,
    terminal_id: auth.usuario?.terminalId || undefined,
    data_hora_medicao: new Date().toISOString().slice(0, 16)
  })
  open.value = true
}

async function salvar() {
  salvando.value = true
  try {
    const { error } = await client.from('temp_e_dens').insert({
      placa: form.placa.trim().toUpperCase() || null,
      temp_amostra: form.temp_amostra ? Number(form.temp_amostra) : null,
      densid_obs: form.densid_obs ? Number(form.densid_obs) : null,
      temp_ct: form.temp_ct ? Number(form.temp_ct) : null,
      produto_id: form.produto_id || null,
      terminal_id: form.terminal_id || null,
      usuario_id: auth.usuario?.id || null,
      data_hora_medicao: new Date(form.data_hora_medicao).toISOString()
    })
    if (error) throw error
    toast.add({ title: 'Medição salva', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(m: Medicao) {
  const ok = await confirmDialog({
    title: "Excluir",
    description: "Excluir esta medição?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  const { error } = await client.from('temp_e_dens').delete().eq('id', m.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}

function fmt(n: number | null | undefined) {
  if (n == null) return '—'
  return Number(n).toFixed(2)
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Temp. / dens. média
        </h1>
        <p class="text-sm text-muted mt-1">
          Medições de temperatura e densidade observada.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/laboratorio"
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
          Nova medição
        </UButton>
      </div>
    </div>

    <div class="flex flex-wrap gap-3 items-end">
      <UInput
        v-model="buscaPlaca"
        icon="i-lucide-search"
        placeholder="Filtrar por placa…"
        class="max-w-xs"
      />
      <div
        v-if="medias"
        class="flex flex-wrap gap-2 text-sm"
      >
        <UBadge
          variant="subtle"
          color="neutral"
        >
          n={{ medias.n }}
        </UBadge>
        <UBadge variant="subtle">
          Temp. amostra média: {{ fmt(medias.temp_amostra) }}
        </UBadge>
        <UBadge variant="subtle">
          Dens. obs média: {{ fmt(medias.densid_obs) }}
        </UBadge>
        <UBadge variant="subtle">
          Temp. CT média: {{ fmt(medias.temp_ct) }}
        </UBadge>
      </div>
    </div>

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
                Data/hora
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                T. amostra
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens. obs
              </th>
              <th class="py-2 pr-3 font-medium">
                T. CT
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="m in filtradas"
              :key="m.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 text-muted whitespace-nowrap">
                {{ new Date(m.data_hora_medicao).toLocaleString('pt-BR') }}
              </td>
              <td class="py-3 pr-3 font-mono">
                {{ m.placa || '—' }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeProduto(m.produto_id) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.temp_amostra) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.densid_obs) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.temp_ct) }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeTerminal(m.terminal_id) }}
              </td>
              <td class="py-3 text-right">
                <UButton
                  size="sm"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-trash-2"
                  @click="remover(m)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!filtradas.length"
          class="text-sm text-muted py-4"
        >
          Nenhuma medição. Cadastre terminais/produtos se os selects estiverem vazios.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      title="Nova medição"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField label="Data/hora">
            <UInput
              v-model="form.data_hora_medicao"
              type="datetime-local"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Placa">
            <UInput
              v-model="form.placa"
              class="w-full uppercase"
            />
          </UFormField>
          <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
            <UFormField label="Temp. amostra">
              <UInput
                v-model="form.temp_amostra"
                type="number"
                step="0.01"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.densid_obs"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. CT">
              <UInput
                v-model="form.temp_ct"
                type="number"
                step="0.01"
                class="w-full"
              />
            </UFormField>
          </div>
          <UFormField label="Produto">
            <USelect
              v-model="form.produto_id"
              :items="produtoItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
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
