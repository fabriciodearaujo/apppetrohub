<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()

type Row = {
  id: string
  data_mov: string
  cliente: string | null
  qtd_faturada: number | null
  saida_amb: number | null
  placa: string[] | null
  nota_fiscal: string | null
  produtos: { nome: string, nome_dois: string | null } | null
}

const dataIni = ref(dataHojeSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const { data: terminais } = await useAsyncData('saidas-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'vendas-saidas',
  async () => {
    let q = client
      .from('movimentacoes')
      .select('id, data_mov, cliente, qtd_faturada, saida_amb, placa, nota_fiscal, produtos ( nome, nome_dois )')
      .eq('tipo_op', 'venda')
      .gte('data_mov', `${dataIni.value}T00:00:00`)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: false })
      .limit(200)

    if (terminalId.value) q = q.eq('terminal_orig_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return (data || []) as unknown as Row[]
  },
  { watch: [dataIni, dataFim, terminalId] }
)

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)

const totalL = computed(() =>
  (data.value ?? []).reduce((acc, r) => acc + Number(r.qtd_faturada ?? r.saida_amb ?? 0), 0)
)

function exportar() {
  downloadCsv(
    stampFilename('saidas'),
    ['Data', 'Placa', 'Produto', 'Cliente', 'NF', 'Volume_L'],
    (data.value ?? []).map(r => [
      new Date(r.data_mov).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }),
      (r.placa || []).join(' / '),
      r.produtos?.nome_dois || r.produtos?.nome || '',
      r.cliente || '',
      r.nota_fiscal || '',
      r.qtd_faturada ?? r.saida_amb ?? 0
    ])
  )
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Relatório de saídas
        </h1>
        <p class="text-sm text-muted mt-1">
          Vendas / saídas no período.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/vendas"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!data?.length"
          @click="exportar"
        >
          CSV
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
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div class="flex justify-between items-center mb-3 text-sm">
        <span class="text-muted">{{ (data?.length ?? 0) }} registros</span>
        <span class="font-medium tabular-nums">Total: {{ litros(totalL) }} L</span>
      </div>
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
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 font-medium text-right">
                Volume (L)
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
                {{ (r.placa || []).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.produtos?.nome_dois || r.produtos?.nome || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.cliente || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.nota_fiscal || '—' }}
              </td>
              <td class="py-2.5 text-right tabular-nums">
                {{ litros(r.qtd_faturada ?? r.saida_amb ?? 0) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="mt-3 flex justify-end">
        <UButton
          variant="ghost"
          color="neutral"
          size="sm"
          icon="i-lucide-refresh-cw"
          @click="refresh()"
        >
          Atualizar
        </UButton>
      </div>
    </UCard>
  </div>
</template>
