<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { useDataCircuito } from '~/composables/useDataCircuito'
import { colorStatusCircuito, labelStatusCircuito } from '~/utils/circuito'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'
import { intervaloDiaOperacional } from '~/utils/extratoTanque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()

type Row = {
  id: string
  data_mov: string
  cliente: string | null
  forma_pagamento: string | null
  qtd_faturada: number | null
  saida_amb: number | null
  placa: string[] | null
  status_circuito_orig: string | null
  produto_id: string | null
  empresa_id: string | null
  terminal_orig_id: string | null
  ordem_id: string | null
  ordens: {
    n_controle: number | null
    veic_parcial: boolean
    status_term_orig: string
  } | null
  produtos: { nome: string, nome_dois: string | null, codigo: string | null } | null
}

const route = useRoute()
const dataInicial = typeof route.query.data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(route.query.data) ? route.query.data : null
const { dataFiltro } = useDataCircuito(dataInicial)
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const empresaId = ref<string | undefined>(auth.usuario?.empresaId || undefined)
const busca = ref('')

const { data: terminais } = await useAsyncData('vendas-prog-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('vendas-prog-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'vendas-programacao',
  async () => {
    const { inicio, fim } = intervaloDiaOperacional(dataFiltro.value)
    let q = client
      .from('movimentacoes')
      .select(`
        id, data_mov, cliente, forma_pagamento, qtd_faturada, saida_amb, placa,
        status_circuito_orig, produto_id, empresa_id, terminal_orig_id, ordem_id,
        ordens ( n_controle, veic_parcial, status_term_orig ),
        produtos ( nome, nome_dois, codigo )
      `)
      .eq('tipo_op', 'venda')
      .gte('data_mov', inicio)
      .lt('data_mov', fim)
      .order('data_mov', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_orig_id', terminalId.value)
    if (empresaId.value) q = q.eq('empresa_id', empresaId.value)

    const { data, error } = await q
    if (error) throw error
    return (data || []) as unknown as Row[]
  },
  { watch: [dataFiltro, terminalId, empresaId] }
)

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)
const empresaItems = computed(() =>
  (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id }))
)

const filtrados = computed(() => {
  const t = busca.value.trim().toLowerCase()
  if (!t) return data.value ?? []
  return (data.value ?? []).filter((r) => {
    const placa = (r.placa || []).join(' ').toLowerCase()
    const prod = (r.produtos?.nome_dois || r.produtos?.nome || '').toLowerCase()
    const cli = (r.cliente || '').toLowerCase()
    const nc = String(r.ordens?.n_controle ?? '')
    return placa.includes(t) || prod.includes(t) || cli.includes(t) || nc.includes(t)
  })
})

function statusDe(r: Row) {
  return r.ordens?.status_term_orig || r.status_circuito_orig || '1'
}

function nomeProduto(r: Row) {
  return r.produtos?.nome_dois || r.produtos?.nome || '—'
}

function exportar() {
  downloadCsv(
    stampFilename('programacao'),
    ['N_controle', 'Placa', 'Produto', 'Cliente', 'Volume_L', 'Pagamento', 'Status'],
    filtrados.value.map(r => [
      r.ordens?.n_controle ?? '',
      (r.placa || []).join(' / '),
      nomeProduto(r),
      r.cliente || '',
      r.qtd_faturada ?? r.saida_amb ?? 0,
      r.forma_pagamento || '',
      labelStatusCircuito(statusDe(r))
    ])
  )
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Programação
        </h1>
        <p class="text-sm text-muted mt-1">
          Vendas da data escolhida. Agendamentos futuros ficam aqui até o dia de entrada no circuito.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/vendas/clientes"
          variant="ghost"
        >
          Clientes
        </UButton>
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
          :disabled="!filtrados.length"
          @click="exportar"
        >
          CSV
        </UButton>
        <UButton
          to="/vendas/nova"
          icon="i-lucide-plus"
        >
          Nova venda
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-4">
        <UFormField label="Data">
          <UInput
            v-model="dataFiltro"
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
        <UFormField label="Empresa">
          <USelect
            v-model="empresaId"
            :items="empresaItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Busca">
          <UInput
            v-model="busca"
            placeholder="Placa, produto, cliente…"
            icon="i-lucide-search"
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
        v-else-if="!filtrados.length"
        class="text-sm text-muted"
      >
        Nenhuma venda neste filtro.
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
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Volume (L)
              </th>
              <th class="py-2 pr-3 font-medium">
                Pagamento
              </th>
              <th class="py-2 font-medium">
                Status
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in filtrados"
              :key="r.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ r.ordens?.n_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3 font-medium">
                {{ (r.placa || []).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(r) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.cliente || '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(r.qtd_faturada ?? r.saida_amb ?? 0) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.forma_pagamento || '—' }}
              </td>
              <td class="py-2.5">
                <UBadge
                  :color="colorStatusCircuito(statusDe(r))"
                  variant="subtle"
                >
                  {{ labelStatusCircuito(statusDe(r)) }}
                </UBadge>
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
