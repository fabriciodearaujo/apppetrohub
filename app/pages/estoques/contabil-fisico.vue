<script setup lang="ts">
import { dataHojeSaoPaulo, primeiroDiaMesSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { montarLinhasFiscais, type LinhaFiscal, type MovFiscal } from '~/utils/estoqueFiscal'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'
import { gerarPdfContabilFisico } from '~/utils/contabilFisicoPdf'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const dataIni = ref(primeiroDiaMesSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const empresaId = ref<string | undefined>(
  (route.query.empresa as string) || auth.usuario?.empresaId || undefined
)
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const produtoId = ref<string | undefined>()
const carregando = ref(false)
const baixandoPdf = ref(false)
const consultaPdf = ref<string | null>(null)
const saldoIniAmb = ref(0)
const saldoIniVinte = ref(0)
const linhas = ref<LinhaFiscal[]>([])
const apuracoes = ref<ApuracaoOperacao[]>([])
const devolucoes = ref<DevolucaoArmazenagem[]>([])
const fiscalOpen = ref(false)
const salvandoFiscal = ref(false)
const fiscalEdit = reactive({ movimentacaoId: '', volume20: '' })

type MovConsulta = MovFiscal & {
  ordem_id: string | null
  data_carga: string | null
  qtd_faturada_20: number | null
  ordens?: { n_controle: number | null } | null
}

type ApuracaoOperacao = {
  movimentacao_id: string
  data: string
  ordem: number | null
  certificado: number | null
  produto: string
  produto_id: string | null
  base: string
  placa: string
  nota: string
  contabil_20: number | null
  fisico_20: number | null
  diferenca: number | null
  historicoSemCertificado: boolean
}

type DevolucaoArmazenagem = {
  chave: string
  data: string
  ordem: number | null
  produto: string
  produto_id: string | null
  base: string
  cliente: string
  nota: string
  ambiente: number | null
  vinte: number | null
  residuo: number | null
  consolidado: boolean
}

type Resumo = {
  mes: string
  baseNome: string
  produto: string
  base: number
  diferenca: number
  pendentes: number
  quantidade: number
}

function percentual(diferenca: number, base: number) {
  return base > 0 ? `${(diferenca / base * 100).toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 })}%` : '—'
}

function resumir<T>(itens: T[], obter: (item: T) => { data: string, produto: string, baseNome: string, base: number | null, diferenca: number | null }): Resumo[] {
  const grupos = new Map<string, Resumo>()
  for (const item of itens) {
    const { data, produto, baseNome, base, diferenca } = obter(item)
    const mes = data.slice(0, 7)
    const chave = `${mes}|${baseNome}|${produto}`
    const grupo = grupos.get(chave) || { mes, baseNome, produto, base: 0, diferenca: 0, pendentes: 0, quantidade: 0 }
    grupo.quantidade++
    if (base == null || diferenca == null) grupo.pendentes++
    else {
      grupo.base += base
      grupo.diferenca += diferenca
    }
    grupos.set(chave, grupo)
  }
  return [...grupos.values()].sort((a, b) => b.mes.localeCompare(a.mes) || a.baseNome.localeCompare(b.baseNome) || a.produto.localeCompare(b.produto))
}

const resumoDescargas = computed(() => resumir(apuracoes.value, item => ({
  data: item.data, produto: item.produto, baseNome: item.base, base: item.fisico_20, diferenca: item.diferenca
})))
const resumoDevolucoes = computed(() => resumir(devolucoes.value, item => ({
  data: item.data, produto: item.produto, baseNome: item.base,
  base: item.consolidado ? item.ambiente : null,
  diferenca: item.consolidado ? item.residuo : null
})))

const { data: empresas } = await useAsyncData('cf-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('cf-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('cf-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const chaveFiltrosPdf = computed(() => JSON.stringify([dataIni.value, dataFim.value, empresaId.value, terminalId.value, produtoId.value]))
const podeExportarPdf = computed(() => !carregando.value && consultaPdf.value === chaveFiltrosPdf.value)
function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

const totais = computed(() => {
  const list = linhas.value
  return {
    entAmb: list.reduce((s, l) => s + l.entrada_amb, 0),
    saiAmb: list.reduce((s, l) => s + l.saida_amb, 0),
    ent20: list.reduce((s, l) => s + l.entrada_vinte, 0),
    sai20: list.reduce((s, l) => s + l.saida_vinte, 0),
    fimAmb: list.length ? list[list.length - 1]!.saldo_amb : saldoIniAmb.value,
    fim20: list.length ? list[list.length - 1]!.saldo_vinte : saldoIniVinte.value
  }
})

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
  if (item.historicoSemCertificado) return { label: 'Físico registrado; sem certificado digital', color: 'warning' as const }
  if (item.fisico_20 == null) return { label: 'Certificado pendente', color: 'neutral' as const }
  if (item.diferenca == null || item.diferenca === 0) return { label: 'Conferido', color: 'success' as const }
  return item.diferenca > 0
    ? { label: 'Sobra', color: 'success' as const }
    : { label: 'Perda', color: 'error' as const }
}

async function consultar() {
  if (!dataIni.value || !dataFim.value || dataIni.value > dataFim.value) {
    toast.add({ title: 'Informe um período válido.', color: 'warning' })
    return
  }
  consultaPdf.value = null
  carregando.value = true
  const chaveConsulta = chaveFiltrosPdf.value
  try {
    const movimentos: MovConsulta[] = []
    for (let pagina = 0; ; pagina++) {
      let q = client
        .from('movimentacoes')
        .select(`
        id, ordem_id, tipo_op, tipo_mov_orig, tipo_mov_dest,
        qtd_faturada_20,
        entrada_amb, entrada_vinte, saida_amb, saida_vinte,
        data_mov, data_carga, data_descarga, produto_id, cliente, nota_fiscal, placa,
        empresa_id, filial_id, filial_origem_id, filial_destino_id,
        terminal_orig_id, terminal_dest_id,
        produtos ( nome, nome_dois ),
        ordens ( n_controle )
      `)
        .lte('data_mov', `${dataFim.value}T23:59:59.999`)
        .order('data_mov', { ascending: true })
        .order('id', { ascending: true })
        .range(pagina * 1000, pagina * 1000 + 999)

      if (empresaId.value) q = q.eq('empresa_id', empresaId.value)
      if (produtoId.value) q = q.eq('produto_id', produtoId.value)

      const { data, error } = await q
      if (error) throw error
      movimentos.push(...(data || []) as unknown as MovConsulta[])
      if (!data || data.length < 1000) break
    }

    const movimentosEscopo = terminalId.value
      ? movimentos.filter(movimento => movimento.tipo_op === 'venda'
          ? movimento.terminal_orig_id === terminalId.value
          : movimento.tipo_op === 'compra'
            ? movimento.terminal_dest_id === terminalId.value
            : movimento.terminal_orig_id === terminalId.value || movimento.terminal_dest_id === terminalId.value)
      : movimentos
    const result = montarLinhasFiscais(movimentosEscopo, dataIni.value, dataFim.value)
    saldoIniAmb.value = result.saldoInicialAmb
    saldoIniVinte.value = result.saldoInicialVinte
    linhas.value = result.linhas

    const descargasPeriodo = movimentosEscopo.filter((movimento) => {
      const data = (movimento.data_descarga || movimento.data_mov).slice(0, 10)
      return movimento.tipo_op === 'compra' && data >= dataIni.value && data <= dataFim.value
    })
    const ids = descargasPeriodo.map(item => item.id)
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
    // Recebimentos importados em 09/11 já constam no livro físico, mas não
    // possuem certificado digital. Usa a mesma conciliação auditável do
    // relatório de sobras e perdas, sem lançar outra entrada no tanque.
    const historicos = new Map<string, number>()
    if (ids.length) {
      const { data: eventosHistoricos, error: historicosError } = await client.rpc('consultar_sobras_perdas', {
        p_data_inicial: dataIni.value,
        p_data_final: dataFim.value,
        p_terminal_ids: terminalId.value ? [terminalId.value] : null,
        p_produto_ids: produtoId.value ? [produtoId.value] : null,
        p_tipos: ['descarga'],
        p_status: ['historico_sem_certificado']
      })
      if (historicosError) throw historicosError
      for (const evento of eventosHistoricos || []) {
        if (evento.movimentacao_id && evento.movimentacao_base_litros != null) {
          historicos.set(evento.movimentacao_id, Number(evento.movimentacao_base_litros))
        }
      }
    }
    apuracoes.value = descargasPeriodo.map((movimento) => {
      const analise = analisePorMovimento.get(movimento.id)
      const historicoSemCertificado = !analise && historicos.has(movimento.id)
      const fisico = analise?.destino_20c ?? historicos.get(movimento.id) ?? null
      const contabil = movimento.qtd_faturada_20 == null ? null : Number(movimento.qtd_faturada_20)
      const fisicoNumero = fisico == null ? null : Number(fisico)
      return {
        movimentacao_id: movimento.id,
        data: (movimento.data_descarga || movimento.data_mov).slice(0, 10),
        ordem: movimento.ordens?.n_controle ?? null,
        certificado: analise?.numero_controle ?? null,
        produto: movimento.produtos?.nome_dois || movimento.produtos?.nome || '—',
        produto_id: movimento.produto_id,
        base: nomeTerminal(movimento.terminal_dest_id),
        placa: (movimento.placa || []).join(' / ') || '—',
        nota: movimento.nota_fiscal || '—',
        contabil_20: contabil,
        fisico_20: fisicoNumero,
        diferenca: contabil == null || fisicoNumero == null
          ? null
          : Number((fisicoNumero - contabil).toFixed(3)),
        historicoSemCertificado
      }
    }).sort((a, b) => b.data.localeCompare(a.data))

    const vendas = movimentosEscopo.filter((movimento) => {
      const data = (movimento.data_carga || movimento.data_mov).slice(0, 10)
      return movimento.tipo_op === 'venda' && data >= dataIni.value && data <= dataFim.value
    })
    const saidasTanque: Database['public']['Tables']['movimentacoes_tanque']['Row'][] = []
    for (let inicio = 0; inicio < vendas.length; inicio += 100) {
      const lote = vendas.slice(inicio, inicio + 100).map(item => item.id)
      for (let pagina = 0; ; pagina++) {
        const { data, error } = await client.from('movimentacoes_tanque')
          .select('*')
          .in('movimentacao_id', lote)
          .is('cacl_id', null)
          .gt('saida_amb', 0)
          .order('id')
          .range(pagina * 1000, pagina * 1000 + 999)
        if (error) throw error
        saidasTanque.push(...(data || []))
        if (!data || data.length < 1000) break
      }
    }
    const saidasPorMovimento = new Map<string, typeof saidasTanque>()
    for (const saida of saidasTanque) {
      if (!saida.movimentacao_id) continue
      const lista = saidasPorMovimento.get(saida.movimentacao_id) || []
      lista.push(saida)
      saidasPorMovimento.set(saida.movimentacao_id, lista)
    }
    const fechamentos: Database['public']['Tables']['fechamentos_conversao_saida']['Row'][] = []
    if (vendas.length) {
      for (let pagina = 0; ; pagina++) {
        const { data, error } = await client.from('fechamentos_conversao_saida')
          .select('*')
          .gte('data', dataIni.value)
          .lte('data', dataFim.value)
          .order('id')
          .range(pagina * 1000, pagina * 1000 + 999)
        if (error) throw error
        fechamentos.push(...(data || []))
        if (!data || data.length < 1000) break
      }
    }
    const grupos = new Map<string, { movimentos: MovConsulta[], saidas: typeof saidasTanque }>()
    for (const venda of vendas) {
      const chave = `${venda.ordem_id || venda.id}|${venda.produto_id || ''}`
      const grupo = grupos.get(chave) || { movimentos: [], saidas: [] }
      grupo.movimentos.push(venda)
      grupo.saidas.push(...(saidasPorMovimento.get(venda.id) || []))
      grupos.set(chave, grupo)
    }
    devolucoes.value = [...grupos.entries()].map(([chave, grupo]) => {
      const movimento = grupo.movimentos[0]!
      const consolidado = grupo.saidas.length > 0 && grupo.saidas.every(saida => fechamentos.some(fechamento =>
        fechamento.tanque_id === saida.tanque_id
        && saida.data_mov > fechamento.periodo_inicio
        && saida.data_mov <= fechamento.periodo_fim
      ))
      const ambiente = grupo.saidas.length
        ? grupo.saidas.reduce((soma, saida) => soma + Number(saida.saida_amb), 0)
        : null
      const vinte = grupo.saidas.length
        ? grupo.saidas.reduce((soma, saida) => soma + Number(saida.saida_vinte), 0)
        : null
      return {
        chave,
        data: (grupo.saidas[0]?.data_mov || movimento.data_carga || movimento.data_mov).slice(0, 10),
        ordem: movimento.ordens?.n_controle ?? null,
        produto: movimento.produtos?.nome_dois || movimento.produtos?.nome || '—',
        produto_id: movimento.produto_id,
        base: nomeTerminal(grupo.saidas[0]?.terminal_id || movimento.terminal_orig_id),
        cliente: movimento.cliente || '—',
        nota: [...new Set(grupo.movimentos.map(item => item.nota_fiscal).filter((nota): nota is string => Boolean(nota)))].join(', ') || '—',
        ambiente,
        vinte,
        residuo: ambiente == null || vinte == null ? null : Number((ambiente - vinte).toFixed(3)),
        consolidado
      }
    }).sort((a, b) => b.data.localeCompare(a.data) || (a.ordem || 0) - (b.ordem || 0))
    consultaPdf.value = chaveConsulta
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    linhas.value = []
    apuracoes.value = []
    devolucoes.value = []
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
    ['Data', 'Tipo', 'Produto', 'Cliente', 'NF', 'Entrada_20', 'Saida_20', 'Saldo_20'],
    [
      ['', 'saldo_anterior', '', '', '', '', '', saldoIniVinte.value],
      ...linhas.value.map(l => [
        l.data,
        l.tipo,
        l.produto,
        l.cliente,
        l.nota,
        l.entrada_vinte,
        l.saida_vinte,
        l.saldo_vinte
      ])
    ]
  )
}

function exportarResultados() {
  downloadCsv(
    stampFilename('sobras_perdas_operacoes'),
    ['Tipo', 'Data', 'Base', 'Ordem', 'Produto', 'Cliente', 'Referencia_litros', 'Apurado_20_litros', 'Diferenca_litros', 'Status'],
    [
      ...apuracoes.value.map(item => [
        'descarga', item.data, item.base, item.ordem, item.produto, item.placa,
        item.contabil_20, item.fisico_20, item.diferenca,
        item.historicoSemCertificado ? 'historico_sem_certificado' : item.diferenca == null ? 'pendente' : 'conciliada'
      ]),
      ...devolucoes.value.map(item => [
        'devolucao_armazenagem', item.data, item.base, item.ordem, item.produto, item.cliente,
        item.ambiente, item.vinte, item.residuo,
        item.consolidado ? 'consolidada' : 'provisoria'
      ])
    ]
  )
}

async function exportarPdf() {
  if (!import.meta.client || !podeExportarPdf.value) return
  baixandoPdf.value = true
  try {
    const respostaLogo = await fetch('/images/petroserra-logo.png')
    if (!respostaLogo.ok) throw new Error('Não foi possível carregar a logo do relatório.')
    const logo = new Uint8Array(await respostaLogo.arrayBuffer())
    const bytes = await gerarPdfContabilFisico({
      saldoInicial20: saldoIniVinte.value,
      linhas: [...linhas.value],
      descargas: [...apuracoes.value],
      devolucoes: [...devolucoes.value]
    }, {
      inicio: dataIni.value,
      fim: dataFim.value,
      empresa: empresaItems.value.find(item => item.value === empresaId.value)?.label || 'Todas',
      terminal: terminalItems.value.find(item => item.value === terminalId.value)?.label || 'Todas',
      produto: produtoItems.value.find(item => item.value === produtoId.value)?.label || 'Todos'
    }, new Date(), logo)
    const url = URL.createObjectURL(new Blob([new Uint8Array(bytes)], { type: 'application/pdf' }))
    const link = document.createElement('a')
    link.href = url
    link.download = `contabil-fisico-${dataIni.value}-${dataFim.value}.pdf`
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (error) {
    console.error('Falha ao exportar Contábil × físico', error)
    toast.add({ title: 'Não foi possível gerar o PDF. Tente novamente.', color: 'error' })
  } finally {
    baixandoPdf.value = false
  }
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
          Descargas e devolução de armazenagem por venda, com consolidação mensal por produto. O resultado físico do tanque fica no CACL.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <UButton
          variant="soft"
          color="primary"
          icon="i-lucide-file-text"
          :loading="baixandoPdf"
          :disabled="!podeExportarPdf"
          @click="exportarPdf"
        >
          Exportar PDF
        </UButton>
        <UButton
          to="/relatorios/sobras-perdas"
          variant="soft"
          color="neutral"
          icon="i-lucide-chart-column"
        >
          Visão consolidada
        </UButton>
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
          :disabled="!apuracoes.length && !devolucoes.length"
          @click="exportarResultados"
        >
          CSV resultados
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!linhas.length"
          @click="exportar"
        >
          CSV razão
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-6 items-end">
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
        <UFormField label="Base / terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="produtoId"
            :items="produtoItems"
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

    <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      <UCard>
        <p class="text-xs text-muted">
          Saldo inicial 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(saldoIniVinte) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Entradas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.ent20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.sai20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saldo final 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.fim20) }}
        </p>
      </UCard>
    </div>

    <UCard>
      <div class="mb-4 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 class="font-semibold">
            Sobras e perdas de descargas
          </h2>
          <p class="mt-1 text-sm text-muted">
            Volume recebido a 20 °C menos o volume fiscal informado na nota da descarga.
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
        v-if="resumoDescargas.length"
        class="mb-5 overflow-x-auto"
      >
        <h3 class="mb-2 font-medium">
          Resumo mensal das descargas
        </h3>
        <p class="mb-3 text-xs text-muted">
          Diferença = recebido a 20 °C − NF a 20 °C. Percentual = soma das diferenças ÷ soma do recebido a 20 °C, apenas das descargas conciliadas.
        </p>
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Mês
              </th><th class="py-2 pr-3 font-medium">
                Base
              </th><th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Recebido 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Sobra/perda
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Índice
              </th>
              <th class="py-2 text-right font-medium">
                Pendentes
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in resumoDescargas"
              :key="`${item.mes}-${item.baseNome}-${item.produto}`"
              class="border-b border-default/60"
            >
              <td class="py-2 pr-3">
                {{ item.mes.slice(5) }}/{{ item.mes.slice(0, 4) }}
              </td>
              <td class="py-2 pr-3">
                {{ item.baseNome }}
              </td>
              <td class="py-2 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.base) }} L
              </td>
              <td
                class="py-2 pr-3 text-right tabular-nums"
                :class="item.diferenca > 0 ? 'text-success' : item.diferenca < 0 ? 'text-error' : ''"
              >
                {{ litros(item.diferenca) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ percentual(item.diferenca, item.base) }}
              </td>
              <td class="py-2 text-right tabular-nums">
                {{ item.pendentes }}
              </td>
            </tr>
          </tbody>
        </table>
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
        Nenhuma descarga encontrada no período.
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
                <div
                  v-if="item.historicoSemCertificado"
                  class="text-xs text-muted"
                >
                  Livro físico
                </div>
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

    <UCard>
      <div class="mb-4">
        <h2 class="font-semibold">
          Devolução de armazenagem · vendas
        </h2>
        <p class="mt-1 text-sm text-muted">
          Resíduo operacional da planilha: litros carregados ambiente − saída convertida a 20 °C. Não é sobra física do tanque.
        </p>
      </div>
      <div
        v-if="resumoDevolucoes.length"
        class="mb-5 overflow-x-auto"
      >
        <h3 class="mb-2 font-medium">
          Resumo mensal por base e produto
        </h3>
        <p class="mb-3 text-xs text-muted">
          Índice = soma dos resíduos ÷ soma dos litros carregados ambiente. Apenas saídas consolidadas pelo CACL entram no resumo.
        </p>
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Mês
              </th><th class="py-2 pr-3 font-medium">
                Base
              </th><th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Carregado ambiente
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Resíduo
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Índice
              </th>
              <th class="py-2 text-right font-medium">
                Pendentes
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in resumoDevolucoes"
              :key="`${item.mes}-${item.baseNome}-${item.produto}`"
              class="border-b border-default/60"
            >
              <td class="py-2 pr-3">
                {{ item.mes.slice(5) }}/{{ item.mes.slice(0, 4) }}
              </td>
              <td class="py-2 pr-3">
                {{ item.baseNome }}
              </td>
              <td class="py-2 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.base) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ litros(item.diferenca) }} L
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                {{ percentual(item.diferenca, item.base) }}
              </td>
              <td class="py-2 text-right tabular-nums">
                {{ item.pendentes }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!devolucoes.length"
        class="text-sm text-muted"
      >
        Nenhuma venda encontrada no período.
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
                Ordem
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th><th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Carregado ambiente
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Saída 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Resíduo
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Índice
              </th>
              <th class="py-2 font-medium">
                Estado
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in devolucoes"
              :key="item.chave"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ item.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                #{{ item.ordem ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2.5 pr-3">
                {{ item.cliente }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ item.ambiente == null ? '—' : `${litros(item.ambiente)} L` }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ item.vinte == null ? '—' : `${litros(item.vinte)} L` }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums font-semibold">
                {{ item.residuo == null ? '—' : `${litros(item.residuo)} L` }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ item.residuo == null || item.ambiente == null ? '—' : percentual(item.residuo, item.ambiente) }}
              </td>
              <td class="py-2.5">
                <UBadge
                  :color="item.consolidado ? 'success' : 'warning'"
                  variant="subtle"
                >
                  {{ item.consolidado ? 'CACL emitido' : item.ambiente == null ? 'Certificado pendente' : 'Provisório' }}
                </UBadge>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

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
        Sem movimentações no período.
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
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Ent. 20
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Sai. 20
              </th>
              <th class="py-2 font-medium text-right">
                Saldo 20
              </th>
            </tr>
          </thead>
          <tbody>
            <tr class="border-b border-default/60 bg-elevated/40">
              <td
                colspan="5"
                class="py-2 pr-3 text-muted"
              >
                Saldo anterior
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 text-right tabular-nums font-medium">
                {{ litros(saldoIniVinte) }}
              </td>
            </tr>
            <tr
              v-for="l in linhas"
              :key="l.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ l.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="l.sentido === 'entrada' ? 'success' : l.sentido === 'saida' ? 'error' : 'neutral'"
                >
                  {{ l.tipo }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ l.produto }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.cliente }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.nota }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ l.entrada_vinte ? litros(l.entrada_vinte) : '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ l.saida_vinte ? litros(l.saida_vinte) : '—' }}
              </td>
              <td class="py-2.5 text-right tabular-nums font-medium">
                {{ litros(l.saldo_vinte) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="fiscalOpen"
      title="Volume fiscal a 20 °C"
      description="Informe o volume da descarga constante na nota fiscal. Esta alteração não modifica o certificado nem o estoque físico."
      :ui="{ content: 'sm:max-w-lg' }"
    >
      <template #body>
        <UFormField
          label="Volume fiscal da descarga a 20 °C (L)"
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
