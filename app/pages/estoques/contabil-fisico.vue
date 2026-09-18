<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { normalizarMovFiscal, type MovFiscal } from '~/utils/estoqueFiscal'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const dataIni = ref(new Date().toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const empresaId = ref<string | undefined>(
  (route.query.empresa as string) || auth.usuario?.empresaId || undefined
)
const produtoOperacaoId = ref<string | undefined>()
const produtoFisicoId = ref<string | undefined>()
const carregando = ref(false)
const resumosFisicos = ref<ResumoFisico[]>([])
const apuracoes = ref<ApuracaoOperacao[]>([])
const fiscalOpen = ref(false)
const salvandoFiscal = ref(false)
const fiscalEdit = reactive({ movimentacaoId: '', volume20: '' })

type MovConsulta = MovFiscal & {
  ordem_id: string | null
  qtd_faturada_20: number | null
  ordens?: { n_controle: number | null } | null
}

type ApuracaoOperacao = {
  movimentacao_id: string
  data: string
  ordem: number | null
  certificado: number | null
  produto: string
  placa: string
  nota: string
  contabil_20: number | null
  fisico_20: number | null
  diferenca: number | null
}

type MovimentoFisicoConsulta = {
  id: string
  produto_id: string | null
  data_mov: string
  descricao: string | null
  tipo_mov: string | null
  cliente: string | null
  entrada_amb: number
  entrada_vinte: number
  saida_amb: number
  saida_vinte: number
  cacl_id: string | null
  bombeio_id: string | null
  analise_id: string | null
  produtos: { nome: string, nome_dois: string | null } | null
  tanques: { referencia: string } | null
}

type LinhaFisica = {
  id: string
  data: string
  tipo: string
  descricao: string
  tanque: string
  cliente: string
  entrada_20: number
  saida_20: number
  saldo_20: number
}

type ResumoFisico = {
  produto_id: string
  produto: string
  saldo_inicial_20: number
  entradas_20: number
  saidas_20: number
  saldo_final_20: number
  linhas: LinhaFisica[]
}

const { data: empresas } = await useAsyncData('cf-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('cf-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, ativo, permite_transferencia')
    .order('nome')
  if (error) throw error
  return data
})

const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const produtoFisicoItems = computed(() => (produtos.value ?? [])
  .filter(p => p.ativo && p.permite_transferencia)
  .map(p => ({ label: p.nome_dois || p.nome, value: p.id })))

const totaisApuracao = computed(() => {
  const diferencas = apuracoes.value
    .map(item => item.diferenca)
    .filter((valor): valor is number => valor != null)
  return {
    conciliadas: diferencas.length,
    pendentes: apuracoes.value.length - diferencas.length,
    sobras: diferencas.filter(valor => valor > 0).reduce((soma, valor) => soma + valor, 0),
    perdas: Math.abs(diferencas.filter(valor => valor < 0).reduce((soma, valor) => soma + valor, 0)),
    liquido: diferencas.reduce((soma, valor) => soma + valor, 0)
  }
})

function resultadoApuracao(item: ApuracaoOperacao) {
  if (item.contabil_20 == null) return { label: 'Volume fiscal pendente', color: 'warning' as const }
  if (item.fisico_20 == null) return { label: 'Certificado pendente', color: 'neutral' as const }
  if (item.diferenca == null || item.diferenca === 0) return { label: 'Conferido', color: 'success' as const }
  return item.diferenca > 0
    ? { label: 'Sobra', color: 'success' as const }
    : { label: 'Perda', color: 'error' as const }
}

function tipoMovimentoFisico(movimento: MovimentoFisicoConsulta) {
  if (movimento.cacl_id) return 'CACL'
  if (movimento.bombeio_id) return 'Bombeio'
  if (movimento.analise_id) return 'Certificado'
  return movimento.tipo_mov || 'Movimentação'
}

function montarResumosFisicos(movimentos: MovimentoFisicoConsulta[]) {
  const grupos = new Map<string, {
    produto_id: string
    produto: string
    saldo_inicial_20: number
    movimentos: MovimentoFisicoConsulta[]
  }>()

  for (const movimento of movimentos) {
    if (!movimento.produto_id) continue
    const grupo = grupos.get(movimento.produto_id) ?? {
      produto_id: movimento.produto_id,
      produto: movimento.produtos?.nome_dois || movimento.produtos?.nome || 'Produto sem nome',
      saldo_inicial_20: 0,
      movimentos: []
    }
    const data = movimento.data_mov.slice(0, 10)
    if (data < dataIni.value) {
      grupo.saldo_inicial_20 += Number(movimento.entrada_vinte) - Number(movimento.saida_vinte)
    } else if (data <= dataFim.value) {
      grupo.movimentos.push(movimento)
    }
    grupos.set(movimento.produto_id, grupo)
  }

  return [...grupos.values()].map((grupo) => {
    let saldo = grupo.saldo_inicial_20
    let entradas = 0
    let saidas = 0
    const linhas = grupo.movimentos
      .sort((a, b) => a.data_mov.localeCompare(b.data_mov) || a.id.localeCompare(b.id))
      .map((movimento): LinhaFisica => {
        const entrada = Number(movimento.entrada_vinte)
        const saida = Number(movimento.saida_vinte)
        entradas += entrada
        saidas += saida
        saldo += entrada - saida
        return {
          id: movimento.id,
          data: movimento.data_mov.slice(0, 10),
          tipo: tipoMovimentoFisico(movimento),
          descricao: movimento.descricao || '—',
          tanque: movimento.tanques?.referencia || '—',
          cliente: movimento.cliente || '—',
          entrada_20: entrada,
          saida_20: saida,
          saldo_20: saldo
        }
      })
    return {
      produto_id: grupo.produto_id,
      produto: grupo.produto,
      saldo_inicial_20: grupo.saldo_inicial_20,
      entradas_20: entradas,
      saidas_20: saidas,
      saldo_final_20: saldo,
      linhas
    }
  }).filter(grupo => grupo.linhas.length || grupo.saldo_inicial_20 !== 0)
    .sort((a, b) => a.produto.localeCompare(b.produto, 'pt-BR'))
}

async function consultar() {
  carregando.value = true
  try {
    let q = client
      .from('movimentacoes')
      .select(`
        id, ordem_id, tipo_op, tipo_mov_orig, tipo_mov_dest,
        qtd_faturada_20,
        entrada_amb, entrada_vinte, saida_amb, saida_vinte,
        data_mov, data_descarga, produto_id, cliente, nota_fiscal, placa,
        empresa_id, filial_id, filial_origem_id, filial_destino_id,
        terminal_orig_id, terminal_dest_id,
        produtos ( nome, nome_dois ),
        ordens ( n_controle )
      `)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: true })
      .limit(2000)

    if (empresaId.value) q = q.eq('empresa_id', empresaId.value)
    if (produtoOperacaoId.value) q = q.eq('produto_id', produtoOperacaoId.value)

    const { data, error } = await q
    if (error) throw error

    const movimentos = (data || []) as unknown as MovConsulta[]
    const movimentosPeriodo = movimentos.filter((movimento) => {
      const normalizado = normalizarMovFiscal(movimento)
      return normalizado && normalizado.data >= dataIni.value && normalizado.data <= dataFim.value
    })
    const ids = movimentosPeriodo.map(item => item.id)
    const analises: Array<{
      movimentacao_id: string | null
      numero_controle: number | null
      origem_20c: number | null
      destino_20c: number | null
    }> = []
    if (ids.length) {
      for (let inicio = 0; inicio < ids.length; inicio += 100) {
        const { data: certificados, error: certificadosError } = await client
          .from('ordens_analises')
          .select('movimentacao_id, numero_controle, origem_20c, destino_20c')
          .in('movimentacao_id', ids.slice(inicio, inicio + 100))
          .eq('status', 'concluida')
        if (certificadosError) throw certificadosError
        analises.push(...(certificados || []))
      }
    }
    const analisePorMovimento = new Map(
      analises.filter(item => item.movimentacao_id).map(item => [item.movimentacao_id!, item])
    )
    apuracoes.value = movimentosPeriodo.map((movimento) => {
      const normalizado = normalizarMovFiscal(movimento)!
      const analise = analisePorMovimento.get(movimento.id)
      const fisico = normalizado.sentido === 'entrada'
        ? analise?.destino_20c ?? null
        : analise?.origem_20c ?? null
      const contabil = movimento.qtd_faturada_20 == null ? null : Number(movimento.qtd_faturada_20)
      const fisicoNumero = fisico == null ? null : Number(fisico)
      return {
        movimentacao_id: movimento.id,
        data: normalizado.data,
        ordem: movimento.ordens?.n_controle ?? null,
        certificado: analise?.numero_controle ?? null,
        produto: movimento.produtos?.nome_dois || movimento.produtos?.nome || '—',
        placa: (movimento.placa || []).join(' / ') || '—',
        nota: movimento.nota_fiscal || '—',
        contabil_20: contabil,
        fisico_20: fisicoNumero,
        diferenca: contabil == null || fisicoNumero == null
          ? null
          : Number((fisicoNumero - contabil).toFixed(3))
      }
    }).sort((a, b) => b.data.localeCompare(a.data))

    let qFisico = client
      .from('movimentacoes_tanque')
      .select(`
        id, produto_id, data_mov, descricao, tipo_mov, cliente,
        entrada_amb, entrada_vinte, saida_amb, saida_vinte,
        cacl_id, bombeio_id, analise_id,
        produtos ( nome, nome_dois ),
        tanques ( referencia )
      `)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: true })
      .limit(5000)

    if (empresaId.value) qFisico = qFisico.eq('empresa_id', empresaId.value)
    if (produtoFisicoId.value) qFisico = qFisico.eq('produto_id', produtoFisicoId.value)

    const { data: movimentosFisicos, error: fisicoError } = await qFisico
    if (fisicoError) throw fisicoError
    resumosFisicos.value = montarResumosFisicos(
      (movimentosFisicos || []) as unknown as MovimentoFisicoConsulta[]
    )
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    resumosFisicos.value = []
    apuracoes.value = []
  } finally {
    carregando.value = false
  }
}

function abrirVolumeFiscal(item: ApuracaoOperacao) {
  fiscalEdit.movimentacaoId = item.movimentacao_id
  fiscalEdit.volume20 = item.contabil_20 == null ? '' : String(item.contabil_20)
  fiscalOpen.value = true
}

async function salvarVolumeFiscal() {
  const volume = Number(fiscalEdit.volume20)
  if (!Number.isFinite(volume) || volume <= 0) {
    toast.add({ title: 'Informe um volume fiscal a 20 °C maior que zero.', color: 'warning' })
    return
  }
  salvandoFiscal.value = true
  try {
    const { error } = await client.rpc('atualizar_volume_fiscal_20', {
      p_movimentacao_id: fiscalEdit.movimentacaoId,
      p_volume_20: volume
    })
    if (error) throw error
    toast.add({ title: 'Volume fiscal a 20 °C atualizado.', color: 'success' })
    fiscalOpen.value = false
    await consultar()
  } catch (error) {
    toast.add({
      title: error instanceof Error ? error.message : 'Não foi possível atualizar o volume fiscal.',
      color: 'error'
    })
  } finally {
    salvandoFiscal.value = false
  }
}

function exportar() {
  downloadCsv(
    stampFilename('contabil_fisico'),
    ['Produto', 'Data', 'Tipo', 'Tanque', 'Descrição', 'Cliente', 'Entrada_20', 'Saida_20', 'Saldo_20'],
    resumosFisicos.value.flatMap(grupo => [
      [grupo.produto, '', 'saldo_anterior', '', '', '', '', '', grupo.saldo_inicial_20],
      ...grupo.linhas.map(linha => [
        grupo.produto,
        linha.data,
        linha.tipo,
        linha.tanque,
        linha.descricao,
        linha.cliente,
        linha.entrada_20,
        linha.saida_20,
        linha.saldo_20
      ])
    ])
  )
}

onMounted(() => consultar())
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Contábil × físico
        </h1>
        <p class="text-sm text-muted mt-1">
          Confronto por operação e razão do estoque físico separado por produto.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/estoques"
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
          :disabled="!resumosFisicos.length"
          @click="exportar"
        >
          CSV
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2 xl:grid-cols-6 items-end">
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
        <UFormField label="Empresa">
          <USelect
            v-model="empresaId"
            :items="empresaItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto da operação">
          <USelect
            v-model="produtoOperacaoId"
            :items="produtoItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto físico">
          <USelect
            v-model="produtoFisicoId"
            :items="produtoFisicoItems"
            placeholder="Todos"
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

    <UCard>
      <div class="mb-4 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 class="font-semibold">
            Sobras e perdas por operação
          </h2>
          <p class="mt-1 text-sm text-muted">
            Volume físico apurado a 20 °C menos o volume fiscal/de origem a 20 °C.
          </p>
        </div>
        <UBadge
          color="neutral"
          variant="subtle"
        >
          {{ totaisApuracao.conciliadas }} conciliadas · {{ totaisApuracao.pendentes }} pendentes
        </UBadge>
      </div>

      <div class="mb-5 grid gap-3 sm:grid-cols-3">
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Sobras
          </p>
          <p class="text-lg font-semibold tabular-nums text-success">
            {{ litros(totaisApuracao.sobras) }} L
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Perdas
          </p>
          <p class="text-lg font-semibold tabular-nums text-error">
            {{ litros(totaisApuracao.perdas) }} L
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Resultado líquido
          </p>
          <p
            class="text-lg font-semibold tabular-nums"
            :class="totaisApuracao.liquido > 0 ? 'text-success' : totaisApuracao.liquido < 0 ? 'text-error' : ''"
          >
            {{ litros(totaisApuracao.liquido) }} L
          </p>
        </div>
      </div>

      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!apuracoes.length"
        class="text-sm text-muted"
      >
        Nenhuma operação encontrada no período.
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
                Ordem / certificado
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa / NF
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Contábil 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Físico 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Diferença
              </th>
              <th class="py-2 font-medium">
                Resultado
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in apuracoes"
              :key="item.movimentacao_id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ item.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3 whitespace-nowrap">
                #{{ item.ordem ?? '—' }} / #{{ item.certificado ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2.5 pr-3">
                <p>{{ item.placa }}</p>
                <p class="text-xs text-muted">
                  NF {{ item.nota }}
                </p>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                <UButton
                  v-if="item.contabil_20 == null"
                  size="xs"
                  variant="soft"
                  color="warning"
                  @click="abrirVolumeFiscal(item)"
                >
                  Informar
                </UButton>
                <button
                  v-else
                  type="button"
                  class="cursor-pointer underline decoration-dotted underline-offset-4"
                  title="Editar volume fiscal"
                  @click="abrirVolumeFiscal(item)"
                >
                  {{ litros(item.contabil_20) }} L
                </button>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ item.fisico_20 == null ? '—' : `${litros(item.fisico_20)} L` }}
              </td>
              <td
                class="py-2.5 pr-3 text-right font-semibold tabular-nums"
                :class="item.diferenca == null ? 'text-muted' : item.diferenca > 0 ? 'text-success' : item.diferenca < 0 ? 'text-error' : ''"
              >
                {{ item.diferenca == null ? '—' : `${litros(item.diferenca)} L` }}
              </td>
              <td class="py-2.5">
                <UBadge
                  :color="resultadoApuracao(item).color"
                  variant="subtle"
                >
                  {{ resultadoApuracao(item).label }}
                </UBadge>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <div class="flex flex-col gap-4">
      <div>
        <h2 class="text-lg font-semibold">
          Razão físico por produto
        </h2>
        <p class="mt-1 text-sm text-muted">
          Livro real dos tanques a 20 °C. Produtos compostos são apresentados pelos componentes físicos efetivamente movimentados.
        </p>
      </div>

      <UCard v-if="carregando">
        <p class="text-sm text-muted">
          Carregando…
        </p>
      </UCard>
      <UCard v-else-if="!resumosFisicos.length">
        <p class="text-sm text-muted">
          Sem movimentações físicas no período.
        </p>
      </UCard>
      <UCard
        v-for="grupo in resumosFisicos"
        v-else
        :key="grupo.produto_id"
      >
        <div class="mb-4 flex flex-wrap items-start justify-between gap-3">
          <div>
            <h3 class="font-semibold">
              {{ grupo.produto }}
            </h3>
            <p class="mt-1 text-xs text-muted">
              Saldo calculado somente com movimentações deste produto.
            </p>
          </div>
          <UBadge
            color="neutral"
            variant="subtle"
          >
            {{ grupo.linhas.length }} lançamento{{ grupo.linhas.length === 1 ? '' : 's' }}
          </UBadge>
        </div>

        <div class="mb-5 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <div class="rounded-lg border border-default p-3">
            <p class="text-xs text-muted">
              Abertura 20 °C
            </p>
            <p class="font-semibold tabular-nums">
              {{ litros(grupo.saldo_inicial_20) }} L
            </p>
          </div>
          <div class="rounded-lg border border-default p-3">
            <p class="text-xs text-muted">
              Entradas 20 °C
            </p>
            <p class="font-semibold tabular-nums text-success">
              {{ litros(grupo.entradas_20) }} L
            </p>
          </div>
          <div class="rounded-lg border border-default p-3">
            <p class="text-xs text-muted">
              Saídas 20 °C
            </p>
            <p class="font-semibold tabular-nums text-error">
              {{ litros(grupo.saidas_20) }} L
            </p>
          </div>
          <div class="rounded-lg border border-default p-3">
            <p class="text-xs text-muted">
              Fechamento 20 °C
            </p>
            <p class="font-semibold tabular-nums">
              {{ litros(grupo.saldo_final_20) }} L
            </p>
          </div>
        </div>

        <div class="overflow-x-auto">
          <table class="w-full text-sm">
            <thead>
              <tr class="border-b border-default text-left text-muted">
                <th class="py-2 pr-3 font-medium">
                  Data
                </th>
                <th class="py-2 pr-3 font-medium">
                  Origem
                </th>
                <th class="py-2 pr-3 font-medium">
                  Tanque
                </th>
                <th class="py-2 pr-3 font-medium">
                  Descrição
                </th>
                <th class="py-2 pr-3 text-right font-medium">
                  Entrada 20 °C
                </th>
                <th class="py-2 pr-3 text-right font-medium">
                  Saída 20 °C
                </th>
                <th class="py-2 text-right font-medium">
                  Saldo do produto
                </th>
              </tr>
            </thead>
            <tbody>
              <tr class="border-b border-default/60 bg-elevated/40">
                <td
                  colspan="6"
                  class="py-2 pr-3 text-muted"
                >
                  Saldo anterior de {{ grupo.produto }}
                </td>
                <td class="py-2 text-right font-medium tabular-nums">
                  {{ litros(grupo.saldo_inicial_20) }} L
                </td>
              </tr>
              <tr
                v-for="linha in grupo.linhas"
                :key="linha.id"
                class="border-b border-default/60"
              >
                <td class="py-2.5 pr-3">
                  {{ linha.data.split('-').reverse().join('/') }}
                </td>
                <td class="py-2.5 pr-3">
                  <UBadge
                    color="neutral"
                    variant="subtle"
                  >
                    {{ linha.tipo }}
                  </UBadge>
                </td>
                <td class="py-2.5 pr-3">
                  {{ linha.tanque }}
                </td>
                <td class="max-w-80 py-2.5 pr-3">
                  <p
                    class="truncate"
                    :title="linha.descricao"
                  >
                    {{ linha.descricao }}
                  </p>
                  <p
                    v-if="linha.cliente !== '—'"
                    class="text-xs text-muted"
                  >
                    {{ linha.cliente }}
                  </p>
                </td>
                <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                  {{ linha.entrada_20 ? `${litros(linha.entrada_20)} L` : '—' }}
                </td>
                <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                  {{ linha.saida_20 ? `${litros(linha.saida_20)} L` : '—' }}
                </td>
                <td class="py-2.5 text-right font-medium tabular-nums">
                  {{ litros(linha.saldo_20) }} L
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </UCard>
    </div>

    <UModal
      v-model:open="fiscalOpen"
      title="Volume fiscal a 20 °C"
      description="Informe o volume constante na nota fiscal. Esta alteração não modifica o certificado nem o estoque físico."
      :ui="{ content: 'sm:max-w-lg' }"
    >
      <template #body>
        <UFormField
          label="Volume fiscal/de origem a 20 °C (L)"
          required
        >
          <LitrosInput
            v-model="fiscalEdit.volume20"
            class="w-full"
          />
        </UFormField>
      </template>
      <template #footer>
        <div class="flex w-full justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="fiscalOpen = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvandoFiscal"
            @click="salvarVolumeFiscal"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
