<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Linha = {
  tanque_id: string
  referencia: string
  produto: string
  estoque_inicial: number
  entradas: number
  saidas: number
  estoque_final: number
  entradas_amb: number
  saidas_amb: number
}

const dataIni = ref(new Date(new Date().getFullYear(), new Date().getMonth(), 1).toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const carregando = ref(false)
const linhas = ref<Linha[]>([])

const { data: terminais } = await useAsyncData('res-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('res-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo')
  if (error) throw error
  return data
})

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))

const totais = computed(() => ({
  inicial: linhas.value.reduce((s, l) => s + l.estoque_inicial, 0),
  entradas: linhas.value.reduce((s, l) => s + l.entradas, 0),
  saidas: linhas.value.reduce((s, l) => s + l.saidas, 0),
  final: linhas.value.reduce((s, l) => s + l.estoque_final, 0)
}))

async function consultar() {
  if (!terminalId.value) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  carregando.value = true
  try {
    const { data: tanques, error } = await client
      .from('tanques')
      .select('id, referencia, produto_id')
      .eq('terminal_id', terminalId.value)
      .eq('status', 'Em operação')
      .order('referencia')
    if (error) throw error

    const result: Linha[] = []
    for (const t of tanques || []) {
      const { data: ini, error: eIni } = await client.rpc('fn_estoque_inicial_tanque', {
        p_tanque_id: t.id,
        p_data: dataIni.value
      })
      if (eIni) throw eIni

      const { data: movs, error: eMov } = await client
        .from('movimentacoes_tanque')
        .select('entrada_vinte, saida_vinte, entrada_amb, saida_amb')
        .eq('tanque_id', t.id)
        .gte('data_mov', `${dataIni.value}T00:00:00`)
        .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      if (eMov) throw eMov

      const entradas = (movs || []).reduce((s, m) => s + Number(m.entrada_vinte || 0), 0)
      const saidas = (movs || []).reduce((s, m) => s + Number(m.saida_vinte || 0), 0)
      const entradasAmb = (movs || []).reduce((s, m) => s + Number(m.entrada_amb || 0), 0)
      const saidasAmb = (movs || []).reduce((s, m) => s + Number(m.saida_amb || 0), 0)
      const estoqueInicial = Number(ini || 0)
      const prod = produtos.value?.find(p => p.id === t.produto_id)

      result.push({
        tanque_id: t.id,
        referencia: t.referencia,
        produto: prod?.nome_dois || prod?.nome || '—',
        estoque_inicial: estoqueInicial,
        entradas,
        saidas,
        estoque_final: estoqueInicial + entradas - saidas,
        entradas_amb: entradasAmb,
        saidas_amb: saidasAmb
      })
    }
    linhas.value = result
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
    linhas.value = []
  } finally {
    carregando.value = false
  }
}

function exportar() {
  downloadCsv(
    stampFilename('resultados'),
    ['Tanque', 'Produto', 'Inicial', 'Entradas', 'Saidas', 'Final'],
    linhas.value.map(l => [
      l.referencia,
      l.produto,
      l.estoque_inicial,
      l.entradas,
      l.saidas,
      l.estoque_final
    ])
  )
}

onMounted(() => {
  if (!terminalId.value && terminais.value?.[0]) terminalId.value = terminais.value[0].id
  if (terminalId.value) consultar()
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Resultados
        </h1>
        <p class="text-sm text-muted mt-1">
          Movimentação por tanque no período (20 °C).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/operacao"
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
          :disabled="!linhas.length"
          @click="exportar"
        >
          CSV
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-4 items-end">
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            class="w-full"
          />
        </UFormField>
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
        <UButton
          :loading="carregando"
          icon="i-lucide-search"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div class="grid gap-3 sm:grid-cols-4">
      <UCard>
        <p class="text-xs text-muted">
          Inicial
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.inicial) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Entradas
        </p>
        <p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.entradas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas
        </p>
        <p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.saidas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Final
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.final) }}
        </p>
      </UCard>
    </div>

    <UCard>
      <div
        v-if="carregando"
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
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Inicial
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Entradas
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Saídas
              </th>
              <th class="py-2 font-medium text-right">
                Final
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="l in linhas"
              :key="l.tanque_id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ l.referencia }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.produto }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.estoque_inicial) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ litros(l.entradas) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ litros(l.saidas) }}
              </td>
              <td class="py-2.5 text-right tabular-nums font-semibold">
                {{ litros(l.estoque_final) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>
  </div>
</template>
