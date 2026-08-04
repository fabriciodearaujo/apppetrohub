<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { hojeISO, litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

const { data: tanques } = await useAsyncData('pt-tanques', async () => {
  const { data, error } = await client.from('tanques').select('id, referencia, produto_id, terminal_id').order('referencia')
  if (error) throw error
  return data
})

const tanqueId = ref<string | undefined>(
  typeof route.query.tanque === 'string' ? route.query.tanque : undefined
)
const dataRef = ref(hojeISO())
const open = ref(false)
const salvando = ref(false)
const form = reactive({
  descricao: '',
  tipo_mov: 'entrada',
  volume: '',
  data_mov: new Date().toISOString().slice(0, 16)
})

const tanqueItems = computed(() =>
  (tanques.value ?? []).map(t => ({ label: t.referencia, value: t.id }))
)

const tanque = computed(() => tanques.value?.find(t => t.id === tanqueId.value))

const { data: saldoInicial, refresh: refreshSaldo } = await useAsyncData(
  'pt-saldo',
  async () => {
    if (!tanqueId.value) return 0
    const { data, error } = await client.rpc('fn_estoque_inicial_tanque', {
      p_tanque_id: tanqueId.value,
      p_data: dataRef.value
    })
    if (error) throw error
    return Number(data || 0)
  },
  { watch: [tanqueId, dataRef] }
)

const { data: movimentos, pending, refresh } = await useAsyncData(
  'pt-movs',
  async () => {
    if (!tanqueId.value) return []
    const { data, error } = await client
      .from('movimentacoes_tanque')
      .select('*')
      .eq('tanque_id', tanqueId.value)
      .gte('data_mov', `${dataRef.value}T00:00:00`)
      .lte('data_mov', `${dataRef.value}T23:59:59`)
      .order('data_mov')
    if (error) throw error
    return data
  },
  { watch: [tanqueId, dataRef] }
)

const saldoFinal = computed(() => {
  const delta = (movimentos.value || []).reduce(
    (s, m) => s + Number(m.entrada_vinte) - Number(m.saida_vinte),
    0
  )
  return Number(saldoInicial.value || 0) + delta
})

async function salvarMov() {
  if (!tanqueId.value) {
    toast.add({ title: 'Selecione um tanque.', color: 'warning' })
    return
  }
  const vol = Number(form.volume)
  if (!vol || vol <= 0) {
    toast.add({ title: 'Informe o volume em litros.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const t = tanque.value
    const entrada = form.tipo_mov === 'entrada' ? vol : 0
    const saida = form.tipo_mov === 'saida' ? vol : 0
    const { error } = await client.from('movimentacoes_tanque').insert({
      tanque_id: tanqueId.value,
      produto_id: t?.produto_id || null,
      terminal_id: t?.terminal_id || null,
      descricao: form.descricao.trim() || 'Movimentação avulsa',
      tipo_mov: form.tipo_mov,
      data_mov: new Date(form.data_mov).toISOString(),
      entrada_amb: entrada,
      entrada_vinte: entrada,
      saida_amb: saida,
      saida_vinte: saida
    })
    if (error) throw error
    toast.add({ title: 'Movimentação lançada', color: 'success' })
    open.value = false
    form.volume = ''
    form.descricao = ''
    await Promise.all([refresh(), refreshSaldo()])
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(id: string) {
  const ok = await confirmDialog({
    title: "Excluir",
    description: "Excluir movimentação?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  const { error } = await client.from('movimentacoes_tanque').delete().eq('id', id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await Promise.all([refresh(), refreshSaldo()])
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Estoque por tanque
        </h1>
        <p class="text-sm text-muted mt-1">
          Ledger do dia + lançamento avulso.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/estoques/tanques"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Tanques
        </UButton>
        <UButton
          icon="i-lucide-plus"
          :disabled="!tanqueId"
          @click="open = true"
        >
          Lançar
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="flex flex-wrap gap-3 items-end">
        <UFormField
          label="Tanque"
          class="min-w-52"
        >
          <USelect
            v-model="tanqueId"
            :items="tanqueItems"
            value-key="value"
            label-key="label"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Data">
          <UInput
            v-model="dataRef"
            type="date"
          />
        </UFormField>
      </div>
    </UCard>

    <div
      v-if="tanqueId"
      class="grid grid-cols-2 gap-3 max-w-md"
    >
      <UCard>
        <p class="text-xs text-muted">
          Saldo inicial
        </p>
        <p class="text-lg font-semibold">
          {{ litros(saldoInicial) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saldo final
        </p>
        <p class="text-lg font-semibold">
          {{ litros(saldoFinal) }}
        </p>
      </UCard>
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
                Hora
              </th>
              <th class="py-2 pr-3 font-medium">
                Descrição
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Entrada
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Saída
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="m in movimentos || []"
              :key="m.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 text-muted whitespace-nowrap">
                {{ new Date(m.data_mov).toLocaleTimeString('pt-BR') }}
              </td>
              <td class="py-3 pr-3">
                {{ m.descricao || m.tipo_mov || '—' }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums text-success">
                {{ m.entrada_vinte ? litros(m.entrada_vinte) : '—' }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums text-error">
                {{ m.saida_vinte ? litros(m.saida_vinte) : '—' }}
              </td>
              <td class="py-3 text-right">
                <UButton
                  size="sm"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-trash-2"
                  @click="remover(m.id)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="tanqueId && !(movimentos || []).length"
          class="text-sm text-muted py-4"
        >
          Sem movimentos neste dia.
        </p>
        <p
          v-if="!tanqueId"
          class="text-sm text-muted py-4"
        >
          Selecione um tanque.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      title="Movimentação avulsa"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField label="Tipo">
            <USelect
              v-model="form.tipo_mov"
              :items="[
                { label: 'Entrada', value: 'entrada' },
                { label: 'Saída', value: 'saida' }
              ]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Volume (L a 20°C)"
            required
          >
            <UInput
              v-model="form.volume"
              type="number"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Descrição">
            <UInput
              v-model="form.descricao"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Data/hora">
            <UInput
              v-model="form.data_mov"
              type="datetime-local"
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
            @click="salvarMov"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
