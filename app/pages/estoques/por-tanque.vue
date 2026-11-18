<script setup lang="ts">
import { agoraSaoPauloInput, dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { hojeOperacional, intervaloDiaOperacional, montarExtratoDiario } from '~/utils/extratoTanque'
import { montarLinhasExtratoXlsx } from '~/utils/extratoTanqueExportacao'
import { mensagemDeErro } from '~/utils/erroApi'
import { coresCombustivel } from '~/utils/coresCombustiveis'

definePageMeta({ middleware: ['auth'] })

type Unidade = 'm3' | 'litros'
type Tanque = Database['public']['Tables']['tanques']['Row']
type MovimentoTanque = Database['public']['Tables']['movimentacoes_tanque']['Row']
type SaldoTanque = { inicial: number, final: number }
const TAMANHO_PAGINA = 1000

const route = useRoute()
const router = useRouter()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()
const baseId: string = auth.usuario?.terminalId ?? ''
if (!baseId) throw createError({ statusCode: 403, statusMessage: 'Selecione uma base para consultar o estoque.' })

const tanqueId = ref<string | undefined>(
  typeof route.query.tanque === 'string' ? route.query.tanque : undefined
)
const dataRef = ref(hojeOperacional())
const unidade = ref<Unidade>('m3')
const motionKey = ref(0)
const open = ref(false)
const salvando = ref(false)
const exportando = ref(false)
const tabRail = ref<HTMLElement | null>(null)
const movimentosSection = ref<HTMLElement | null>(null)

const form = reactive({
  descricao: '',
  tipo_mov: 'entrada',
  volume: '',
  data_mov: agoraSaoPauloInput()
})

const { data: produtos } = await useAsyncData('pt-produtos', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois')
    .order('nome')
  if (error) throw error
  return data
})

const { data: tanques, pending: pendingTanques, refresh: refreshTanques } = await useAsyncData(
  'pt-tanques',
  async () => {
    const { data, error } = await client
      .from('tanques')
      .select('*')
      .eq('terminal_id', baseId)
      .order('referencia')
    if (error) throw error
    return data as Tanque[]
  }
)

const { data: saldos, pending: pendingSaldos, refresh: refreshSaldos } = await useAsyncData(
  'pt-saldos-geral',
  async () => {
    const lista = tanques.value ?? []
    if (!lista.length) return {} as Record<string, SaldoTanque>

    const iniciais = await Promise.all(lista.map(async (tanque) => {
      const { data, error } = await client.rpc('fn_estoque_inicial_tanque', {
        p_tanque_id: tanque.id,
        p_data: dataRef.value,
        p_terminal_id: baseId
      })
      if (error) throw error
      return [tanque.id, Number(data || 0)] as const
    }))

    const ids = lista.map(tanque => tanque.id)
    const periodo = intervaloDiaOperacional(dataRef.value)
    const movimentosDia: Array<Pick<MovimentoTanque, 'tanque_id' | 'tipo_mov' | 'entrada_vinte' | 'saida_vinte'>> = []
    for (let inicio = 0; ; inicio += TAMANHO_PAGINA) {
      const { data, error } = await client
        .from('movimentacoes_tanque')
        .select('tanque_id, tipo_mov, entrada_vinte, saida_vinte')
        .eq('terminal_id', baseId)
        .in('tanque_id', ids)
        .gte('data_mov', periodo.inicio)
        .lt('data_mov', periodo.fim)
        .order('id')
        .range(inicio, inicio + TAMANHO_PAGINA - 1)
      if (error) throw error
      movimentosDia.push(...(data ?? []))
      if ((data?.length ?? 0) < TAMANHO_PAGINA) break
    }

    const deltas = new Map<string, number>()
    for (const movimento of movimentosDia) {
      if (movimento.tipo_mov === 'saldo_inicial') continue
      const atual = deltas.get(movimento.tanque_id) ?? 0
      deltas.set(
        movimento.tanque_id,
        atual + Number(movimento.entrada_vinte) - Number(movimento.saida_vinte)
      )
    }

    return Object.fromEntries(iniciais.map(([id, inicial]) => [
      id,
      { inicial, final: inicial + (deltas.get(id) ?? 0) }
    ])) as Record<string, SaldoTanque>
  },
  { watch: [dataRef, tanques] }
)

const { data: movimentos, pending: pendingMovimentos, refresh: refreshMovimentos } = await useAsyncData(
  'pt-movs',
  async () => {
    if (!tanqueId.value) return []
    const periodo = intervaloDiaOperacional(dataRef.value)
    const lista: MovimentoTanque[] = []
    for (let inicio = 0; ; inicio += TAMANHO_PAGINA) {
      const { data, error } = await client
        .from('movimentacoes_tanque')
        .select('*')
        .eq('terminal_id', baseId)
        .eq('tanque_id', tanqueId.value)
        .gte('data_mov', periodo.inicio)
        .lt('data_mov', periodo.fim)
        .order('data_mov')
        .order('created_at')
        .order('id')
        .range(inicio, inicio + TAMANHO_PAGINA - 1)
      if (error) throw error
      lista.push(...(data ?? []))
      if ((data?.length ?? 0) < TAMANHO_PAGINA) break
    }
    return lista
  },
  { watch: [tanqueId, dataRef] }
)

const { data: ordensOrigem } = await useAsyncData(
  'pt-movs-ordens-origem',
  async () => {
    const lista = movimentos.value ?? []
    const idsMovimentacao = [...new Set(lista.map(item => item.movimentacao_id).filter((id): id is string => !!id))]
    const idsAnalise = [...new Set(lista.map(item => item.analise_id).filter((id): id is string => !!id))]
    const ordens: Record<string, string> = {}

    for (let inicio = 0; inicio < idsMovimentacao.length; inicio += 200) {
      const { data, error } = await client.from('movimentacoes')
        .select('id, ordem_id')
        .in('id', idsMovimentacao.slice(inicio, inicio + 200))
      if (error) throw error
      for (const item of data ?? []) if (item.ordem_id) ordens[`mov:${item.id}`] = item.ordem_id
    }
    for (let inicio = 0; inicio < idsAnalise.length; inicio += 200) {
      const { data, error } = await client.from('ordens_analises')
        .select('id, ordem_id')
        .in('id', idsAnalise.slice(inicio, inicio + 200))
      if (error) throw error
      for (const item of data ?? []) if (item.ordem_id) ordens[`analise:${item.id}`] = item.ordem_id
    }
    return ordens
  },
  { watch: [movimentos] }
)

const tanque = computed(() => tanques.value?.find(item => item.id === tanqueId.value))
const saldoSelecionado = computed(() => tanqueId.value ? saldoDoTanque(tanqueId.value) : null)
const extrato = computed(() => montarExtratoDiario(saldoSelecionado.value?.inicial ?? 0, movimentos.value ?? []))
const implantacaoDia = computed(() => extrato.value.implantacoes.reduce(
  (total, movimento) => total + Number(movimento.entrada_vinte) - Number(movimento.saida_vinte), 0
))
const divergenciaExtrato = computed(() => {
  if (pendingSaldos.value || pendingMovimentos.value || !saldoSelecionado.value) return false
  return Math.abs(extrato.value.saldoFinal - saldoSelecionado.value.final) > 0.001
})
const carregandoGeral = computed(() => pendingTanques.value || pendingSaldos.value)

const totais = computed(() => (tanques.value ?? []).reduce((acc, item) => {
  const saldo = saldoDoTanque(item.id).final
  acc.estoque += saldo
  acc.capacidade += Number(item.capacidade) || 0
  acc.disponivel += Math.max(saldo, 0)
  return acc
}, { estoque: 0, capacidade: 0, disponivel: 0 }))

watch(() => route.query.tanque, (value) => {
  tanqueId.value = typeof value === 'string' ? value : undefined
})

watch(tanques, (lista) => {
  if (tanqueId.value && lista?.length && !lista.some(item => item.id === tanqueId.value)) {
    selecionarTanque()
  }
}, { immediate: true })

watch(saldos, () => {
  motionKey.value += 1
})

function nomeProduto(produtoId: string | null) {
  if (!produtoId) return 'Produto não informado'
  const produto = produtos.value?.find(item => item.id === produtoId)
  return produto?.nome_dois || produto?.nome || 'Produto não informado'
}

function saldoDoTanque(id: string): SaldoTanque {
  return saldos.value?.[id] ?? { inicial: 0, final: 0 }
}

function percentualOcupado(item: Tanque) {
  const capacidade = Number(item.capacidade) || 0
  if (!capacidade) return 0
  return Math.min(Math.max((saldoDoTanque(item.id).final / capacidade) * 100, 0), 100)
}

function estoqueDisponivel(item: Tanque) {
  return Math.max(saldoDoTanque(item.id).final, 0)
}

function espacoLivre(item: Tanque) {
  return Math.max(Number(item.capacidade || 0) - Math.max(saldoDoTanque(item.id).final, 0), 0)
}

function formatarVolume(valor: number | null | undefined, comUnidade = true) {
  const numero = Number(valor || 0)
  if (unidade.value === 'm3') {
    const formatado = new Intl.NumberFormat('pt-BR', {
      minimumFractionDigits: 1,
      maximumFractionDigits: 1
    }).format(numero / 1000)
    return comUnidade ? `${formatado} m³` : formatado
  }

  const formatado = new Intl.NumberFormat('pt-BR', {
    maximumFractionDigits: 0
  }).format(numero)
  return comUnidade ? `${formatado} L` : formatado
}

function litrosExtrato(valor: number | null | undefined) {
  return `${new Intl.NumberFormat('pt-BR', { maximumFractionDigits: 3 }).format(Number(valor || 0))} L`
}

function selecionarTanque(id?: string) {
  tanqueId.value = id
  const query = { ...route.query }
  if (id) query.tanque = id
  else delete query.tanque
  void router.replace({ query })
}

function rolarTanques(direcao: -1 | 1) {
  tabRail.value?.scrollBy({ left: direcao * 420, behavior: 'smooth' })
}

function verMovimentacoes() {
  movimentosSection.value?.scrollIntoView({ behavior: 'smooth', block: 'start' })
}

function alertaDoTanque(item: Tanque) {
  const saldo = saldoDoTanque(item.id).final
  const capacidade = Number(item.capacidade) || 0
  const lastro = Number(item.lastro) || 0
  if (saldo < 0) return { texto: 'Saldo negativo', color: 'error' as const }
  if (capacidade > 0 && saldo > capacidade) return { texto: 'Acima da capacidade', color: 'error' as const }
  if (lastro > 0 && saldo < lastro) return { texto: 'Abaixo do lastro', color: 'warning' as const }
  return null
}

function origemMovimentacao(movimento: MovimentoTanque) {
  if (movimento.tipo_mov === 'saldo_inicial') return 'Saldo inicial'
  if (movimento.analise_id) return 'Certificado'
  if (movimento.cacl_id) return 'CACL'
  if (movimento.bombeio_id) return 'Bombeio'
  if (movimento.movimentacao_id) return 'Ordem'
  return 'Avulsa'
}

function linkOrigem(movimento: MovimentoTanque) {
  if (movimento.cacl_id) return `/operacao/cacl/${movimento.cacl_id}`
  const ordemId = (movimento.analise_id && ordensOrigem.value?.[`analise:${movimento.analise_id}`])
    || (movimento.movimentacao_id && ordensOrigem.value?.[`mov:${movimento.movimentacao_id}`])
  if (ordemId) return `/circuito/ordem/${ordemId}`
  if (movimento.bombeio_id) return '/operacao/bombeios'
  return null
}

function idOrigem(movimento: MovimentoTanque) {
  const id = movimento.cacl_id || movimento.analise_id || movimento.bombeio_id || movimento.movimentacao_id
  return id ? `ID ${id.slice(0, 8)}` : null
}

function referenciaOrigem(movimento: MovimentoTanque) {
  return (movimento.analise_id && ordensOrigem.value?.[`analise:${movimento.analise_id}`])
    || (movimento.movimentacao_id && ordensOrigem.value?.[`mov:${movimento.movimentacao_id}`])
    || movimento.cacl_id
    || movimento.bombeio_id
    || movimento.analise_id
    || movimento.movimentacao_id
    || ''
}

async function exportarExtratoXlsx() {
  if (!import.meta.client || !tanque.value || !saldoSelecionado.value || pendingMovimentos.value || pendingSaldos.value) return
  if (divergenciaExtrato.value) {
    toast.add({ title: 'Extrato e posição do tanque divergentes. Confira os lançamentos antes de exportar.', color: 'warning' })
    return
  }

  exportando.value = true
  try {
    const XLSX = await import('xlsx')
    const dados = montarLinhasExtratoXlsx({
      base: auth.usuario?.terminalNome || baseId,
      tanque: tanque.value.referencia,
      produto: nomeProduto(tanque.value.produto_id),
      data: dataRef.value,
      saldoInicial: saldoSelecionado.value.inicial,
      saldoFinal: saldoSelecionado.value.final,
      implantacaoIncluida: implantacaoDia.value,
      linhas: extrato.value.linhas,
      origem: origemMovimentacao,
      referencia: referenciaOrigem
    })
    const planilha = XLSX.utils.aoa_to_sheet(dados.linhas)
    planilha['!cols'] = [
      { wch: 9 }, { wch: 55 }, { wch: 17 }, { wch: 38 },
      { wch: 20 }, { wch: 20 }, { wch: 20 }, { wch: 20 }, { wch: 20 }
    ]
    planilha['!merges'] = [{ s: { r: 0, c: 0 }, e: { r: 0, c: 8 } }]
    planilha['!autofilter'] = { ref: `A8:I${Math.max(8, dados.ultimaLinhaDados)}` }
    for (let indice = 0; indice < dados.linhas.length; indice++) {
      for (let coluna = 0; coluna < dados.linhas[indice]!.length; coluna++) {
        if (typeof dados.linhas[indice]![coluna] !== 'number') continue
        const celula = planilha[XLSX.utils.encode_cell({ r: indice, c: coluna })]
        if (celula) celula.z = coluna === 1 && indice === 5 ? '0' : '#,##0.000'
      }
    }
    const workbook = XLSX.utils.book_new()
    XLSX.utils.book_append_sheet(workbook, planilha, 'Extrato diário')
    const referencia = tanque.value.referencia.replace(/[^a-zA-Z0-9_-]+/g, '_')
    XLSX.writeFile(workbook, `extrato_tanque_${referencia}_${dataRef.value}.xlsx`, { compression: true })
    toast.add({ title: 'Extrato XLSX gerado', color: 'success' })
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Não foi possível exportar o extrato.'), color: 'error' })
  } finally {
    exportando.value = false
  }
}

function movimentacaoAvulsa(movimento: MovimentoTanque) {
  return movimento.tipo_mov !== 'saldo_inicial'
    && !movimento.analise_id
    && !movimento.cacl_id
    && !movimento.bombeio_id
    && !movimento.movimentacao_id
}

async function atualizarTudo() {
  await Promise.all([refreshTanques(), refreshSaldos(), refreshMovimentos()])
  toast.add({ title: 'Estoque atualizado', color: 'success' })
}

function abrirLancamento() {
  form.data_mov = `${dataRef.value}T${agoraSaoPauloInput().slice(11, 16)}`
  open.value = true
}

async function salvarMov() {
  if (!tanqueId.value || !tanque.value || tanque.value.terminal_id !== baseId) {
    toast.add({ title: 'Selecione um tanque.', color: 'warning' })
    return
  }
  const volume = Number(form.volume)
  if (!volume || volume <= 0) {
    toast.add({ title: 'Informe o volume em litros.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const entrada = form.tipo_mov === 'entrada' ? volume : 0
    const saida = form.tipo_mov === 'saida' ? volume : 0
    const { error } = await client.from('movimentacoes_tanque').insert({
      tanque_id: tanqueId.value,
      produto_id: tanque.value?.produto_id || null,
      terminal_id: baseId,
      descricao: form.descricao.trim() || 'Movimentação avulsa',
      tipo_mov: form.tipo_mov,
      data_mov: dataHoraSaoPauloParaUtc(form.data_mov),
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
    await Promise.all([refreshMovimentos(), refreshSaldos()])
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao salvar'), color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(id: string) {
  const confirmado = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir movimentação?',
    confirmLabel: 'Excluir'
  })
  if (!confirmado) return

  const { error } = await client.from('movimentacoes_tanque').delete().eq('id', id).eq('terminal_id', baseId)
  if (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao excluir movimentação'), color: 'error' })
    return
  }
  await Promise.all([refreshMovimentos(), refreshSaldos()])
}
</script>

<template>
  <div class="flex flex-col gap-5">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div class="flex items-start gap-3">
        <UButton
          to="/sessoes/operacao"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
          aria-label="Voltar"
        />
        <div>
          <h1 class="text-2xl font-semibold">
            Estoque por tanque
          </h1>
          <p class="mt-1 text-sm text-muted">
            Posição física calculada a 20 °C.
          </p>
        </div>
      </div>

      <div class="flex flex-wrap gap-2">
        <UButton
          to="/estoques/tanques"
          variant="soft"
          color="neutral"
          icon="i-lucide-settings-2"
        >
          Gerenciar tanques
        </UButton>
        <UButton
          icon="i-lucide-refresh-cw"
          variant="ghost"
          color="neutral"
          :loading="carregandoGeral"
          @click="atualizarTudo"
        >
          Atualizar
        </UButton>
      </div>
    </div>

    <UCard :ui="{ body: 'p-0 sm:p-0' }">
      <div class="flex items-stretch border-b border-default">
        <button
          type="button"
          class="hidden w-12 shrink-0 items-center justify-center text-primary transition hover:bg-elevated sm:flex"
          aria-label="Tanques anteriores"
          @click="rolarTanques(-1)"
        >
          <UIcon
            name="i-lucide-chevron-left"
            class="size-5"
          />
        </button>

        <div
          ref="tabRail"
          class="flex min-w-0 flex-1 snap-x gap-2 overflow-x-auto px-3 py-3 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
        >
          <button
            type="button"
            class="min-w-40 snap-start rounded-xl border px-5 py-4 text-left transition"
            :class="!tanqueId
              ? 'border-primary bg-primary text-white shadow-md shadow-primary/15'
              : 'border-default bg-elevated hover:border-primary/40 hover:bg-muted'"
            @click="selecionarTanque()"
          >
            <span class="block text-sm font-semibold">Visão geral</span>
            <span
              class="mt-1 block text-xs"
              :class="!tanqueId ? 'text-white/75' : 'text-muted'"
            >
              {{ tanques?.length || 0 }} tanques
            </span>
          </button>

          <button
            v-for="item in tanques || []"
            :key="item.id"
            type="button"
            class="min-w-40 snap-start rounded-xl border px-5 py-4 text-left transition"
            :class="tanqueId === item.id
              ? 'border-primary bg-primary text-white shadow-md shadow-primary/15'
              : 'border-default bg-elevated hover:border-primary/40 hover:bg-muted'"
            @click="selecionarTanque(item.id)"
          >
            <span class="block truncate text-sm font-semibold">{{ item.referencia }}</span>
            <span
              class="mt-1 block truncate text-xs"
              :class="tanqueId === item.id ? 'text-white/75' : 'text-muted'"
            >
              {{ nomeProduto(item.produto_id) }}
            </span>
          </button>
        </div>

        <button
          type="button"
          class="hidden w-12 shrink-0 items-center justify-center text-primary transition hover:bg-elevated sm:flex"
          aria-label="Próximos tanques"
          @click="rolarTanques(1)"
        >
          <UIcon
            name="i-lucide-chevron-right"
            class="size-5"
          />
        </button>
      </div>

      <div class="flex flex-wrap items-end justify-between gap-4 p-4 sm:px-5">
        <UFormField label="Data de referência">
          <UInput
            v-model="dataRef"
            type="date"
          />
        </UFormField>

        <div class="flex flex-wrap items-center gap-3">
          <UBadge
            color="success"
            variant="subtle"
            size="lg"
          >
            Saldo atual a 20 °C
          </UBadge>
          <div
            class="flex rounded-xl bg-muted p-1"
            aria-label="Unidade de volume"
          >
            <button
              type="button"
              class="min-w-20 rounded-lg px-4 py-2 text-sm font-medium transition"
              :class="unidade === 'm3' ? 'bg-primary text-white shadow-sm' : 'text-muted hover:text-highlighted'"
              @click="unidade = 'm3'"
            >
              m³
            </button>
            <button
              type="button"
              class="min-w-20 rounded-lg px-4 py-2 text-sm font-medium transition"
              :class="unidade === 'litros' ? 'bg-primary text-white shadow-sm' : 'text-muted hover:text-highlighted'"
              @click="unidade = 'litros'"
            >
              Litros
            </button>
          </div>
        </div>
      </div>
    </UCard>

    <div
      v-if="carregandoGeral"
      class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
    >
      <USkeleton
        v-for="index in 3"
        :key="index"
        class="h-96 rounded-xl"
      />
    </div>

    <template v-else-if="!tanqueId">
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <UCard>
          <p class="text-xs font-medium uppercase tracking-wide text-muted">
            Estoque total
          </p>
          <p class="mt-2 text-2xl font-semibold tabular-nums text-success">
            {{ formatarVolume(totais.estoque) }}
          </p>
        </UCard>
        <UCard>
          <p class="text-xs font-medium uppercase tracking-wide text-muted">
            Estoque disponível
          </p>
          <p class="mt-2 text-2xl font-semibold tabular-nums text-primary">
            {{ formatarVolume(totais.disponivel) }}
          </p>
        </UCard>
        <UCard>
          <p class="text-xs font-medium uppercase tracking-wide text-muted">
            Capacidade total
          </p>
          <p class="mt-2 text-2xl font-semibold tabular-nums">
            {{ formatarVolume(totais.capacidade) }}
          </p>
        </UCard>
      </div>

      <UCard>
        <div
          v-if="tanques?.length"
          class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4"
        >
          <button
            v-for="item in tanques"
            :key="item.id"
            type="button"
            class="group relative flex min-h-[390px] flex-col items-center rounded-2xl border border-default bg-elevated px-4 py-5 text-center transition hover:-translate-y-0.5 hover:border-primary/40 hover:shadow-lg hover:shadow-black/5"
            @click="selecionarTanque(item.id)"
          >
            <div class="flex w-full items-start justify-between gap-2 text-left">
              <div class="min-w-0">
                <p class="truncate font-semibold">
                  {{ item.referencia }}
                </p>
                <p class="truncate text-sm text-muted">
                  {{ nomeProduto(item.produto_id) }}
                </p>
              </div>
              <UBadge
                v-if="alertaDoTanque(item)"
                :color="alertaDoTanque(item)?.color"
                variant="subtle"
              >
                {{ alertaDoTanque(item)?.texto }}
              </UBadge>
            </div>

            <p class="mt-5 text-lg font-semibold tabular-nums text-success">
              {{ formatarVolume(saldoDoTanque(item.id).final) }}
            </p>
            <EstoqueTankGauge
              :referencia="item.referencia"
              :produto="nomeProduto(item.produto_id)"
              :capacidade="item.capacidade"
              :volume="saldoDoTanque(item.id).final"
              :lastro="item.lastro"
              :motion-key="motionKey"
            />
            <div class="mt-auto flex w-full items-center justify-between border-t border-default pt-3 text-sm">
              <span class="text-muted">Ocupação</span>
              <span class="font-semibold tabular-nums">{{ percentualOcupado(item).toFixed(0) }}%</span>
            </div>
          </button>
        </div>
        <div
          v-else
          class="py-12 text-center"
        >
          <UIcon
            name="i-lucide-cylinder"
            class="mx-auto size-10 text-dimmed"
          />
          <p class="mt-3 font-medium">
            Nenhum tanque cadastrado
          </p>
          <p class="mt-1 text-sm text-muted">
            Cadastre os tanques para visualizar o estoque.
          </p>
        </div>

        <div class="mt-5 flex flex-wrap justify-center gap-x-6 gap-y-2 border-t border-default pt-4 text-sm text-muted">
          <span class="flex items-center gap-2"><span class="size-3 rounded-sm bg-zinc-300 dark:bg-zinc-600" />Espaço livre</span>
          <span
            v-for="produto in ['Hidratado', 'Diesel S-10', 'Gasolina', 'Diesel S-500']"
            :key="produto"
            class="flex items-center gap-2"
          ><svg
            class="size-3"
            aria-hidden="true"
          ><rect
            width="12"
            height="12"
            rx="2"
            :fill="coresCombustivel(produto).cor"
          /></svg>{{ produto }}</span>
          <span class="flex items-center gap-2"><span class="size-3 rounded-sm bg-slate-400" />Outros produtos</span>
          <span class="flex items-center gap-2"><span class="size-3 rounded-sm bg-rose-500" />Lastro</span>
        </div>
      </UCard>
    </template>

    <template v-else-if="tanque && saldoSelecionado">
      <UCard>
        <div class="grid items-center gap-8 lg:grid-cols-[220px_minmax(260px,1fr)_minmax(280px,1fr)]">
          <div class="flex flex-col gap-3 text-sm text-muted lg:pl-5">
            <span class="flex items-center gap-2"><span class="size-3 rounded-sm bg-zinc-300 dark:bg-zinc-600" />Espaço livre</span>
            <span class="flex items-center gap-2"><svg
              class="size-3"
              aria-hidden="true"
            ><rect
              width="12"
              height="12"
              rx="2"
              :fill="coresCombustivel(nomeProduto(tanque.produto_id)).cor"
            /></svg>Estoque · {{ nomeProduto(tanque.produto_id) }}</span>
            <span class="flex items-center gap-2"><span class="size-3 rounded-sm bg-rose-500" />Lastro</span>
            <div class="mt-3 flex flex-wrap gap-2">
              <UBadge
                color="neutral"
                variant="subtle"
              >
                {{ tanque.status }}
              </UBadge>
              <UBadge
                v-if="alertaDoTanque(tanque)"
                :color="alertaDoTanque(tanque)?.color"
                variant="subtle"
              >
                {{ alertaDoTanque(tanque)?.texto }}
              </UBadge>
            </div>
          </div>

          <div class="flex flex-col items-center text-center">
            <p class="text-2xl font-semibold tabular-nums text-success">
              {{ formatarVolume(saldoSelecionado.final) }}
            </p>
            <p class="mt-1 text-sm text-muted">
              {{ nomeProduto(tanque.produto_id) }}
            </p>
            <EstoqueTankGauge
              :referencia="tanque.referencia"
              :produto="nomeProduto(tanque.produto_id)"
              :capacidade="tanque.capacidade"
              :volume="saldoSelecionado.final"
              :lastro="tanque.lastro"
              :motion-key="motionKey"
              size="large"
            />
            <p class="-mt-2 text-lg font-semibold tabular-nums">
              {{ percentualOcupado(tanque).toFixed(0) }}% ocupado
            </p>
          </div>

          <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-1 xl:grid-cols-2">
            <div class="rounded-xl border border-default bg-elevated p-4">
              <p class="text-sm text-muted">
                Estoque disponível
              </p>
              <p class="mt-1 text-xl font-semibold tabular-nums text-primary">
                {{ formatarVolume(estoqueDisponivel(tanque)) }}
              </p>
            </div>
            <div class="rounded-xl border border-default bg-elevated p-4">
              <p class="text-sm text-muted">
                Espaço livre
              </p>
              <p class="mt-1 text-xl font-semibold tabular-nums">
                {{ formatarVolume(espacoLivre(tanque)) }}
              </p>
            </div>
            <div class="rounded-xl border border-default bg-elevated p-4">
              <p class="text-sm text-muted">
                Capacidade
              </p>
              <p class="mt-1 text-xl font-semibold tabular-nums">
                {{ formatarVolume(tanque.capacidade) }}
              </p>
            </div>
            <div class="rounded-xl border border-default bg-elevated p-4">
              <p class="text-sm text-muted">
                Lastro
              </p>
              <p class="mt-1 text-xl font-semibold tabular-nums text-rose-500">
                {{ formatarVolume(tanque.lastro) }}
              </p>
            </div>
          </div>
        </div>

        <div class="mt-6 flex flex-wrap justify-center gap-2 border-t border-default pt-5">
          <UButton
            icon="i-lucide-history"
            @click="verMovimentacoes"
          >
            Ver movimentações do tanque
          </UButton>
          <UButton
            icon="i-lucide-plus"
            variant="soft"
            @click="abrirLancamento"
          >
            Lançar movimentação
          </UButton>
        </div>
      </UCard>

      <div ref="movimentosSection">
        <UCard>
          <template #header>
            <div class="flex flex-wrap items-center justify-between gap-3">
              <div>
                <h2 class="font-semibold">
                  Movimentações — {{ tanque.referencia }}
                </h2>
                <p class="mt-1 text-sm text-muted">
                  Entradas, saídas e saldo após cada lançamento na data selecionada. Este extrato mostra litros para preservar diferenças pequenas.
                </p>
              </div>
              <div class="flex items-center gap-2">
                <UBadge
                  color="neutral"
                  variant="subtle"
                >
                  Saldo inicial: {{ litrosExtrato(saldoSelecionado.inicial) }}
                </UBadge>
                <UBadge
                  v-if="extrato.implantacoes.length"
                  color="info"
                  variant="subtle"
                >
                  Implantação incluída na abertura: {{ litrosExtrato(implantacaoDia) }}
                </UBadge>
                <UButton
                  size="sm"
                  color="neutral"
                  variant="outline"
                  icon="i-lucide-file-spreadsheet"
                  :loading="exportando"
                  :disabled="pendingMovimentos || pendingSaldos || divergenciaExtrato"
                  @click="exportarExtratoXlsx"
                >
                  Baixar XLSX
                </UButton>
                <UButton
                  size="sm"
                  icon="i-lucide-plus"
                  @click="abrirLancamento"
                >
                  Lançar
                </UButton>
              </div>
            </div>
          </template>

          <UAlert
            v-if="divergenciaExtrato"
            class="mb-4"
            color="warning"
            icon="i-lucide-triangle-alert"
            title="Extrato e saldo final divergentes"
            :description="`O extrato soma ${litrosExtrato(extrato.saldoFinal)}, mas a posição do tanque mostra ${litrosExtrato(saldoSelecionado.final)}. Atualize e confira as movimentações antes de usar este saldo.`"
          />

          <div
            v-if="pendingMovimentos"
            class="py-8 text-center text-sm text-muted"
          >
            Carregando…
          </div>
          <div
            v-else
            class="overflow-x-auto"
          >
            <table class="w-full min-w-[1080px] text-sm">
              <thead>
                <tr class="text-left">
                  <th class="px-3 py-3 font-medium">
                    Hora
                  </th>
                  <th class="px-3 py-3 font-medium">
                    Descrição
                  </th>
                  <th class="px-3 py-3 text-right font-medium">
                    Entrada amb.
                  </th>
                  <th class="px-3 py-3 text-right font-medium">
                    Entrada 20 °C
                  </th>
                  <th class="px-3 py-3 text-right font-medium">
                    Saída amb.
                  </th>
                  <th class="px-3 py-3 text-right font-medium">
                    Saída 20 °C
                  </th>
                  <th class="px-3 py-3 text-right font-medium">
                    Saldo 20 °C
                  </th>
                  <th class="px-3 py-3 font-medium" />
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="movimento in extrato.linhas"
                  :key="movimento.id"
                  class="border-b border-default/60"
                >
                  <td class="whitespace-nowrap px-3 py-3 text-muted">
                    {{ new Date(movimento.data_mov).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) }}
                  </td>
                  <td class="px-3 py-3">
                    <div class="flex flex-wrap items-center gap-2">
                      <span>{{ movimento.descricao || movimento.tipo_mov || '—' }}</span>
                      <UBadge
                        size="xs"
                        variant="subtle"
                        :color="movimentacaoAvulsa(movimento) ? 'neutral' : 'info'"
                      >
                        {{ origemMovimentacao(movimento) }}
                      </UBadge>
                      <span
                        v-if="idOrigem(movimento)"
                        class="text-xs text-muted"
                        :title="movimento.cacl_id || movimento.analise_id || movimento.bombeio_id || movimento.movimentacao_id || ''"
                      >
                        {{ idOrigem(movimento) }}
                      </span>
                      <UButton
                        v-if="linkOrigem(movimento)"
                        :to="linkOrigem(movimento) || undefined"
                        size="xs"
                        variant="link"
                        icon="i-lucide-external-link"
                      >
                        {{ movimento.bombeio_id ? 'Ver bombeios' : 'Abrir origem' }}
                      </UButton>
                    </div>
                  </td>
                  <td class="px-3 py-3 text-right tabular-nums text-success">
                    {{ movimento.entrada_amb ? litrosExtrato(movimento.entrada_amb) : '—' }}
                  </td>
                  <td class="px-3 py-3 text-right tabular-nums text-success">
                    {{ movimento.entrada_vinte ? litrosExtrato(movimento.entrada_vinte) : '—' }}
                  </td>
                  <td class="px-3 py-3 text-right tabular-nums text-error">
                    {{ movimento.saida_amb ? litrosExtrato(movimento.saida_amb) : '—' }}
                  </td>
                  <td class="px-3 py-3 text-right tabular-nums text-error">
                    {{ movimento.saida_vinte ? litrosExtrato(movimento.saida_vinte) : '—' }}
                  </td>
                  <td class="px-3 py-3 text-right tabular-nums font-medium">
                    {{ litrosExtrato(movimento.saldoAposVinte) }}
                  </td>
                  <td class="px-3 py-3 text-right">
                    <UButton
                      v-if="movimentacaoAvulsa(movimento)"
                      size="sm"
                      variant="ghost"
                      color="error"
                      icon="i-lucide-trash-2"
                      aria-label="Excluir movimentação"
                      @click="remover(movimento.id)"
                    />
                    <UIcon
                      v-else
                      name="i-lucide-lock-keyhole"
                      class="size-4 text-muted"
                      :title="`Controlada por ${origemMovimentacao(movimento)}`"
                    />
                  </td>
                </tr>
              </tbody>
            </table>
            <div
              v-if="!extrato.linhas.length"
              class="py-10 text-center"
            >
              <UIcon
                name="i-lucide-inbox"
                class="mx-auto size-9 text-dimmed"
              />
              <p class="mt-3 font-medium">
                Sem movimentações nesta data
              </p>
              <p class="mt-1 text-sm text-muted">
                O saldo inicial permanece como saldo final.
              </p>
            </div>
          </div>

          <template #footer>
            <div class="flex items-center justify-between gap-3">
              <span class="text-sm text-muted">Saldo final a 20 °C</span>
              <strong class="text-lg tabular-nums text-primary">{{ litrosExtrato(saldoSelecionado.final) }}</strong>
            </div>
          </template>
        </UCard>
      </div>
    </template>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Movimentação avulsa"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <div class="rounded-xl border border-default bg-elevated p-3 text-sm">
            <span class="text-muted">Tanque:</span>
            <strong class="ml-1">{{ tanque?.referencia }}</strong>
          </div>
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
            label="Volume (L a 20 °C)"
            required
          >
            <LitrosInput
              v-model="form.volume"
              min="0"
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
