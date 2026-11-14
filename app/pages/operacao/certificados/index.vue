<script setup lang="ts">
import { dataHojeSaoPaulo, dataHoraSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { volume20FromAmb } from '~/utils/conversao'
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'
import { mensagemDeErro } from '~/utils/erroApi'
import { numerosCompartimentos, numerosCompartimentosMovimentos } from '~/utils/movimentacaoCompartimentos'
import { lerDadosLaboratoriais } from '~/utils/medicaoCompartimentos'
import { validarParcelasRodas, type ParcelaRodas, type ConsultaRodas } from '~/utils/sobreRodas'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const route = useRoute()
const auth = useAuthStore()
const toast = useToast()
const buscandoMedicao = ref(false)
const calculandoConversao = ref(false)
const { lookupAlcool, lookupPetroleo } = useConversao()

type Analise = Database['public']['Tables']['ordens_analises']['Row']
type MedicaoLaboratorial = Database['public']['Tables']['temp_e_dens']['Row']
type ComponenteEstoqueForm = {
  composicao_id: string
  produto_id: string
  produto_nome: string
  percentual: number
  ordem: number
  tanque_id: string | undefined
}

const dataFiltro = ref(typeof route.query.data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(route.query.data)
  ? route.query.data
  : dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(typeof route.query.terminal === 'string'
  ? route.query.terminal
  : auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)
const cancelamentoOpen = ref(false)
const certificadoCancelamento = ref<Analise | null>(null)
const componentesEstoque = ref<ComponenteEstoqueForm[]>([])

const form = reactive({
  tipo_analise: 'origem',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  tanque_id: undefined as string | undefined,
  movimentacao_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  produto_nome: '',
  placa_cavalo: '',
  carreta1: '',
  carreta2: '',
  transportadora: '',
  motorista: '',
  notas_fiscais: '',
  temperatura_amostra: '',
  densidade_observada: '',
  temperatura_ct: '',
  densidade_20c: '',
  fator_correcao: '',
  medicao_laboratorio_id: null as string | null,
  medicao_data_hora: null as string | null,
  medicao_validade_ate: null as string | null,
  medicao_erro: null as string | null,
  origem_ambiente: '',
  origem_20c: '',
  destino_ambiente: '',
  destino_20c: '',
  valor_seta: ''
})

const parcelasRodas = ref<ParcelaRodas[]>([])
const recebimentoEfetivo = ref('')
const { data: configuracaoRodas } = await useAsyncData('certificado-config-rodas', async () => {
  if (!form.terminal_id) return null
  const { data, error } = await client.rpc('consultar_sobre_rodas', { p_terminal: form.terminal_id })
  if (error) throw error
  return data as unknown as ConsultaRodas
}, { watch: [() => form.terminal_id] })
const permiteRodas = computed(() => form.tipo_analise === 'destino' && configuracaoRodas.value?.posicoes.some(p => p.produto_id === form.produto_id))
const movimentosRodas = computed(() => {
  const mov = movsDisponiveis.value.find(m => m.id === form.movimentacao_id)
  return mov ? movimentosMesmoProduto(mov) : []
})
watch([() => form.movimentacao_id, () => form.tipo_analise, open], () => {
  parcelasRodas.value = []
  recebimentoEfetivo.value = ''
})

type AcaoSeta = 'retirar' | 'completar' | 'na_seta'

const volumeOrigemReferencia = computed(() => numOrNull(form.origem_ambiente))
const valorSeta = computed(() => numOrNull(form.valor_seta))
const acaoSeta = computed<AcaoSeta | null>(() => {
  if (valorSeta.value == null) return null
  if (valorSeta.value > 0) return 'retirar'
  if (valorSeta.value < 0) return 'completar'
  return 'na_seta'
})
const volumeAmbienteDescarga = computed(() => {
  if (volumeOrigemReferencia.value == null || valorSeta.value == null) return null
  return Number((volumeOrigemReferencia.value + valorSeta.value).toFixed(3))
})

function recalcularVolumeDescarga() {
  if (form.tipo_analise !== 'destino') return
  const volumeAmbiente = volumeAmbienteDescarga.value
  form.destino_ambiente = volumeAmbiente == null ? '' : String(volumeAmbiente)
  const fcv = numOrNull(form.fator_correcao)
  form.destino_20c = volumeAmbiente != null && fcv != null
    ? String(Math.round(volume20FromAmb(volumeAmbiente, fcv)))
    : ''
}

const { data: terminais } = await useAsyncData('op-cert-term', async () => {
  const { data, error } = await client
    .from('terminais')
    .select('id, nome, ativo, modo_produtos_compostos')
    .order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('op-cert-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, tabela_alcool, ativo')
    .order('nome')
  if (error) throw error
  return data
})

const { data: tanques } = await useAsyncData('op-cert-tanques', async () => {
  const { data, error } = await client
    .from('tanques')
    .select('id, referencia, produto_id, terminal_id, capacidade, status')
    .eq('status', 'Em operação')
    .order('referencia')
  if (error) throw error
  return data
})

const { data: movsPendentes, refresh: refreshMovs } = await useAsyncData(
  'op-cert-movs',
  async () => {
    let q = client
      .from('movimentacoes')
      .select('id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op, tipo_mov, tipo_mov_orig, tipo_mov_dest, produto_id, ordem_id, terminal_orig_id, terminal_dest_id, status_circuito_orig, status_circuito_dest, nota_fiscal, n_compartimento, compartimentos, motorista_id, transportadora_id')
      .or('status_circuito_orig.in.(1,2,3,4),status_circuito_dest.in.(1,2,3,4)')
      .order('data_mov', { ascending: false })
      .limit(200)

    if (terminalId.value) {
      q = q.or(`terminal_orig_id.eq.${terminalId.value},terminal_dest_id.eq.${terminalId.value}`)
    }

    const { data, error } = await q
    if (error) throw error
    const ordemIds = [...new Set((data ?? []).map(item => item.ordem_id).filter((id): id is string => Boolean(id)))]
    const { data: ordens, error: ordensError } = ordemIds.length
      ? await client.from('ordens').select('id, tipo, data_ordem').in('id', ordemIds)
      : { data: [], error: null }
    if (ordensError) throw ordensError
    const ordemPorId = new Map((ordens ?? []).map(ordem => [ordem.id, ordem]))
    return (data ?? []).map(movimento => ({
      ...movimento,
      ordem_tipo: movimento.ordem_id ? ordemPorId.get(movimento.ordem_id)?.tipo ?? null : null,
      ordem_data: movimento.ordem_id ? ordemPorId.get(movimento.ordem_id)?.data_ordem ?? null : null
    }))
  },
  { watch: [terminalId] }
)

const { data, pending, refresh } = await useAsyncData(
  'operacao-certificados',
  async () => {
    const ini = `${dataFiltro.value}T00:00:00`
    const fim = `${dataFiltro.value}T23:59:59.999`
    let q = client
      .from('ordens_analises')
      .select('*')
      .gte('data_criacao', ini)
      .lte('data_criacao', fim)
      .order('data_criacao', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    const analises = (data ?? []) as Analise[]
    const ordemIds = [...new Set(analises.map(analise => analise.ordem_id).filter((id): id is string => Boolean(id)))]
    const { data: movimentos, error: movimentosError } = ordemIds.length
      ? await client
          .from('movimentacoes')
          .select('id, ordem_id, produto_id, n_compartimento, compartimentos')
          .in('ordem_id', ordemIds)
      : { data: [], error: null }
    if (movimentosError) throw movimentosError
    return analises.map((analise) => {
      const movimentosAnalise = (movimentos ?? []).filter(movimento =>
        movimento.ordem_id === analise.ordem_id
        && (analise.produto_id
          ? movimento.produto_id === analise.produto_id
          : movimento.id === analise.movimentacao_id)
      )
      return {
        ...analise,
        compartimentos_numeros: analise.n_compartimento != null
          ? numerosCompartimentos(analise)
          : numerosCompartimentosMovimentos(movimentosAnalise)
      }
    })
  },
  { watch: [dataFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const tanqueItems = computed(() => (tanques.value ?? [])
  .filter(tanque => (!form.terminal_id || tanque.terminal_id === form.terminal_id)
    && (!form.produto_id || !tanque.produto_id || tanque.produto_id === form.produto_id))
  .map(tanque => ({
    label: `${tanque.referencia} · capacidade ${litros(tanque.capacidade)} L`,
    value: tanque.id
  })))
function tanqueItemsComponente(produtoId: string) {
  return (tanques.value ?? [])
    .filter(tanque => (!form.terminal_id || tanque.terminal_id === form.terminal_id)
      && tanque.produto_id === produtoId)
    .map(tanque => ({
      label: `${tanque.referencia} · capacidade ${litros(tanque.capacidade)} L`,
      value: tanque.id
    }))
}
function composicaoVigente(produtoId: string | null | undefined) {
  if (!produtoId) return null
  const hoje = dataHojeSaoPaulo()
  return composicoesEstoque.value?.composicoes.find(composicao =>
    composicao.produto_id === produtoId
    && composicao.ativo
    && composicao.vigencia_inicio <= hoje
    && (!composicao.vigencia_fim || composicao.vigencia_fim >= hoje)
  ) ?? null
}
function nomeProdutoComponente(produtoId: string) {
  const produto = composicoesEstoque.value?.produtos.find(item => item.id === produtoId)
  return produto?.nome_dois || produto?.nome || 'Componente'
}
function usaComponentesSeparados(terminal: string | null | undefined) {
  return terminais.value?.find(item => item.id === terminal)?.modo_produtos_compostos === 'componentes_separados'
}
function configurarComponentesEstoque(m: NonNullable<typeof movsPendentes.value>[number]) {
  const composicao = movimentoDestino(m) || !usaComponentesSeparados(form.terminal_id)
    ? null
    : composicaoVigente(m.produto_id)
  componentesEstoque.value = (composicao?.itens ?? []).map((item, indice) => {
    const opcoes = tanqueItemsComponente(item.componente_produto_id)
    return {
      composicao_id: composicao!.id,
      produto_id: item.componente_produto_id,
      produto_nome: nomeProdutoComponente(item.componente_produto_id),
      percentual: Number(item.percentual),
      ordem: item.ordem || indice + 1,
      tanque_id: opcoes.length === 1 ? opcoes[0]?.value : undefined
    }
  })
  form.tanque_id = componentesEstoque.value[0]?.tanque_id
}
function sincronizarTanquesComponentes() {
  for (const componente of componentesEstoque.value) {
    const opcoes = tanqueItemsComponente(componente.produto_id)
    if (!opcoes.some(item => item.value === componente.tanque_id)) {
      componente.tanque_id = opcoes.length === 1 ? opcoes[0]?.value : undefined
    }
  }
  form.tanque_id = componentesEstoque.value[0]?.tanque_id
}
function movimentoDestino(m: NonNullable<typeof movsPendentes.value>[number]) {
  return m.tipo_mov === 'entrada'
    || (m.tipo_mov_dest === 'entrada' && m.tipo_mov_orig !== 'saida')
}
function movimentoPendente(m: NonNullable<typeof movsPendentes.value>[number]) {
  const status = movimentoDestino(m) ? m.status_circuito_dest : m.status_circuito_orig
  return ['1', '2', '3', '4'].includes(String(status))
}
function analiseManualMovimento(m: NonNullable<typeof movsPendentes.value>[number]) {
  const tipoOrdem = String(m.ordem_tipo ?? '').trim().toLowerCase()
  const tipoMovimento = String(m.tipo_op ?? '').trim().toLowerCase()
  const tipo = tipoOrdem || tipoMovimento
  return tipo !== 'compra' && tipo !== 'venda'
}
function movimentoEmOperacao(m: NonNullable<typeof movsPendentes.value>[number]) {
  const status = movimentoDestino(m) ? m.status_circuito_dest : m.status_circuito_orig
  return String(status) === '3'
}
const movsDisponiveis = computed(() => (movsPendentes.value ?? []).filter(movimentoPendente))
function movimentosMesmoProduto(m: NonNullable<typeof movsPendentes.value>[number]) {
  return movsDisponiveis.value.filter(item =>
    item.ordem_id === m.ordem_id
    && item.produto_id === m.produto_id
  )
}
const movItems = computed(() =>
  [...new Map(movsDisponiveis.value.map((movimento) => {
    const chave = `${movimento.ordem_id || movimento.id}:${movimento.produto_id || movimento.id}`
    return [chave, movimento] as const
  })).values()].map((m) => {
    const movimentos = movimentosMesmoProduto(m)
    const placa = (m.placa || []).join('/') || 's/ placa'
    const vol = movimentos.reduce((total, movimento) => total + Number(
      movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0
    ), 0)
    const compartimentos = numerosCompartimentosMovimentos(movimentos).join(' e ')
    return {
      label: `Comp. ${compartimentos || '—'} · ${placa} · ${m.tipo_op} · ${litros(vol)} L`,
      value: m.id
    }
  })
)

async function carregarMedicaoFormulario(
  movimento: NonNullable<typeof movsPendentes.value>[number],
  avisar = false
) {
  if (!movimento.ordem_id) {
    form.medicao_erro = 'A movimentação não está vinculada a uma ordem.'
    return
  }

  buscandoMedicao.value = true
  form.medicao_erro = null
  try {
    const { data: medicoes, error } = await client.rpc('buscar_medicao_laboratorio', {
      p_ordem_id: movimento.ordem_id,
      p_movimentacao_id: movimento.id,
      p_tipo_analise: form.tipo_analise,
      p_momento: new Date().toISOString()
    })
    if (error) throw error

    const medicao = (medicoes?.[0] ?? null) as MedicaoLaboratorial | null
    if (!medicao) {
      form.medicao_laboratorio_id = null
      form.medicao_data_hora = null
      form.medicao_validade_ate = null
      form.temperatura_amostra = ''
      form.densidade_observada = ''
      form.temperatura_ct = ''
      form.densidade_20c = ''
      form.fator_correcao = ''
      form.medicao_erro = form.tipo_analise === 'destino'
        || numerosCompartimentosMovimentos(movimentosMesmoProduto(movimento)).length > 1
        ? 'Nenhuma medição por caminhão válida foi encontrada para estes compartimentos.'
        : 'Nenhuma medição horária válida foi encontrada para esta venda.'
      if (avisar) toast.add({ title: form.medicao_erro, color: 'warning' })
      return
    }

    form.medicao_laboratorio_id = medicao.id
    form.medicao_data_hora = medicao.data_hora_medicao
    form.medicao_validade_ate = medicao.validade_ate
    form.temperatura_amostra = String(medicao.temp_amostra)
    form.densidade_observada = String(medicao.densid_obs)
    form.temperatura_ct = String(medicao.temp_ct)
    const densidade20 = medicao.densidade_20c >= 10
      ? medicao.densidade_20c / 1000
      : medicao.densidade_20c
    form.densidade_20c = String(Number(densidade20.toFixed(4)))
    form.fator_correcao = String(medicao.fator_correcao)
    if (form.tipo_analise === 'destino') {
      recalcularVolumeDescarga()
    } else {
      const volumeOrigem = numOrNull(form.origem_ambiente)
      form.origem_20c = volumeOrigem == null
        ? ''
        : String(Math.round(volume20FromAmb(volumeOrigem, medicao.fator_correcao)))
    }
  } catch (error) {
    form.medicao_erro = mensagemDeErro(error, 'Não foi possível buscar a medição do laboratório.')
    if (avisar) toast.add({ title: form.medicao_erro, color: 'error' })
  } finally {
    buscandoMedicao.value = false
  }
}

function densidadeExibicao(valor: number | null | undefined) {
  if (valor == null) return ''
  const densidade = Number(valor) >= 10 ? Number(valor) / 1000 : Number(valor)
  return String(Number(densidade.toFixed(4)))
}

async function calcularConversaoFormulario(avisar = true) {
  const dados = lerDadosLaboratoriais({
    temp_amostra: form.temperatura_amostra,
    densid_obs: form.densidade_observada,
    temp_ct: form.temperatura_ct
  })
  if (!dados) {
    if (avisar) {
      toast.add({
        title: 'Informe temperatura da amostra, densidade observada e temperatura do CT.',
        color: 'warning'
      })
    }
    return false
  }
  const { temp_amostra: tempAmostra, densid_obs: densidade, temp_ct: tempCt } = dados

  calculandoConversao.value = true
  try {
    const produto = produtos.value?.find(item => item.id === form.produto_id)
    const conversao = produto?.tabela_alcool
      ? await lookupAlcool(tempAmostra, densidade, tempCt)
      : await lookupPetroleo(tempAmostra, densidade, tempCt)
    form.densidade_20c = densidadeExibicao(conversao.dens20)
    form.fator_correcao = String(conversao.fcv)
    if (form.tipo_analise === 'destino') {
      recalcularVolumeDescarga()
    } else {
      const volumeOrigem = numOrNull(form.origem_ambiente)
      form.origem_20c = volumeOrigem == null
        ? ''
        : String(Math.round(volume20FromAmb(volumeOrigem, conversao.fcv)))
    }
    if (avisar) {
      toast.add({ title: `Conversão calculada: FCV ${conversao.fcv}`, color: 'success' })
    }
    return true
  } catch (error) {
    if (avisar) {
      toast.add({ title: mensagemDeErro(error, 'Não foi possível calcular a conversão.'), color: 'error' })
    }
    return false
  } finally {
    calculandoConversao.value = false
  }
}

watch(() => form.movimentacao_id, async (id) => {
  const m = movsDisponiveis.value.find(x => x.id === id)
  if (!m) {
    form.origem_ambiente = ''
    form.valor_seta = ''
    form.placa_cavalo = ''
    form.carreta1 = ''
    form.carreta2 = ''
    form.transportadora = ''
    form.motorista = ''
    form.tanque_id = undefined
    componentesEstoque.value = []
    form.medicao_laboratorio_id = null
    form.medicao_data_hora = null
    form.medicao_validade_ate = null
    form.medicao_erro = null
    return
  }
  const destino = movimentoDestino(m)
  form.medicao_laboratorio_id = null
  form.medicao_data_hora = null
  form.medicao_validade_ate = null
  form.medicao_erro = null
  form.temperatura_amostra = ''
  form.densidade_observada = ''
  form.temperatura_ct = ''
  form.densidade_20c = ''
  form.fator_correcao = ''
  form.tipo_analise = destino ? 'destino' : 'origem'
  form.terminal_id = (destino ? m.terminal_dest_id : m.terminal_orig_id)
    || auth.usuario?.terminalId
    || terminalId.value
    || undefined
  form.valor_seta = ''
  form.produto_id = m.produto_id || undefined
  const p = produtos.value?.find(x => x.id === m.produto_id)
  form.produto_nome = p?.nome_dois || p?.nome || ''
  form.placa_cavalo = m.placa?.[0] || ''
  form.carreta1 = m.placa?.[1] || ''
  form.carreta2 = m.placa?.[2] || ''
  form.transportadora = ''
  form.motorista = ''
  const movimentos = movimentosMesmoProduto(m)
  form.notas_fiscais = [...new Set(movimentos.map(item => item.nota_fiscal).filter(Boolean))].join(' / ')
  const vol = movimentos.reduce((total, movimento) => total + Number(
    movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0
  ), 0)
  form.origem_ambiente = String(vol)
  if (form.tipo_analise === 'origem') {
    form.origem_20c = ''
  } else {
    recalcularVolumeDescarga()
  }
  configurarComponentesEstoque(m)
  if (!componentesEstoque.value.length) {
    const opcoesTanque = tanqueItems.value
    form.tanque_id = opcoesTanque.length === 1 ? opcoesTanque[0]?.value : undefined
  }

  const placaCavalo = m.placa?.[0]
  const { data: cavalo } = placaCavalo
    ? await client
        .from('veiculos')
        .select('id, transportadora_id')
        .eq('placa', placaCavalo)
        .maybeSingle()
    : { data: null }
  const { data: conjunto } = cavalo?.id
    ? await client
        .from('conjuntos')
        .select('motorista_id')
        .eq('cavalo_id', cavalo.id)
        .order('updated_at', { ascending: false })
        .limit(1)
        .maybeSingle()
    : { data: null }
  const motoristaId = m.motorista_id || conjunto?.motorista_id
  const transportadoraId = m.transportadora_id || cavalo?.transportadora_id
  const [motoristaResult, transportadoraResult] = await Promise.all([
    motoristaId
      ? client.from('motoristas').select('nome, nome_dois').eq('id', motoristaId).maybeSingle()
      : Promise.resolve({ data: null }),
    transportadoraId
      ? client.from('transportadoras').select('nome, nome_dois').eq('id', transportadoraId).maybeSingle()
      : Promise.resolve({ data: null })
  ])
  if (form.movimentacao_id !== id) return
  form.motorista = motoristaResult.data?.nome_dois || motoristaResult.data?.nome || ''
  form.transportadora = transportadoraResult.data?.nome_dois || transportadoraResult.data?.nome || ''
  if (analiseManualMovimento(m)) return
  await carregarMedicaoFormulario(m)
})

watch(
  () => [form.tipo_analise, form.origem_ambiente, form.valor_seta, form.fator_correcao],
  recalcularVolumeDescarga
)

watch(() => form.produto_id, (id) => {
  const p = produtos.value?.find(x => x.id === id)
  if (p) form.produto_nome = p.nome_dois || p.nome
  if (componentesEstoque.value.length) {
    sincronizarTanquesComponentes()
    return
  }
  const opcoes = tanqueItems.value
  if (!opcoes.some(item => item.value === form.tanque_id)) {
    form.tanque_id = opcoes.length === 1 ? opcoes[0]?.value : undefined
  }
})

watch([() => form.terminal_id, () => form.tipo_analise], () => {
  const movimento = movimentacaoSelecionada.value
  if (movimento) configurarComponentesEstoque(movimento)
  if (componentesEstoque.value.length) {
    sincronizarTanquesComponentes()
    return
  }
  const opcoes = tanqueItems.value
  if (!opcoes.some(item => item.value === form.tanque_id)) {
    form.tanque_id = opcoes.length === 1 ? opcoes[0]?.value : undefined
  }
})

const movimentacaoSelecionada = computed(() =>
  movsDisponiveis.value.find(item => item.id === form.movimentacao_id)
)
const analiseManual = computed(() => movimentacaoSelecionada.value
  ? analiseManualMovimento(movimentacaoSelecionada.value)
  : false)
const analiseManualEmOperacao = computed(() => movimentacaoSelecionada.value
  ? analiseManual.value && movimentoEmOperacao(movimentacaoSelecionada.value)
  : false)
const movimentacoesSelecionadas = computed(() => movimentacaoSelecionada.value
  ? movimentosMesmoProduto(movimentacaoSelecionada.value)
  : [])
const labelOrigemCompartimento = computed(() => {
  const numeros = numerosCompartimentosMovimentos(movimentacoesSelecionadas.value)
  const label = numeros.length > 1 ? 'Origem dos compartimentos' : 'Origem do compartimento'
  return `${label} ${numeros.join(' e ') || '—'} (L)`
})

const { data: composicoesEstoque } = await useAsyncData('op-cert-composicoes', async () => {
  const { data: composicoes, error: composicoesError } = await client
    .from('produto_composicoes')
    .select('*')
    .order('vigencia_inicio', { ascending: false })
  if (composicoesError) throw composicoesError

  const composicaoIds = (composicoes ?? []).map(item => item.id)
  const { data: itens, error: itensError } = composicaoIds.length
    ? await client
        .from('produto_composicao_itens')
        .select('*')
        .in('composicao_id', composicaoIds)
        .order('ordem')
    : { data: [], error: null }
  if (itensError) throw itensError

  const produtoIds = [...new Set((itens ?? []).map(item => item.componente_produto_id))]
  const { data: produtosComponentes, error: produtosError } = produtoIds.length
    ? await client
        .from('produtos')
        .select('id, nome, nome_dois')
        .in('id', produtoIds)
    : { data: [], error: null }
  if (produtosError) throw produtosError

  return {
    composicoes: (composicoes ?? []).map(composicao => ({
      ...composicao,
      itens: (itens ?? []).filter(item => item.composicao_id === composicao.id)
    })),
    produtos: produtosComponentes ?? []
  }
})

const prePreenchimentoAplicado = ref(false)
watch(
  movsPendentes,
  (movimentacoes) => {
    if (prePreenchimentoAplicado.value || !movimentacoes?.length) return
    const movimentacaoQuery = Array.isArray(route.query.movimentacao)
      ? route.query.movimentacao[0]
      : route.query.movimentacao
    const ordemQuery = Array.isArray(route.query.ordem)
      ? route.query.ordem[0]
      : route.query.ordem
    if (!movimentacaoQuery && !ordemQuery) return

    const disponiveis = movimentacoes.filter(movimentoPendente)
    const movimentacao = disponiveis.find(item => item.id === movimentacaoQuery)
      ?? disponiveis.find(item => item.ordem_id === ordemQuery)
    if (!movimentacao) return

    prePreenchimentoAplicado.value = true
    form.movimentacao_id = movimentosMesmoProduto(movimentacao)[0]?.id || movimentacao.id
    open.value = true
  },
  { immediate: true }
)

function novo() {
  componentesEstoque.value = []
  Object.assign(form, {
    tipo_analise: 'origem',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    tanque_id: undefined,
    movimentacao_id: undefined,
    produto_id: undefined,
    produto_nome: '',
    placa_cavalo: '',
    carreta1: '',
    carreta2: '',
    transportadora: '',
    motorista: '',
    notas_fiscais: '',
    temperatura_amostra: '',
    densidade_observada: '',
    temperatura_ct: '',
    densidade_20c: '',
    fator_correcao: '',
    medicao_laboratorio_id: null,
    medicao_data_hora: null,
    medicao_validade_ate: null,
    medicao_erro: null,
    origem_ambiente: '',
    origem_20c: '',
    destino_ambiente: '',
    destino_20c: '',
    valor_seta: ''
  })
  open.value = true
}

async function emitir() {
  if (parcelasRodas.value.length) {
    const erro = !permiteRodas.value ? 'Sobre rodas não habilitado.' : validarParcelasRodas(parcelasRodas.value, numOrNull(form.destino_ambiente) ?? 0)
    if (erro || !recebimentoEfetivo.value) {
      toast.add({ title: erro || 'Informe o horário efetivo do recebimento.', color: 'warning' })
      return
    }
  }
  if (!form.movimentacao_id) {
    toast.add({ title: 'Selecione uma movimentação da ordem.', color: 'warning' })
    return
  }
  const mov = movsDisponiveis.value.find(m => m.id === form.movimentacao_id)
  let dadosAnaliseManual: ReturnType<typeof lerDadosLaboratoriais> = null
  if (analiseManual.value) {
    if (!mov || !movimentoEmOperacao(mov)) {
      toast.add({ title: 'A análise só pode ser emitida quando a ordem estiver Em operação.', color: 'warning' })
      return
    }
    if (!await calcularConversaoFormulario(false)) {
      toast.add({
        title: 'Preencha temperatura da amostra, densidade observada e temperatura do CT.',
        color: 'warning'
      })
      return
    }
    dadosAnaliseManual = lerDadosLaboratoriais({
      temp_amostra: form.temperatura_amostra,
      densid_obs: form.densidade_observada,
      temp_ct: form.temperatura_ct
    })
  } else if (!form.medicao_laboratorio_id) {
    toast.add({ title: 'Aguarde uma medição oficial do laboratório antes de emitir.', color: 'warning' })
    return
  }
  if (!form.terminal_id || !form.produto_id) {
    toast.add({ title: 'Informe terminal e produto.', color: 'warning' })
    return
  }
  if (form.tipo_analise === 'destino') {
    if (volumeOrigemReferencia.value == null || volumeOrigemReferencia.value <= 0) {
      toast.add({ title: 'A movimentação não possui quantidade de origem para este compartimento.', color: 'warning' })
      return
    }
    if (valorSeta.value == null) {
      toast.add({ title: 'Informe o valor da seta. Use 0 quando estiver exatamente na seta.', color: 'warning' })
      return
    }
    if (volumeAmbienteDescarga.value == null || volumeAmbienteDescarga.value <= 0) {
      toast.add({ title: 'O volume ambiente calculado deve ser maior que zero.', color: 'warning' })
      return
    }
    if ((numOrNull(form.fator_correcao) ?? 0) <= 0 || numOrNull(form.destino_20c) == null) {
      toast.add({ title: 'Busque ou informe um FCV válido para calcular o volume a 20 °C.', color: 'warning' })
      return
    }
  }
  const componenteSemTanque = componentesEstoque.value.find(item => !item.tanque_id)
  if (componenteSemTanque) {
    toast.add({ title: `Selecione o tanque de ${componenteSemTanque.produto_nome}.`, color: 'warning' })
    return
  }
  if (!componentesEstoque.value.length && !form.tanque_id) {
    toast.add({ title: `Selecione o tanque de ${form.tipo_analise === 'destino' ? 'destino' : 'origem'}.`, color: 'warning' })
    return
  }
  const componentesPayload = componentesEstoque.value.map(componente => ({
    composicao_id: componente.composicao_id,
    produto_id: componente.produto_id,
    percentual: componente.percentual,
    ordem: componente.ordem,
    tanque_id: componente.tanque_id
  }))
  const tanqueCertificado = componentesPayload[0]?.tanque_id || form.tanque_id
  salvando.value = true
  try {
    const movimentos = mov ? movimentosMesmoProduto(mov) : []
    if (mov) {
      let existenteQuery = client
        .from('ordens_analises')
        .select('id')
        .eq('ordem_id', mov.ordem_id || '')
        .neq('status', 'cancelada')
        .limit(1)
      existenteQuery = mov.produto_id
        ? existenteQuery.eq('produto_id', mov.produto_id)
        : existenteQuery.in('movimentacao_id', movimentos.map(item => item.id))
      const { data: certificadosExistentes, error: existenteError } = await existenteQuery
      if (existenteError) throw existenteError
      if (certificadosExistentes?.length) {
        toast.add({ title: 'Este produto já possui certificado emitido nesta ordem.', color: 'warning' })
        return
      }
    }
    const agora = new Date()
    const { data: row, error } = await client
      .from('ordens_analises')
      .insert({
        tipo_analise: form.tipo_analise,
        status: 'concluida',
        terminal_id: form.terminal_id,
        movimentacao_id: mov?.id || null,
        ordem_id: mov?.ordem_id || null,
        n_compartimento: movimentos.length === 1 ? (mov?.n_compartimento ?? null) : null,
        usuario_id: auth.usuario?.id || null,
        produto_id: form.produto_id,
        produto_nome: form.produto_nome || null,
        transportadora: form.transportadora.trim() || null,
        motorista: form.motorista.trim() || null,
        notas_fiscais: form.notas_fiscais.trim() || null,
        placa_cavalo: form.placa_cavalo.trim() || null,
        carreta1: form.carreta1.trim() || null,
        carreta2: form.carreta2.trim() || null,
        medicao_laboratorio_id: form.medicao_laboratorio_id,
        temperatura_amostra: dadosAnaliseManual?.temp_amostra ?? numOrNull(form.temperatura_amostra),
        densidade_observada: dadosAnaliseManual?.densid_obs ?? numOrNull(form.densidade_observada),
        temperatura_ct: dadosAnaliseManual?.temp_ct ?? numOrNull(form.temperatura_ct),
        densidade_20c: numOrNull(form.densidade_20c),
        fator_correcao: numOrNull(form.fator_correcao),
        origem_ambiente: numOrNull(form.origem_ambiente),
        origem_20c: numOrNull(form.origem_20c),
        destino_ambiente: numOrNull(form.destino_ambiente),
        destino_20c: numOrNull(form.destino_20c),
        capacidade_aferida: null,
        valor_seta: form.tipo_analise === 'destino' ? valorSeta.value : null,
        acao_seta: form.tipo_analise === 'destino' ? acaoSeta.value : null,
        analise_concluida: true,
        data_analise: dataHojeSaoPaulo(agora),
        hora_analise: dataHoraSaoPaulo(agora.toISOString()).slice(11, 19),
        tipo_operacao: mov?.tipo_op || null,
        tanque_id: tanqueCertificado,
        recebimento_rodas: parcelasRodas.value,
        recebimento_efetivo: parcelasRodas.value.length ? new Date(`${recebimentoEfetivo.value}:00-03:00`).toISOString() : null,
        componentes_estoque: componentesPayload
      })
      .select('id, numero_controle')
      .single()

    if (error) throw error

    toast.add({ title: `Certificado #${row.numero_controle ?? ''} emitido`, color: 'success' })
    open.value = false
    await Promise.all([refresh(), refreshMovs()])
    await navigateTo({
      path: '/circuito/visao-geral',
      query: mov?.ordem_data ? { data: mov.ordem_data } : {}
    })
  } catch (e) {
    toast.add({ title: mensagemDeErro(e, 'Erro ao emitir'), color: 'error' })
  } finally {
    salvando.value = false
  }
}

function solicitarCancelamento(a: Analise) {
  certificadoCancelamento.value = a
  cancelamentoOpen.value = true
}

async function aoCancelarCertificado() {
  certificadoCancelamento.value = null
  await Promise.all([refresh(), refreshMovs()])
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Ordens / Análises
        </h1>
        <p class="text-sm text-muted mt-1">
          Certificados de apuração origem e destino.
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
          :to="{ path: '/operacao/certificados/em-lote', query: { data: dataFiltro, terminal: terminalId, origem: 'certificados' } }"
          variant="soft"
          icon="i-lucide-files"
        >
          Emitir vendas em lote
        </UButton>
        <UButton
          icon="i-lucide-file-check"
          @click="novo"
        >
          Emitir certificado
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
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
            value-key="value"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UAlert
      color="info"
      title="A lista abaixo mostra certificados já emitidos"
      description="Para selecionar várias vendas pendentes e emitir seus certificados, use “Emitir vendas em lote” acima."
    />

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum certificado neste dia.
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
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 pr-3 font-medium">
                Comp.
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens. 20°C
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Vol. amb.
              </th>
              <th class="py-2 pr-3 font-medium">
                Seta
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="a in data"
              :key="a.id"
              class="border-b border-default/60"
              :class="a.status === 'cancelada' ? 'opacity-65' : ''"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ a.numero_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="a.tipo_analise === 'origem' ? 'info' : 'success'"
                >
                  {{ a.tipo_analise }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="a.status === 'cancelada' ? 'error' : 'success'"
                >
                  {{ a.status === 'cancelada' ? 'Cancelado' : 'Emitido' }}
                </UBadge>
                <p
                  v-if="a.status === 'cancelada' && a.motivo_cancelamento"
                  class="mt-1 max-w-52 text-xs text-muted"
                >
                  {{ a.motivo_cancelamento }}
                </p>
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.compartimentos_numeros.join(' e ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ [a.placa_cavalo, a.carreta1, a.carreta2].filter(Boolean).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ a.produto_nome || '—' }}
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.densidade_20c ?? '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(a.tipo_analise === 'destino' ? (a.destino_ambiente ?? 0) : (a.origem_ambiente ?? 0)) }}
              </td>
              <td class="py-2.5 pr-3">
                <div
                  v-if="a.tipo_analise === 'destino' && a.valor_seta != null"
                  class="flex items-center gap-2"
                >
                  <span class="tabular-nums">
                    {{ a.valor_seta > 0 ? '+' : '' }}{{ litros(a.valor_seta) }} L
                  </span>
                  <UBadge
                    size="xs"
                    variant="subtle"
                    :color="a.acao_seta === 'retirar' ? 'warning' : a.acao_seta === 'completar' ? 'info' : 'success'"
                  >
                    {{ a.acao_seta === 'retirar' ? 'Retirar' : a.acao_seta === 'completar' ? 'Completar' : 'Na seta' }}
                  </UBadge>
                </div>
                <span v-else>—</span>
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  v-if="a.status !== 'cancelada'"
                  size="xs"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-ban"
                  @click="solicitarCancelamento(a)"
                >
                  Cancelar
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      fullscreen
      :title="analiseManual ? 'Emitir análise' : 'Emitir certificado'"
      :description="analiseManual
        ? 'Informe os dados medidos na transferência e confira os volumes.'
        : 'Confira a movimentação, a análise oficial e os volumes antes da emissão.'"
    >
      <template #body>
        <div class="mx-auto flex w-full max-w-7xl flex-col gap-5 px-1 pb-2">
          <div class="flex items-center gap-2 border-b border-default pb-2">
            <UIcon
              name="i-lucide-truck"
              class="size-5 text-primary"
            />
            <h3 class="font-semibold">
              Dados da operação
            </h3>
          </div>
          <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <UFormField label="Tipo">
              <USelect
                v-model="form.tipo_analise"
                :items="[
                  { label: 'Origem (saída)', value: 'origem' },
                  { label: 'Destino (entrada)', value: 'destino' }
                ]"
                :disabled="Boolean(movimentacaoSelecionada)"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Terminal"
              required
            >
              <USelect
                v-model="form.terminal_id"
                :items="terminalItems"
                value-key="value"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Movimentação"
              class="sm:col-span-2"
            >
              <UInputMenu
                v-model="form.movimentacao_id"
                :items="movItems"
                value-key="value"
                placeholder="Selecione uma ordem em operação"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Produto"
              required
            >
              <USelect
                v-model="form.produto_id"
                :items="produtoItems"
                value-key="value"
                :disabled="Boolean(movimentacaoSelecionada)"
                class="w-full"
              />
            </UFormField>
            <UFormField
              v-if="!componentesEstoque.length"
              :label="`Tanque de ${form.tipo_analise === 'destino' ? 'destino' : 'origem'}`"
              required
              :hint="form.tipo_analise === 'destino' ? 'Tanque que recebeu o produto' : 'Tanque que forneceu o produto'"
            >
              <USelect
                v-model="form.tanque_id"
                :items="tanqueItems"
                value-key="value"
                placeholder="Selecione pela referência"
                class="w-full"
              />
            </UFormField>
            <UFormField label="NF">
              <UInput
                v-model="form.notas_fiscais"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Placa cavalo">
              <UInput
                v-model="form.placa_cavalo"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Carreta 1">
              <UInput
                v-model="form.carreta1"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Transportadora">
              <UInput
                v-model="form.transportadora"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Motorista">
              <UInput
                v-model="form.motorista"
                class="w-full"
              />
            </UFormField>
          </div>

          <div
            v-if="componentesEstoque.length"
            class="rounded-lg border border-primary/30 bg-primary/5 p-4"
          >
            <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 class="text-sm font-semibold">
                  Tanques dos componentes
                </h3>
                <p class="mt-1 text-xs text-muted">
                  A saída será decomposta conforme a composição vigente do produto.
                </p>
              </div>
              <UBadge
                color="primary"
                variant="subtle"
              >
                Produto composto
              </UBadge>
            </div>
            <div class="grid gap-3 lg:grid-cols-2">
              <div
                v-for="componente in componentesEstoque"
                :key="componente.produto_id"
                class="rounded-lg border border-default bg-default/40 p-3"
              >
                <p class="mb-2 text-sm font-medium">
                  {{ componente.produto_nome }} · {{ componente.percentual.toLocaleString('pt-BR') }}%
                </p>
                <UFormField
                  label="Tanque de origem"
                  required
                >
                  <USelect
                    v-model="componente.tanque_id"
                    :items="tanqueItemsComponente(componente.produto_id)"
                    value-key="value"
                    placeholder="Selecione pela referência"
                    class="w-full"
                  />
                </UFormField>
                <p
                  v-if="!tanqueItemsComponente(componente.produto_id).length"
                  class="mt-2 text-xs text-error"
                >
                  Nenhum tanque em operação deste componente foi encontrado no terminal.
                </p>
              </div>
            </div>
          </div>

          <div class="rounded-lg border border-default bg-elevated/40 p-4">
            <div class="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div class="flex items-center gap-2">
                  <h3 class="text-sm font-semibold">
                    {{ analiseManual ? 'Análise da transferência / outro' : 'Análise oficial do laboratório' }}
                  </h3>
                  <UBadge
                    v-if="analiseManual"
                    color="primary"
                    variant="subtle"
                  >
                    Informada nesta ordem
                  </UBadge>
                  <UBadge
                    v-else-if="form.medicao_laboratorio_id"
                    color="success"
                    variant="subtle"
                  >
                    Vinculada
                  </UBadge>
                </div>
                <p class="mt-1 text-xs text-muted">
                  {{ analiseManual
                    ? 'Informe a temperatura da amostra, a densidade observada e a temperatura do CT.'
                    : 'Preenchida automaticamente pela movimentação selecionada.' }}
                </p>
              </div>
              <UButton
                v-if="movimentacaoSelecionada && !analiseManual"
                icon="i-lucide-refresh-cw"
                color="neutral"
                variant="soft"
                size="sm"
                :loading="buscandoMedicao"
                @click="carregarMedicaoFormulario(movimentacaoSelecionada, true)"
              >
                Atualizar
              </UButton>
            </div>

            <UAlert
              v-if="analiseManual && !analiseManualEmOperacao"
              class="mt-4"
              color="warning"
              variant="subtle"
              icon="i-lucide-clock-3"
              title="Análise disponível na etapa Em operação"
              description="Avance a ordem pelo circuito antes de informar os dados da análise."
            />
            <div
              v-else-if="analiseManual"
              class="mt-4"
            >
              <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
                <UFormField
                  label="Temp. amostra"
                  required
                >
                  <UInput
                    v-model="form.temperatura_amostra"
                    inputmode="decimal"
                    class="w-full"
                  />
                </UFormField>
                <UFormField
                  label="Dens. observada"
                  required
                >
                  <UInput
                    v-model="form.densidade_observada"
                    inputmode="decimal"
                    class="w-full"
                  />
                </UFormField>
                <UFormField
                  label="Temp. CT"
                  required
                >
                  <UInput
                    v-model="form.temperatura_ct"
                    inputmode="decimal"
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Dens. 20°C">
                  <UInput
                    v-model="form.densidade_20c"
                    readonly
                    placeholder="Calculada"
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="FCV">
                  <UInput
                    v-model="form.fator_correcao"
                    readonly
                    placeholder="Calculado"
                    class="w-full"
                  />
                </UFormField>
              </div>
              <div class="mt-3 flex justify-end">
                <UButton
                  icon="i-lucide-calculator"
                  color="neutral"
                  variant="soft"
                  size="sm"
                  :loading="calculandoConversao"
                  @click="calcularConversaoFormulario()"
                >
                  Buscar FCV
                </UButton>
              </div>
              <p class="mt-2 text-xs text-muted">
                Aceita vírgula decimal. A densidade pode ser informada como 0,8320 ou 832.
              </p>
            </div>
            <div
              v-else-if="buscandoMedicao"
              class="mt-4 flex items-center gap-2 text-sm text-muted"
            >
              <UIcon
                name="i-lucide-loader-circle"
                class="size-4 animate-spin"
              />
              Buscando a medição aplicável…
            </div>
            <UAlert
              v-else-if="form.medicao_erro"
              class="mt-4"
              color="warning"
              variant="subtle"
              icon="i-lucide-flask-conical-off"
              title="Medição não encontrada"
              :description="form.medicao_erro"
            />
            <div
              v-else-if="form.medicao_laboratorio_id"
              class="mt-4"
            >
              <p class="mb-3 text-xs text-muted">
                Coletada em {{ new Date(form.medicao_data_hora!).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
                · válida até {{ new Date(form.medicao_validade_ate!).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
              </p>
              <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
                <UFormField label="Temp. amostra">
                  <UInput
                    v-model="form.temperatura_amostra"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Dens. observada">
                  <UInput
                    v-model="form.densidade_observada"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Temp. CT">
                  <UInput
                    v-model="form.temperatura_ct"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Dens. 20°C">
                  <UInput
                    v-model="form.densidade_20c"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="FCV">
                  <UInput
                    v-model="form.fator_correcao"
                    readonly
                    class="w-full"
                  />
                </UFormField>
              </div>
            </div>
            <p
              v-else
              class="mt-4 text-sm text-muted"
            >
              Selecione uma movimentação para buscar a medição oficial.
            </p>
          </div>

          <div
            v-if="form.tipo_analise === 'destino'"
            class="grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-2"
          >
            <UFormField
              :label="labelOrigemCompartimento"
              required
            >
              <LitrosInput
                v-model="form.origem_ambiente"
                min="0"
                step="0.001"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Seta (L)"
              required
            >
              <LitrosInput
                v-model="form.valor_seta"
                signed
                step="0.001"
                placeholder="0"
                class="w-full"
              />
            </UFormField>
          </div>

          <div class="flex items-center gap-2 border-b border-default pb-2">
            <UIcon
              name="i-lucide-gauge"
              class="size-5 text-primary"
            />
            <h3 class="font-semibold">
              Volumes apurados
            </h3>
          </div>
          <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <template v-if="form.tipo_analise === 'origem'">
              <UFormField label="Origem amb. (L)">
                <LitrosInput
                  v-model="form.origem_ambiente"
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Origem 20°C (L)">
                <LitrosInput
                  v-model="form.origem_20c"
                  class="w-full"
                />
              </UFormField>
            </template>
            <template v-else>
              <UFormField label="Destino amb. (L)">
                <LitrosInput
                  v-model="form.destino_ambiente"
                  readonly
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Destino 20°C (L)">
                <LitrosInput
                  v-model="form.destino_20c"
                  readonly
                  class="w-full"
                />
              </UFormField>
            </template>
          </div>
          <template v-if="permiteRodas">
            <RecebimentoSobreRodas
              v-model="parcelasRodas"
              :movimentos="movimentosRodas"
              :total="numOrNull(form.destino_ambiente) ?? 0"
            />
            <UFormField
              v-if="parcelasRodas.length"
              label="Horário efetivo do recebimento (Brasília)"
              required
            >
              <UInput
                v-model="recebimentoEfetivo"
                type="datetime-local"
              />
            </UFormField>
          </template>
        </div>
      </template>
      <template #footer>
        <div class="mx-auto flex w-full max-w-7xl flex-wrap items-center justify-between gap-3">
          <p class="text-xs text-muted">
            {{ analiseManual
              ? 'A análise utilizará os dados informados acima.'
              : 'O certificado utilizará obrigatoriamente a medição oficial vinculada acima.' }}
          </p>
          <div class="flex gap-2">
            <UButton
              variant="ghost"
              color="neutral"
              @click="open = false"
            >
              Cancelar
            </UButton>
            <UButton
              :loading="salvando"
              icon="i-lucide-check"
              size="lg"
              @click="emitir"
            >
              {{ analiseManual ? 'Emitir análise' : 'Emitir certificado' }}
            </UButton>
          </div>
        </div>
      </template>
    </UModal>

    <CancelarCertificadoModal
      v-model:open="cancelamentoOpen"
      :certificado="certificadoCancelamento"
      @cancelado="aoCancelarCertificado"
    />
  </div>
</template>
