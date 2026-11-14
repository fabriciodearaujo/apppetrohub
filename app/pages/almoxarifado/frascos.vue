<script setup lang="ts">
import { agoraSaoPauloInput, dataHojeSaoPaulo, dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Row = {
  id: string
  data_mov: string
  tipo_op: string
  entrada_amb: number | null
  saida_amb: number | null
  placa: string[] | null
  cliente: string | null
  terminal_orig_id: string | null
  terminal_dest_id: string | null
  observacoes: string | null
}

const dataIni = ref(dataHojeSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  tipo: 'frasco_entrada' as 'frasco_entrada' | 'frasco_saida',
  qtd: '1',
  placa: '',
  cliente: '',
  observacoes: '',
  data_mov: agoraSaoPauloInput()
})

const { data: terminais } = await useAsyncData('frasco-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'almox-frascos',
  async () => {
    let q = client
      .from('movimentacoes')
      .select('id, data_mov, tipo_op, entrada_amb, saida_amb, placa, cliente, terminal_orig_id, terminal_dest_id, observacoes')
      .in('tipo_op', ['frasco_entrada', 'frasco_saida', 'compra_frasco'])
      .gte('data_mov', `${dataIni.value}T00:00:00`)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: false })
      .limit(200)

    if (terminalId.value) {
      q = q.or(`terminal_orig_id.eq.${terminalId.value},terminal_dest_id.eq.${terminalId.value}`)
    }

    const { data, error } = await q
    if (error) throw error
    return (data || []) as Row[]
  },
  { watch: [dataIni, dataFim, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))

const saldo = computed(() => {
  let s = 0
  for (const r of data.value ?? []) {
    if (r.tipo_op === 'frasco_entrada' || r.tipo_op === 'compra_frasco') s += Number(r.entrada_amb || 1)
    else s -= Number(r.saida_amb || 1)
  }
  return s
})

async function salvar() {
  const qtd = Number(form.qtd)
  if (!qtd || !terminalId.value) {
    toast.add({ title: 'Informe quantidade e terminal.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const isEntrada = form.tipo === 'frasco_entrada'
    const { error } = await client.from('movimentacoes').insert({
      tipo_op: form.tipo,
      tipo_mov: isEntrada ? 'entrada' : 'saida',
      tipo_mov_orig: isEntrada ? null : 'saida',
      tipo_mov_dest: isEntrada ? 'entrada' : null,
      entrada_amb: isEntrada ? qtd : 0,
      saida_amb: isEntrada ? 0 : qtd,
      qtd_faturada: qtd,
      placa: form.placa.trim() ? [form.placa.trim().toUpperCase()] : null,
      cliente: form.cliente.trim() || null,
      observacoes: form.observacoes.trim() || null,
      usuario_id: auth.usuario?.id || null,
      empresa_id: auth.usuario?.empresaId || null,
      data_mov: dataHoraSaoPauloParaUtc(form.data_mov),
      terminal_orig_id: isEntrada ? null : terminalId.value,
      terminal_dest_id: isEntrada ? terminalId.value : null,
      descricao: 'frasco amostra'
    })
    if (error) throw error
    toast.add({ title: 'Lançamento registrado', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Frascos de amostra
        </h1>
        <p class="text-sm text-muted mt-1">
          Entradas e saídas de frascos no período.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/almoxarifado"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="open = true"
        >
          Lançar
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-3">
        <UFormField label="De">
          <UInput
            v-model="dataIni"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Até">
          <UInput
            v-model="dataFim"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <p class="text-sm mb-3">
        Saldo no período:
        <span class="font-semibold tabular-nums">{{ saldo }}</span>
        frascos
      </p>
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
                Data
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Ref.
              </th>
              <th class="py-2 font-medium text-right">
                Qtd
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in data"
              :key="r.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ new Date(r.data_mov).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="r.tipo_op.includes('saida') ? 'error' : 'success'"
                >
                  {{ r.tipo_op }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ (r.placa || []).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.cliente || r.observacoes || '—' }}
              </td>
              <td class="py-2.5 text-right tabular-nums">
                {{ r.entrada_amb || r.saida_amb || 1 }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Lançar frasco"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Tipo">
            <USelect
              v-model="form.tipo"
              :items="[
                { label: 'Entrada', value: 'frasco_entrada' },
                { label: 'Saída', value: 'frasco_saida' }
              ]"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Quantidade">
            <UInput
              v-model="form.qtd"
              type="number"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Data">
            <UInput
              v-model="form.data_mov"
              type="datetime-local"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Placa">
            <UInput
              v-model="form.placa"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Referência / cliente">
            <UInput
              v-model="form.cliente"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Obs.">
            <UTextarea
              v-model="form.observacoes"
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
