<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { litros } from '~/utils/estoque'
import { dataBr } from '~/utils/operacao'
import {
  calcularVariacaoNoturna,
  dataHojeSaoPaulo,
  deslocarDataISO,
  ocorreuNaNoite
} from '~/utils/variacaoNoturna'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Cacl = Database['public']['Tables']['cacl']['Row']
type Movimento = Pick<Database['public']['Tables']['movimentacoes_tanque']['Row'],
  'tanque_id' | 'data_mov' | 'entrada_vinte' | 'saida_vinte'>

type Linha = {
  tanqueId: string
  tanque: string
  produto: string
  caclFechamentoId: string
  caclAberturaId: string | null
  fechamento20: number
  abertura20: number | null
  entradas20: number
  saidas20: number
  esperado20: number | null
  variacao20: number | null
  horarioFechamento: string
  horarioAbertura: string | null
}

const dataAbertura = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const carregando = ref(false)
const linhas = ref<Linha[]>([])
const consultado = ref(false)
const dataFechamento = computed(() => deslocarDataISO(dataAbertura.value, -1))

const { data: terminais } = await useAsyncData('variacao-noturna-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const terminalItems = computed(() => (terminais.value ?? [])
  .filter(terminal => terminal.ativo)
  .map(terminal => ({ label: terminal.nome, value: terminal.id })))

const leiturasDisponiveis = computed(() => linhas.value.filter(linha => linha.variacao20 != null))
const variacaoTotal = computed(() => leiturasDisponiveis.value.reduce((total, linha) => total + (linha.variacao20 ?? 0), 0))

function numero(valor: number | null | undefined): number {
  return Number(valor ?? 0)
}

function sinalLitros(valor: number): string {
  return `${valor > 0 ? '+' : ''}${litros(valor)} L`
}

async function consultar() {
  if (!terminalId.value || !dataAbertura.value) {
    toast.add({ title: 'Selecione o terminal e a data da abertura.', color: 'warning' })
    return
  }

  carregando.value = true
  consultado.value = false
  try {
    const [anteriores, atuais] = await Promise.all([
      client.from('cacl').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('tipo', 'verificacao')
        .eq('data', dataFechamento.value)
        .eq('status', 'emitido'),
      client.from('cacl').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('tipo', 'verificacao')
        .eq('data', dataAbertura.value)
        .in('status', ['pendente', 'aguardando', 'emitido'])
    ])
    if (anteriores.error) throw anteriores.error
    if (atuais.error) throw atuais.error

    const fechamentos = (anteriores.data ?? []).filter(cacl => cacl.tanque_id && cacl.volume_20_final != null && cacl.horario_final) as Cacl[]
    const aberturas = new Map((atuais.data ?? []).filter(cacl => cacl.tanque_id).map(cacl => [cacl.tanque_id, cacl as Cacl]))
    const tanquesIds = [...new Set(fechamentos.map(cacl => cacl.tanque_id).filter((id): id is string => !!id))]

    if (!tanquesIds.length) {
      linhas.value = []
      consultado.value = true
      return
    }

    const [tanquesResult, produtosResult] = await Promise.all([
      client.from('tanques').select('id, referencia').in('id', tanquesIds),
      client.from('produtos').select('id, nome, nome_dois')
    ])
    if (tanquesResult.error) throw tanquesResult.error
    if (produtosResult.error) throw produtosResult.error

    const movimentos: Movimento[] = []
    const limiteFim = `${deslocarDataISO(dataAbertura.value, 1)}T12:00:00Z`
    for (let pagina = 0; ; pagina++) {
      const { data, error } = await client.from('movimentacoes_tanque')
        .select('tanque_id, data_mov, entrada_vinte, saida_vinte')
        .eq('terminal_id', terminalId.value)
        .is('cacl_id', null)
        .in('tanque_id', tanquesIds)
        .gte('data_mov', `${dataFechamento.value}T00:00:00Z`)
        .lt('data_mov', limiteFim)
        .order('data_mov')
        .range(pagina * 1000, pagina * 1000 + 999)
      if (error) throw error
      movimentos.push(...(data ?? []))
      if (!data || data.length < 1000) break
    }

    const tanqueMap = new Map((tanquesResult.data ?? []).map(tanque => [tanque.id, tanque.referencia]))
    const produtoMap = new Map((produtosResult.data ?? []).map(produto => [produto.id, produto.nome_dois || produto.nome]))

    linhas.value = fechamentos.map((fechamento) => {
      const abertura = aberturas.get(fechamento.tanque_id)
      const horarioFechamento = fechamento.horario_final!
      const horarioAbertura = abertura?.horario_inicial ?? null
      const abertura20 = abertura?.volume_20_inicial == null || !horarioAbertura
        ? null
        : numero(abertura.volume_20_inicial)
      const movimentosNoite = horarioAbertura
        ? movimentos.filter(movimento => movimento.tanque_id === fechamento.tanque_id && ocorreuNaNoite(
            movimento.data_mov,
            dataFechamento.value,
            horarioFechamento,
            dataAbertura.value,
            horarioAbertura
          ))
        : []
      const entradas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.entrada_vinte), 0)
      const saidas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.saida_vinte), 0)
      const fechamento20 = numero(fechamento.volume_20_final)
      const esperado20 = abertura20 == null ? null : fechamento20 + entradas20 - saidas20

      return {
        tanqueId: fechamento.tanque_id!,
        tanque: tanqueMap.get(fechamento.tanque_id!) || '—',
        produto: produtoMap.get(fechamento.produto_id || '') || '—',
        caclFechamentoId: fechamento.id,
        caclAberturaId: abertura?.id ?? null,
        fechamento20,
        abertura20,
        entradas20,
        saidas20,
        esperado20,
        variacao20: abertura20 == null ? null : calcularVariacaoNoturna(fechamento20, abertura20, entradas20, saidas20),
        horarioFechamento,
        horarioAbertura
      }
    }).sort((a, b) => a.tanque.localeCompare(b.tanque))
    consultado.value = true
  } catch (erro) {
    linhas.value = []
    toast.add({ title: erro instanceof Error ? erro.message : 'Não foi possível consultar as leituras noturnas.', color: 'error' })
  } finally {
    carregando.value = false
  }
}

onMounted(() => {
  if (!terminalId.value && terminais.value?.[0]) terminalId.value = terminais.value[0].id
  if (terminalId.value) consultar()
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Variação noturna dos tanques
        </h1>
        <p class="mt-1 text-sm text-muted">
          Fechamento de um dia × abertura do dia seguinte, a 20 °C. Monitoramento físico separado das sobras e perdas diárias.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <UButton
          to="/operacao/cacl"
          variant="soft"
          color="neutral"
          icon="i-lucide-clipboard-list"
        >
          Registrar abertura no CACL
        </UButton>
        <UButton
          to="/operacao/resultados"
          variant="ghost"
          color="neutral"
          icon="i-lucide-chart-no-axes-combined"
        >
          Sobras e perdas do dia
        </UButton>
      </div>
    </div>

    <UAlert
      color="info"
      variant="soft"
      icon="i-lucide-moon"
      title="Indicador de comportamento noturno"
      description="Esta visão é apenas um comparativo físico da noite: não soma sua variação ao resultado diário ou mensal de sobras e perdas. Uma abertura ainda não registrada aparece como pendente."
    />

    <UCard>
      <div class="grid gap-3 sm:grid-cols-3 sm:items-end">
        <UFormField label="Data da abertura">
          <UInput
            v-model="dataAbertura"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Selecione"
            class="w-full"
          />
        </UFormField>
        <UButton
          icon="i-lucide-search"
          :loading="carregando"
          class="justify-center"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div
      v-if="consultado && linhas.length"
      class="grid gap-3 sm:grid-cols-3"
    >
      <UCard>
        <p class="text-sm text-muted">
          Tanques com fechamento anterior
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Aberturas registradas
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasDisponiveis.length }} / {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Variação líquida observada
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasDisponiveis.length ? sinalLitros(variacaoTotal) : '—' }}
        </p>
      </UCard>
    </div>

    <UCard v-if="consultado && linhas.length">
      <p class="mb-4 text-sm text-muted">
        Variação = abertura medida − (fechamento anterior + entradas da noite − saídas da noite). Intervalo: após o fechamento de {{ dataBr(dataFechamento) }} até a abertura de {{ dataBr(dataAbertura) }}.
      </p>
      <div class="overflow-x-auto">
        <table class="w-full min-w-[850px] text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Fechamento 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Entradas noite
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Saídas noite
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Abertura 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Variação
              </th>
              <th class="py-2 font-medium">
                Leituras
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="linha in linhas"
              :key="linha.tanqueId"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ linha.tanque }}
              </td>
              <td class="py-3 pr-3">
                {{ linha.produto }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(linha.fechamento20) }} L
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.abertura20 == null ? '—' : `${litros(linha.entradas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.abertura20 == null ? '—' : `${litros(linha.saidas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.abertura20 == null ? 'Pendente' : `${litros(linha.abertura20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right font-semibold tabular-nums">
                {{ linha.variacao20 == null ? '—' : sinalLitros(linha.variacao20) }}
              </td>
              <td class="py-3">
                <div class="flex flex-col gap-1">
                  <NuxtLink
                    :to="`/operacao/cacl/${linha.caclFechamentoId}`"
                    class="text-primary hover:underline"
                  >Fechamento</NuxtLink>
                  <NuxtLink
                    v-if="linha.caclAberturaId"
                    :to="`/operacao/cacl/${linha.caclAberturaId}`"
                    class="text-primary hover:underline"
                  >Abertura</NuxtLink>
                  <span
                    v-else
                    class="text-muted"
                  >Aguardando abertura</span>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UAlert
      v-else-if="consultado && !linhas.length"
      color="neutral"
      variant="soft"
      title="Sem fechamento anterior"
      description="Não há CACL emitido para os tanques deste terminal no dia anterior à abertura selecionada."
    />
  </div>
</template>
