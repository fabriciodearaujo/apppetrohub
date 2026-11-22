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

const { data, pending, refresh, error } = await useAsyncData(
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
  <div class="flex flex-col gap-5">
    <header class="flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Relatório de saídas
        </h1>
        <p class="mt-1 text-sm text-muted">
          Vendas por período e terminal.
        </p>
      </div>
      <UButton
        to="/sessoes/vendas"
        variant="link"
        color="neutral"
      >
        Voltar para Vendas
      </UButton>
    </header>

    <section
      aria-label="Filtros e ações"
      class="flex flex-wrap items-end gap-3 border-y border-default py-4"
    >
      <UFormField
        label="De"
        class="min-w-36 flex-1 sm:max-w-44"
      >
        <UInput
          v-model="dataIni"
          type="date"
          class="w-full"
        />
      </UFormField>
      <UFormField
        label="Até"
        class="min-w-36 flex-1 sm:max-w-44"
      >
        <UInput
          v-model="dataFim"
          type="date"
          class="w-full"
        />
      </UFormField>
      <UFormField
        label="Terminal"
        class="min-w-48 flex-1 sm:max-w-72"
      >
        <USelect
          v-model="terminalId"
          :items="terminalItems"
          placeholder="Todos"
          class="w-full"
        />
      </UFormField>
      <div class="flex gap-2 sm:ml-auto">
        <UButton
          variant="outline"
          color="neutral"
          icon="i-lucide-refresh-cw"
          :loading="pending"
          @click="refresh()"
        >
          Atualizar
        </UButton>
        <UButton
          variant="outline"
          color="neutral"
          icon="i-lucide-download"
          :disabled="pending || !!error || !data?.length"
          @click="exportar()"
        >
          Exportar CSV
        </UButton>
      </div>
    </section>

    <UAlert
      v-if="error"
      color="error"
      variant="subtle"
      title="Não foi possível carregar as saídas."
      description="Tente atualizar o relatório."
    />
    <p
      v-else-if="pending"
      class="py-8 text-sm text-muted"
      role="status"
    >
      Carregando saídas…
    </p>
    <section
      v-else
      aria-label="Saídas do período"
      class="min-w-0"
    >
      <div
        class="mb-3 flex flex-wrap items-baseline justify-between gap-2 text-sm"
        aria-live="polite"
      >
        <p class="text-muted">
          {{ data?.length ?? 0 }} registros exibidos
        </p>
        <p class="tabular-nums">
          Total exibido* <strong class="ml-2 text-base">{{ litros(totalL) }} L</strong>
        </p>
      </div>
      <p
        v-if="(data?.length ?? 0) >= 200"
        class="mb-3 border-l-2 border-warning pl-3 text-sm text-warning"
        role="status"
      >
        Limite de 200 registros atingido. Pode haver outras saídas no período; reduza o intervalo para conferir. O total e o CSV consideram apenas os registros exibidos.
      </p>
      <div
        v-if="!data?.length"
        class="border-y border-default py-12 text-center"
      >
        <p class="font-medium">
          Nenhuma saída encontrada
        </p>
        <p class="mt-1 text-sm text-muted">
          Confira o período e o terminal selecionados.
        </p>
      </div>
      <div
        v-else
        class="max-h-[65vh] overflow-auto rounded-md border border-default bg-elevated focus-visible:outline-2 focus-visible:outline-primary"
        tabindex="0"
        role="region"
        aria-label="Tabela de saídas; role para consultar todas as colunas"
      >
        <table class="w-full min-w-[1020px] text-sm [&_th]:px-3 [&_th]:py-3 [&_td]:px-3 [&_td]:py-2 [&_td]:align-top [&_td]:border-b [&_td]:border-default/60">
          <caption class="sr-only">
            Saídas de {{ dataIni }} a {{ dataFim }}. Volumes faturados e de saída ambiente em litros.
          </caption>
          <thead class="sticky top-0 z-10 bg-elevated">
            <tr class="text-left text-muted">
              <th
                scope="col"
                class="whitespace-nowrap font-medium"
              >
                Data e hora
              </th>
              <th
                scope="col"
                class="font-medium"
              >
                Placa
              </th>
              <th
                scope="col"
                class="font-medium"
              >
                Produto
              </th>
              <th
                scope="col"
                class="min-w-52 font-medium"
              >
                Cliente
              </th>
              <th
                scope="col"
                class="font-medium"
              >
                NF
              </th>
              <th
                scope="col"
                class="whitespace-nowrap text-right font-medium"
              >
                Faturado (L)
              </th>
              <th
                scope="col"
                class="whitespace-nowrap text-right font-medium"
              >
                Saída ambiente (L)
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in data"
              :key="r.id"
            >
              <td class="whitespace-nowrap tabular-nums">
                {{ new Date(r.data_mov).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'short' }) }}
              </td>
              <td class="whitespace-nowrap">
                {{ (r.placa || []).join(' / ') || '—' }}
              </td>
              <td class="min-w-36">
                {{ r.produtos?.nome_dois || r.produtos?.nome || '—' }}
              </td>
              <td class="min-w-52">
                {{ r.cliente || '—' }}
              </td>
              <td class="whitespace-nowrap tabular-nums">
                {{ r.nota_fiscal || '—' }}
              </td>
              <td class="whitespace-nowrap text-right tabular-nums">
                {{ litros(r.qtd_faturada) }}
              </td>
              <td class="whitespace-nowrap text-right tabular-nums">
                {{ litros(r.saida_amb) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p class="mt-3 text-sm text-muted">
        * Total e coluna Volume_L do CSV usam o volume faturado; quando ausente, usam a saída ambiente. Valores não informados aparecem como — na tabela. Exibição em litros inteiros; não representa volume corrigido a 20 °C.
      </p>
    </section>
  </div>
</template>
