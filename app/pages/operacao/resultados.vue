<script setup lang="ts">
import { dataHojeSaoPaulo, primeiroDiaMesSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'
import { dataBr } from '~/utils/operacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Linha = {
  cacl_id: string
  data: string
  tanque: string
  produto: string
  abertura: number
  entradas: number
  saidas: number
  fechamento_esperado: number
  fechamento_fisico: number
  resultado: number
}

type ResumoTanque = {
  mes: string
  tanque: string
  produto: string
  entradas: number
  saidas: number
  sobra: number
  perda: number
  liquido: number
  dias: number
}

const dataIni = ref(primeiroDiaMesSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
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
  entradas: linhas.value.reduce((s, l) => s + l.entradas, 0),
  saidas: linhas.value.reduce((s, l) => s + l.saidas, 0),
  sobra: linhas.value.reduce((s, l) => s + Math.max(l.resultado, 0), 0),
  perda: linhas.value.reduce((s, l) => s + Math.max(-l.resultado, 0), 0),
  liquido: linhas.value.reduce((s, l) => s + l.resultado, 0)
}))
const resumoMensal = computed<ResumoTanque[]>(() => {
  const grupos = new Map<string, ResumoTanque>()
  for (const linha of linhas.value) {
    const mes = linha.data.slice(0, 7)
    const chave = `${mes}|${linha.tanque}|${linha.produto}`
    const grupo = grupos.get(chave) || {
      mes, tanque: linha.tanque, produto: linha.produto,
      entradas: 0, saidas: 0, sobra: 0, perda: 0, liquido: 0, dias: 0
    }
    grupo.entradas += linha.entradas
    grupo.saidas += linha.saidas
    grupo.sobra += Math.max(linha.resultado, 0)
    grupo.perda += Math.max(-linha.resultado, 0)
    grupo.liquido += linha.resultado
    grupo.dias++
    grupos.set(chave, grupo)
  }
  return [...grupos.values()].sort((a, b) => b.mes.localeCompare(a.mes) || a.tanque.localeCompare(b.tanque))
})

function percentual(diferenca: number, base: number) {
  return base > 0 ? `${(diferenca / base * 100).toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 })}%` : '—'
}

async function consultar() {
  if (!terminalId.value) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!dataIni.value || !dataFim.value || dataIni.value > dataFim.value) {
    toast.add({ title: 'Informe um período válido.', color: 'warning' })
    return
  }

  carregando.value = true
  try {
    const fechamentos: Array<Pick<Database['public']['Tables']['cacl']['Row'],
      'id' | 'data' | 'tanque_id' | 'produto_id' | 'volume_20_inicial' | 'volume_20_final'
      | 'estoque_fechamento_esperado_20' | 'resultado_dia_20' | 'entradas_dia_20' | 'saidas_dia_20'>> = []
    for (let pagina = 0; ; pagina++) {
      const { data, error } = await client
        .from('cacl')
        .select('id, data, tanque_id, produto_id, volume_20_inicial, volume_20_final, estoque_fechamento_esperado_20, resultado_dia_20, entradas_dia_20, saidas_dia_20')
        .eq('terminal_id', terminalId.value)
        .eq('status', 'emitido')
        .not('data_abertura', 'is', null)
        .not('resultado_dia_20', 'is', null)
        .gte('data', dataIni.value)
        .lte('data', dataFim.value)
        .order('data', { ascending: false })
        .order('id', { ascending: false })
        .range(pagina * 1000, pagina * 1000 + 999)
      if (error) throw error
      fechamentos.push(...(data || []))
      if (!data || data.length < 1000) break
    }

    const idsTanques = [...new Set(fechamentos.map(c => c.tanque_id).filter(Boolean))] as string[]
    const { data: tanques, error: tanqueError } = idsTanques.length
      ? await client.from('tanques').select('id, referencia').in('id', idsTanques)
      : { data: [], error: null }
    if (tanqueError) throw tanqueError

    const tanqueMap = new Map((tanques ?? []).map(t => [t.id, t.referencia]))
    linhas.value = fechamentos.map((c) => {
      const entradas = Number(c.entradas_dia_20 ?? 0)
      const saidas = Number(c.saidas_dia_20 ?? 0)
      const esperado = Number(c.estoque_fechamento_esperado_20 ?? 0)
      const abertura = Number(c.volume_20_inicial ?? 0)
      const fechamento = Number(c.volume_20_final ?? 0)
      const produto = produtos.value?.find(p => p.id === c.produto_id)
      return {
        cacl_id: c.id,
        data: c.data,
        tanque: tanqueMap.get(c.tanque_id || '') || '—',
        produto: produto?.nome_dois || produto?.nome || '—',
        abertura,
        entradas,
        saidas,
        fechamento_esperado: esperado,
        fechamento_fisico: fechamento,
        resultado: Number(c.resultado_dia_20 ?? fechamento - esperado)
      }
    })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao apurar resultados', color: 'error' })
    linhas.value = []
  } finally {
    carregando.value = false
  }
}

function exportar() {
  downloadCsv(
    stampFilename('resultados-diarios'),
    ['Data', 'Tanque', 'Produto', 'Abertura', 'Entradas', 'Saidas', 'Fechamento esperado', 'Fechamento fisico', 'Sobra/perda'],
    linhas.value.map(l => [l.data, l.tanque, l.produto, l.abertura, l.entradas, l.saidas, l.fechamento_esperado, l.fechamento_fisico, l.resultado])
  )
}

function exportarMensal() {
  downloadCsv(
    stampFilename('sobras-perdas-tanques-mensal'),
    ['Mes', 'Tanque', 'Produto', 'Entradas_20', 'Saidas_20', 'Sobras_20', 'Perdas_20', 'Liquido_20', 'Indice_percentual'],
    resumoMensal.value.map(item => [
      item.mes, item.tanque, item.produto, item.entradas, item.saidas,
      item.sobra, item.perda, item.liquido,
      item.saidas > 0 ? item.liquido / item.saidas * 100 : null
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
          Sobras e perdas dos tanques
        </h1>
        <p class="text-sm text-muted mt-1">
          Abertura + entradas − saídas confrontadas com o fechamento físico do tanque, a 20°C.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/operacao/variacao-noturna"
          variant="soft"
          color="neutral"
          icon="i-lucide-moon"
        >
          Variação noturna
        </UButton>
        <UButton
          to="/relatorios/sobras-perdas"
          variant="soft"
          color="neutral"
          icon="i-lucide-arrow-left-right"
        >
          Visão consolidada
        </UButton>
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
          :disabled="!resumoMensal.length"
          @click="exportarMensal"
        >
          CSV mensal
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!linhas.length"
          @click="exportar"
        >
          CSV diário
        </UButton>
      </div>
    </div>

    <UCard v-if="resumoMensal.length">
      <h2 class="mb-2 font-semibold">
        Resumo mensal por tanque e produto
      </h2>
      <p class="mb-4 text-sm text-muted">
        Sobra/perda = fechamento medido − (abertura + entradas − saídas), a 20 °C. Índice = resultado líquido ÷ saídas a 20 °C; sem saídas, o índice fica indisponível. Sobras e perdas são somadas separadamente.
      </p>
      <div class="overflow-x-auto">
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Mês
              </th><th class="py-2 pr-3 font-medium">
                Tanque
              </th><th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Entradas 20 °C
              </th><th class="py-2 pr-3 text-right font-medium">
                Saídas 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Sobras
              </th><th class="py-2 pr-3 text-right font-medium">
                Perdas
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Líquido
              </th><th class="py-2 font-medium text-right">
                Índice
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in resumoMensal"
              :key="`${item.mes}-${item.tanque}-${item.produto}`"
              class="border-b border-default/60"
            >
              <td class="py-2 pr-3">
                {{ item.mes.slice(5) }}/{{ item.mes.slice(0, 4) }}
              </td>
              <td class="py-2 pr-3">
                {{ item.tanque }}
              </td><td class="py-2 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.entradas) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.saidas) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums text-success">
                {{ litros(item.sobra) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums text-error">
                {{ litros(item.perda) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.liquido) }} L
              </td>
              <td class="py-2 text-right tabular-nums">
                {{ percentual(item.liquido, item.saidas) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UAlert
      color="info"
      variant="subtle"
      icon="i-lucide-info"
      title="O primeiro dia é a base da sequência"
      description="O resultado diário começa a aparecer no segundo CACL consecutivo do tanque, porque a abertura do dia vem do CACL anterior."
    />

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

    <div class="grid gap-3 sm:grid-cols-5">
      <UCard>
        <p class="text-xs text-muted">
          Entradas
        </p><p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.entradas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas
        </p><p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.saidas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Sobras
        </p><p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.sobra) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Perdas
        </p><p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.perda) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Resultado líquido
        </p><p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.liquido) }}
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
        v-else-if="!linhas.length"
        class="text-sm text-muted"
      >
        Nenhum resultado diário emitido no período.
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
              </th><th class="py-2 pr-3 font-medium">
                Tanque
              </th><th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Abertura
              </th><th class="py-2 pr-3 font-medium text-right">
                Entradas
              </th><th class="py-2 pr-3 font-medium text-right">
                Saídas
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Fech. esperado
              </th><th class="py-2 pr-3 font-medium text-right">
                Fech. físico
              </th><th class="py-2 font-medium text-right">
                Sobra/perda
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="l in linhas"
              :key="l.cacl_id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ dataBr(l.data) }}
              </td><td class="py-2.5 pr-3 font-medium">
                <NuxtLink
                  :to="`/operacao/cacl/${l.cacl_id}`"
                  class="underline decoration-dotted underline-offset-4"
                >
                  {{ l.tanque }}
                </NuxtLink>
              </td><td class="py-2.5 pr-3">
                {{ l.produto }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.abertura) }}
              </td><td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ litros(l.entradas) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ litros(l.saidas) }}
              </td><td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.fechamento_esperado) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.fechamento_fisico) }}
              </td>
              <td
                class="py-2.5 text-right tabular-nums font-semibold"
                :class="l.resultado > 0 ? 'text-success' : l.resultado < 0 ? 'text-error' : ''"
              >
                {{ litros(l.resultado) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>
  </div>
</template>
