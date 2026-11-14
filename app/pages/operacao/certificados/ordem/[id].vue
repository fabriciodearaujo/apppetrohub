<script setup lang="ts">
import { dataHojeSaoPaulo, dataHoraSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { volume20FromAmb } from '~/utils/conversao'
import { litros } from '~/utils/estoque'
import { numOrNull } from '~/utils/operacao'
import { mensagemDeErro } from '~/utils/erroApi'
import { numerosCompartimentosMovimentos } from '~/utils/movimentacaoCompartimentos'
import { statusOrdemCircuito } from '~/utils/circuito'
import { lerDadosLaboratoriais } from '~/utils/medicaoCompartimentos'
import { validarParcelasRodas, type ParcelaRodas, type ConsultaRodas } from '~/utils/sobreRodas'

definePageMeta({ middleware: ['auth'] })

type Analise = Omit<Database['public']['Tables']['ordens_analises']['Row'], 'componentes_estoque'> & {
  componentes_estoque: unknown
}
type MedicaoLaboratorial = Database['public']['Tables']['temp_e_dens']['Row']
type Movimento = Omit<Database['public']['Tables']['movimentacoes']['Row'], 'compartimentos'> & {
  compartimentos: unknown
  produtos?: {
    nome: string
    nome_dois: string | null
    tabela_alcool: boolean
  } | null
}

type Composicao = Database['public']['Tables']['produto_composicoes']['Row'] & {
  itens: Database['public']['Tables']['produto_composicao_itens']['Row'][]
}

type ComponenteEstoque = {
  composicao_id: string
  produto_id: string
  produto_nome: string
  percentual: number
  ordem: number
  tanque_id: string | undefined
  medicao_laboratorio_id: string | null
  fator_correcao: number | null
  densidade_20c: number | null
  volume_ambiente: number | null
  volume_20: number | null
  medicao_data_hora: string | null
  medicao_validade_ate: string | null
  medicao_carregando: boolean
  medicao_erro: string | null
}

type Apuracao = {
  parcelas_rodas: ParcelaRodas[]
  recebimento_efetivo: string
  movimento: Movimento
  movimentos: Movimento[]
  compartimentos_texto: string
  multiplos_compartimentos: boolean
  analise: Analise | null
  temperatura_amostra: string
  densidade_observada: string
  temperatura_ct: string
  densidade_20c: string
  fator_correcao: string
  medicao_laboratorio_id: string | null
  medicao_data_hora: string | null
  medicao_validade_ate: string | null
  medicao_carregando: boolean
  medicao_erro: string | null
  valor_seta: string
  tanque_id: string | undefined
  componentes_estoque: ComponenteEstoque[]
  calculando: boolean
  salvando: boolean
}

function normalizarPlacas(valor: string[] | string | null | undefined) {
  if (Array.isArray(valor)) return valor.filter(Boolean)
  if (typeof valor !== 'string') return []
  return valor
    .split(/\s*[/,;]\s*/)
    .map(item => item.trim())
    .filter(Boolean)
}

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { lookupAlcool, lookupPetroleo } = useConversao()

const ordemId = computed(() => String(route.params.id))
const movimentacaoId = computed(() => {
  const valor = Array.isArray(route.query.movimentacao)
    ? route.query.movimentacao[0]
    : route.query.movimentacao
  return typeof valor === 'string' ? valor : null
})
const apuracoes = ref<Apuracao[]>([])
const cancelamentoOpen = ref(false)
const certificadoCancelamento = ref<Analise | null>(null)

const { data, pending, refresh } = await useAsyncData(
  () => `certificados-ordem-${ordemId.value}`,
  async () => {
    const { data: ordem, error: ordemError } = await client
      .from('ordens')
      .select('*')
      .eq('id', ordemId.value)
      .single()
    if (ordemError) throw ordemError

    const terminalIds = [...new Set([
      ordem.terminal_id,
      ordem.terminal_id_orig,
      ordem.terminal_id_dest
    ].filter((id): id is string => Boolean(id)))]
    const { data: terminaisConfiguracao, error: terminaisConfiguracaoError } = terminalIds.length
      ? await client
          .from('terminais')
          .select('id, modo_produtos_compostos')
          .in('id', terminalIds)
      : { data: [], error: null }
    if (terminaisConfiguracaoError) throw terminaisConfiguracaoError

    const { data: movimentos, error: movimentosError } = await client
      .from('movimentacoes')
      .select('*, produtos(nome,nome_dois,tabela_alcool)')
      .eq('ordem_id', ordemId.value)
      .order('n_compartimento', { nullsFirst: false })
      .order('created_at')
    if (movimentosError) throw movimentosError

    const { data: analises, error: analisesError } = await client
      .from('ordens_analises')
      .select('*')
      .eq('ordem_id', ordemId.value)
      .neq('status', 'cancelada')
      .order('data_criacao', { ascending: false })
    if (analisesError) throw analisesError

    const tanquesQuery = client
      .from('tanques')
      .select('id, referencia, produto_id, terminal_id, capacidade, status')
      .eq('status', 'Em operação')
      .order('referencia')
    const { data: tanques, error: tanquesError } = await tanquesQuery
    if (tanquesError) throw tanquesError

    const { data: composicoes, error: composicoesError } = await client
      .from('produto_composicoes')
      .select('*')
      .order('vigencia_inicio', { ascending: false })
    if (composicoesError) throw composicoesError

    const composicaoIds = (composicoes ?? []).map(item => item.id)
    const { data: composicaoItens, error: composicaoItensError } = composicaoIds.length
      ? await client
          .from('produto_composicao_itens')
          .select('*')
          .in('composicao_id', composicaoIds)
          .order('ordem')
      : { data: [], error: null }
    if (composicaoItensError) throw composicaoItensError

    const componenteProdutoIds = [...new Set((composicaoItens ?? []).map(item => item.componente_produto_id))]
    const { data: produtosComponentes, error: produtosComponentesError } = componenteProdutoIds.length
      ? await client
          .from('produtos')
          .select('id, nome, nome_dois')
          .in('id', componenteProdutoIds)
      : { data: [], error: null }
    if (produtosComponentesError) throw produtosComponentesError

    const placas = [...new Set(
      (movimentos ?? []).flatMap(movimento => normalizarPlacas(movimento.placa))
    )]
    const { data: veiculos, error: veiculosError } = placas.length
      ? await client
          .from('veiculos')
          .select('id, placa, transportadora_id')
          .in('placa', placas)
      : { data: [], error: null }
    if (veiculosError) throw veiculosError

    const veiculoIds = (veiculos ?? []).map(veiculo => veiculo.id)
    const { data: conjuntos, error: conjuntosError } = veiculoIds.length
      ? await client
          .from('conjuntos')
          .select('cavalo_id, motorista_id')
          .in('cavalo_id', veiculoIds)
          .order('updated_at', { ascending: false })
      : { data: [], error: null }
    if (conjuntosError) throw conjuntosError

    const motoristaIds = [...new Set([
      ...(movimentos ?? []).map(movimento => movimento.motorista_id),
      ...(conjuntos ?? []).map(conjunto => conjunto.motorista_id)
    ].filter((id): id is string => Boolean(id)))]
    const { data: motoristas, error: motoristasError } = motoristaIds.length
      ? await client
          .from('motoristas')
          .select('id, nome, nome_dois, transportadora_id')
          .in('id', motoristaIds)
      : { data: [], error: null }
    if (motoristasError) throw motoristasError

    const transportadoraIds = [...new Set([
      ...(movimentos ?? []).map(movimento => movimento.transportadora_id),
      ...(veiculos ?? []).map(veiculo => veiculo.transportadora_id),
      ...(motoristas ?? []).map(motorista => motorista.transportadora_id)
    ].filter((id): id is string => Boolean(id)))]
    const { data: transportadoras, error: transportadorasError } = transportadoraIds.length
      ? await client
          .from('transportadoras')
          .select('id, nome, nome_dois')
          .in('id', transportadoraIds)
      : { data: [], error: null }
    if (transportadorasError) throw transportadorasError

    return {
      ordem,
      terminaisConfiguracao: terminaisConfiguracao ?? [],
      movimentos: (movimentos ?? []) as unknown as Movimento[],
      analises: (analises ?? []) as Analise[],
      tanques: tanques ?? [],
      composicoes: (composicoes ?? []).map(item => ({
        ...item,
        itens: (composicaoItens ?? []).filter(componente => componente.composicao_id === item.id)
      })) as Composicao[],
      produtosComponentes: produtosComponentes ?? [],
      veiculos: veiculos ?? [],
      conjuntos: conjuntos ?? [],
      motoristas: motoristas ?? [],
      transportadoras: transportadoras ?? []
    }
  },
  {
    watch: [ordemId],
    // O status muda no circuito antes da emissão. Não reutilizar a cópia
    // programada/em fila ao voltar para esta rota.
    getCachedData: () => undefined
  }
)

const terminalRodas = computed(() => data.value?.ordem.terminal_id_dest || data.value?.ordem.terminal_id)
const { data: configRodas } = await useAsyncData(() => `ordem-rodas-${ordemId.value}`, async () => {
  if (!terminalRodas.value || data.value?.ordem.tipo !== 'compra') return null
  const { data: resultado, error } = await client.rpc('consultar_sobre_rodas', { p_terminal: terminalRodas.value })
  if (error) throw error
  return resultado as unknown as ConsultaRodas
}, { watch: [terminalRodas] })
function permiteRodas(apuracao: Apuracao) {
  return destino(apuracao) && configRodas.value?.posicoes.some(p => p.produto_id === apuracao.movimento.produto_id)
}

const ordemEmOperacao = computed(() => data.value?.ordem
  ? statusOrdemCircuito(data.value.ordem) === '3'
  : false
)

function densidadeExibicao(valor: number | null | undefined) {
  if (valor == null) return ''
  const densidade = Number(valor) >= 10 ? Number(valor) / 1000 : Number(valor)
  return String(Number(densidade.toFixed(4)))
}

function componentesSnapshot(valor: unknown): Array<{
  composicao_id?: string
  produto_id?: string
  percentual?: number
  ordem?: number
  tanque_id?: string
  medicao_laboratorio_id?: string
  fator_correcao?: number
  densidade_20c?: number
  volume_ambiente?: number
  volume_20?: number
}> {
  if (!Array.isArray(valor)) return []
  return valor.filter(item => item && typeof item === 'object') as Array<{
    composicao_id?: string
    produto_id?: string
    percentual?: number
    ordem?: number
    tanque_id?: string
    medicao_laboratorio_id?: string
    fator_correcao?: number
    densidade_20c?: number
    volume_ambiente?: number
    volume_20?: number
  }>
}

function terminalOrigemId(movimento: Movimento) {
  return movimento.terminal_orig_id
    || data.value?.ordem.terminal_id_orig
    || data.value?.ordem.terminal_id
    || null
}

function componentesSeparados(movimento: Movimento) {
  const terminalId = terminalOrigemId(movimento)
  return data.value?.terminaisConfiguracao.find(item => item.id === terminalId)?.modo_produtos_compostos
    === 'componentes_separados'
}

function composicaoVigente(produtoId: string | null, dataReferencia = dataHojeSaoPaulo()) {
  if (!produtoId) return null
  return data.value?.composicoes.find(composicao =>
    composicao.produto_id === produtoId
    && composicao.ativo
    && composicao.vigencia_inicio <= dataReferencia
    && (!composicao.vigencia_fim || composicao.vigencia_fim >= dataReferencia)
  ) ?? null
}

function nomeProdutoComponente(produtoId: string) {
  const produto = data.value?.produtosComponentes.find(item => item.id === produtoId)
  return produto?.nome_dois || produto?.nome || 'Componente'
}

function criarApuracoes() {
  const grupos = new Map<string, Movimento[]>()
  for (const movimento of data.value?.movimentos ?? []) {
    const chave = movimento.produto_id || movimento.id
    grupos.set(chave, [...(grupos.get(chave) ?? []), movimento])
  }

  apuracoes.value = [...grupos.values()].map((movimentos) => {
    const movimento = movimentos[0]!
    const ids = new Set(movimentos.map(item => item.id))
    const analise = data.value?.analises.find(item => ids.has(item.movimentacao_id || ''))
      ?? (movimento.produto_id
        ? data.value?.analises.find(item => item.produto_id === movimento.produto_id)
        : null)
      ?? null
    const numeros = numerosCompartimentosMovimentos(movimentos)
    const snapshot = componentesSnapshot(analise?.componentes_estoque)
    const composicao = !destinoMovimento(movimento)
      ? composicaoVigente(movimento.produto_id, analise?.data_analise || undefined)
      : null
    const componentes = snapshot.length
      ? snapshot.map((item, indice) => ({
          composicao_id: item.composicao_id || composicao?.id || '',
          produto_id: item.produto_id || '',
          produto_nome: nomeProdutoComponente(item.produto_id || ''),
          percentual: Number(item.percentual || 0),
          ordem: Number(item.ordem || indice + 1),
          tanque_id: item.tanque_id,
          medicao_laboratorio_id: item.medicao_laboratorio_id || null,
          fator_correcao: item.fator_correcao == null ? null : Number(item.fator_correcao),
          densidade_20c: item.densidade_20c == null ? null : Number(item.densidade_20c),
          volume_ambiente: item.volume_ambiente == null ? null : Number(item.volume_ambiente),
          volume_20: item.volume_20 == null ? null : Number(item.volume_20),
          medicao_data_hora: null,
          medicao_validade_ate: null,
          medicao_carregando: false,
          medicao_erro: null
        }))
      : (composicao && componentesSeparados(movimento) ? composicao.itens : []).map((item, indice) => ({
          composicao_id: composicao!.id,
          produto_id: item.componente_produto_id,
          produto_nome: nomeProdutoComponente(item.componente_produto_id),
          percentual: Number(item.percentual),
          ordem: item.ordem || indice + 1,
          tanque_id: undefined,
          medicao_laboratorio_id: null,
          fator_correcao: null,
          densidade_20c: null,
          volume_ambiente: null,
          volume_20: null,
          medicao_data_hora: null,
          medicao_validade_ate: null,
          medicao_carregando: false,
          medicao_erro: null
        }))
    return {
      movimento,
      parcelas_rodas: [] as ParcelaRodas[],
      recebimento_efetivo: '',
      movimentos,
      compartimentos_texto: numeros.join(' e ') || '—',
      multiplos_compartimentos: numeros.length > 1,
      analise,
      temperatura_amostra: analise?.temperatura_amostra != null ? String(analise.temperatura_amostra) : '',
      densidade_observada: analise?.densidade_observada != null ? String(analise.densidade_observada) : '',
      temperatura_ct: analise?.temperatura_ct != null ? String(analise.temperatura_ct) : '',
      densidade_20c: densidadeExibicao(analise?.densidade_20c),
      fator_correcao: analise?.fator_correcao != null ? String(analise.fator_correcao) : '',
      medicao_laboratorio_id: analise?.medicao_laboratorio_id || null,
      medicao_data_hora: analise?.data_criacao || null,
      medicao_validade_ate: null,
      medicao_carregando: false,
      medicao_erro: null,
      valor_seta: analise?.valor_seta != null ? String(analise.valor_seta) : '',
      tanque_id: analise?.tanque_id || undefined,
      componentes_estoque: componentes,
      calculando: false,
      salvando: false
    }
  }).map((apuracao) => {
    if (apuracao.componentes_estoque.length) {
      for (const componente of apuracao.componentes_estoque) {
        if (!componente.tanque_id) {
          const opcoes = tanqueItemsComponente(apuracao, componente.produto_id)
          if (opcoes.length === 1) componente.tanque_id = opcoes[0]?.value
        }
      }
      apuracao.tanque_id ||= apuracao.componentes_estoque[0]?.tanque_id
    } else if (!apuracao.tanque_id) {
      const opcoes = tanqueItems(apuracao)
      if (opcoes.length === 1) apuracao.tanque_id = opcoes[0]?.value
    }
    return apuracao
  }).sort((a, b) => {
    const aSelecionada = a.movimentos.some(item => item.id === movimentacaoId.value)
    const bSelecionada = b.movimentos.some(item => item.id === movimentacaoId.value)
    return Number(bSelecionada) - Number(aSelecionada)
  })

  for (const apuracao of apuracoes.value) {
    if (!apuracao.analise && !analiseNaOrdem(apuracao)) void carregarMedicao(apuracao)
    if (!apuracao.analise && apuracao.componentes_estoque.length
      && data.value?.ordem.tipo !== 'venda') void carregarMedicoesComponentes(apuracao)
  }
}

watch(data, criarApuracoes, { immediate: true })

function destino(apuracao: Apuracao) {
  return destinoMovimento(apuracao.movimento)
}

function analiseNaOrdem(apuracao: Apuracao) {
  const tipoOrdem = String(data.value?.ordem.tipo ?? '').trim().toLowerCase()
  const tipoMovimento = String(apuracao.movimento.tipo_op ?? '').trim().toLowerCase()

  // A origem da regra é a ordem. O tipo da movimentação fica apenas como
  // compatibilidade para registros antigos que não tenham o tipo da ordem.
  const tipo = tipoOrdem || tipoMovimento
  return tipo !== 'compra' && tipo !== 'venda'
}

function destinoMovimento(movimento: Movimento) {
  return movimento.tipo_mov === 'entrada'
    || (movimento.tipo_mov_dest === 'entrada' && movimento.tipo_mov_orig !== 'saida')
}

function produtoNome(apuracao: Apuracao) {
  return apuracao.movimento.produtos?.nome_dois
    || apuracao.movimento.produtos?.nome
    || 'Produto'
}

function tanqueItems(apuracao: Apuracao) {
  let terminalId = apuracao.movimento.terminal_orig_id
    || data.value?.ordem.terminal_id_orig
    || data.value?.ordem.terminal_id
  if (destino(apuracao)) {
    terminalId = apuracao.movimento.terminal_dest_id
      || data.value?.ordem.terminal_id_dest
      || data.value?.ordem.terminal_id
  }
  return (data.value?.tanques ?? [])
    .filter(tanque => (!terminalId || tanque.terminal_id === terminalId)
      && (!apuracao.movimento.produto_id || !tanque.produto_id
        || tanque.produto_id === apuracao.movimento.produto_id))
    .map(tanque => ({
      label: `${tanque.referencia} · capacidade ${litros(tanque.capacidade)} L`,
      value: tanque.id
    }))
}

function tanqueItemsComponente(apuracao: Apuracao, produtoId: string) {
  const terminalId = apuracao.movimento.terminal_orig_id
    || data.value?.ordem.terminal_id_orig
    || data.value?.ordem.terminal_id
  return (data.value?.tanques ?? [])
    .filter(tanque => (!terminalId || tanque.terminal_id === terminalId)
      && tanque.produto_id === produtoId)
    .map(tanque => ({
      label: `${tanque.referencia} · capacidade ${litros(tanque.capacidade)} L`,
      value: tanque.id
    }))
}

function volumeComponente(apuracao: Apuracao, componente: ComponenteEstoque, vinte = false) {
  if (vinte && componente.volume_20 != null) return componente.volume_20
  if (!vinte && componente.volume_ambiente != null) return componente.volume_ambiente
  const ambiente = Number((volumeOrigem(apuracao) * componente.percentual / 100).toFixed(3))
  if (!vinte) return ambiente
  return componente.fator_correcao == null
    ? null
    : Number(volume20FromAmb(ambiente, componente.fator_correcao).toFixed(3))
}

async function carregarMedicoesComponentes(apuracao: Apuracao, avisar = false) {
  if (apuracao.analise || !apuracao.componentes_estoque.length) return
  const terminalId = terminalOrigemId(apuracao.movimento)
  if (!terminalId) return
  const momento = new Date().toISOString()

  await Promise.all(apuracao.componentes_estoque.map(async (componente) => {
    componente.medicao_carregando = true
    componente.medicao_erro = null
    try {
      const { data: medicao, error } = await client
        .from('temp_e_dens')
        .select('id, fator_correcao, densidade_20c, data_hora_medicao, validade_ate')
        .eq('terminal_id', terminalId)
        .eq('produto_id', componente.produto_id)
        .eq('escopo', 'horaria')
        .eq('etapa', 'origem')
        .eq('status', 'aprovada')
        .lte('data_hora_medicao', momento)
        .gte('validade_ate', momento)
        .order('data_hora_medicao', { ascending: false })
        .limit(1)
        .maybeSingle()
      if (error) throw error
      if (!medicao) {
        componente.medicao_laboratorio_id = null
        componente.fator_correcao = null
        componente.densidade_20c = null
        componente.medicao_data_hora = null
        componente.medicao_validade_ate = null
        componente.medicao_erro = `Registre uma medição horária de ${componente.produto_nome}.`
        return
      }
      componente.medicao_laboratorio_id = medicao.id
      componente.fator_correcao = Number(medicao.fator_correcao)
      componente.densidade_20c = Number(medicao.densidade_20c)
      componente.medicao_data_hora = medicao.data_hora_medicao
      componente.medicao_validade_ate = medicao.validade_ate
    } catch (error) {
      componente.medicao_erro = mensagemDeErro(error, `Não foi possível buscar a medição de ${componente.produto_nome}.`)
    } finally {
      componente.medicao_carregando = false
    }
  }))

  if (avisar) {
    const faltantes = apuracao.componentes_estoque.filter(item => !item.medicao_laboratorio_id)
    toast.add({
      title: faltantes.length ? 'Ainda faltam medições dos componentes.' : 'Medições dos componentes atualizadas.',
      color: faltantes.length ? 'warning' : 'success'
    })
  }
}

function tanqueNome(tanqueId: string | null | undefined) {
  return data.value?.tanques.find(tanque => tanque.id === tanqueId)?.referencia || '—'
}

function movimentacaoLabel(apuracao: Apuracao) {
  const sentido = destino(apuracao) ? 'Entrada / descarga' : 'Saída / carga'
  const labelCompartimentos = apuracao.multiplos_compartimentos ? 'Compartimentos' : 'Compartimento'
  return `${sentido} · ${labelCompartimentos} ${apuracao.compartimentos_texto}`
}

function placas(apuracao: Apuracao) {
  const placasMovimento = normalizarPlacas(apuracao.movimento.placa)
  if (placasMovimento.length) return placasMovimento
  return [
    apuracao.analise?.placa_cavalo,
    apuracao.analise?.carreta1,
    apuracao.analise?.carreta2
  ].filter((placa): placa is string => Boolean(placa))
}

function placa(apuracao: Apuracao, indice: number) {
  return placas(apuracao)[indice] || ''
}

function motorista(apuracao: Apuracao) {
  if (apuracao.analise?.motorista) return apuracao.analise.motorista
  const cavalo = data.value?.veiculos.find(item => item.placa === placa(apuracao, 0))
  const conjunto = data.value?.conjuntos.find(item => item.cavalo_id === cavalo?.id)
  const motoristaId = apuracao.movimento.motorista_id || conjunto?.motorista_id
  const cadastro = data.value?.motoristas.find(item => item.id === motoristaId)
  return cadastro?.nome_dois || cadastro?.nome || ''
}

function transportadora(apuracao: Apuracao) {
  if (apuracao.analise?.transportadora) return apuracao.analise.transportadora
  const cavalo = data.value?.veiculos.find(item => item.placa === placa(apuracao, 0))
  const conjunto = data.value?.conjuntos.find(item => item.cavalo_id === cavalo?.id)
  const motoristaId = apuracao.movimento.motorista_id || conjunto?.motorista_id
  const cadastroMotorista = data.value?.motoristas.find(item => item.id === motoristaId)
  const transportadoraId = apuracao.movimento.transportadora_id
    || cavalo?.transportadora_id
    || cadastroMotorista?.transportadora_id
  const cadastro = data.value?.transportadoras.find(item => item.id === transportadoraId)
  return cadastro?.nome_dois || cadastro?.nome || ''
}

function volumeOrigem(apuracao: Apuracao) {
  return apuracao.movimentos.reduce((total, movimento) => total + Number(
    movimento.qtd_faturada
    ?? movimento.saida_amb
    ?? movimento.entrada_amb
    ?? 0
  ), 0)
}

function volumeDestinoAmbiente(apuracao: Apuracao) {
  const seta = numOrNull(apuracao.valor_seta)
  if (seta == null) return null
  return Number((volumeOrigem(apuracao) + seta).toFixed(3))
}

function volumeApurado20(apuracao: Apuracao) {
  const fcv = numOrNull(apuracao.fator_correcao)
  const ambiente = destino(apuracao) ? volumeDestinoAmbiente(apuracao) : volumeOrigem(apuracao)
  if (fcv == null || ambiente == null) return null
  return Math.round(volume20FromAmb(ambiente, fcv))
}

function acaoSeta(apuracao: Apuracao): 'retirar' | 'completar' | 'na_seta' | null {
  const seta = numOrNull(apuracao.valor_seta)
  if (seta == null) return null
  if (seta > 0) return 'retirar'
  if (seta < 0) return 'completar'
  return 'na_seta'
}

async function carregarMedicao(apuracao: Apuracao, avisar = false) {
  if (apuracao.analise || analiseNaOrdem(apuracao)) return

  apuracao.medicao_carregando = true
  apuracao.medicao_erro = null
  try {
    const { data: medicoes, error } = await client.rpc('buscar_medicao_laboratorio', {
      p_ordem_id: ordemId.value,
      p_movimentacao_id: apuracao.movimento.id,
      p_tipo_analise: destino(apuracao) ? 'destino' : 'origem',
      p_momento: new Date().toISOString()
    })
    if (error) throw error

    const medicao = (medicoes?.[0] ?? null) as MedicaoLaboratorial | null
    if (!medicao) {
      apuracao.medicao_laboratorio_id = null
      apuracao.medicao_data_hora = null
      apuracao.medicao_validade_ate = null
      apuracao.temperatura_amostra = ''
      apuracao.densidade_observada = ''
      apuracao.temperatura_ct = ''
      apuracao.densidade_20c = ''
      apuracao.fator_correcao = ''
      if (data.value?.ordem.tipo === 'venda') {
        for (const componente of apuracao.componentes_estoque) {
          componente.medicao_laboratorio_id = null
          componente.fator_correcao = null
          componente.densidade_20c = null
          componente.medicao_data_hora = null
          componente.medicao_validade_ate = null
        }
      }
      apuracao.medicao_erro = destino(apuracao) || apuracao.multiplos_compartimentos
        ? 'Nenhuma medição por caminhão válida foi encontrada para estes compartimentos.'
        : 'Nenhuma medição horária válida foi encontrada para esta venda.'
      if (avisar) toast.add({ title: apuracao.medicao_erro, color: 'warning' })
      return
    }

    apuracao.medicao_laboratorio_id = medicao.id
    apuracao.medicao_data_hora = medicao.data_hora_medicao
    apuracao.medicao_validade_ate = medicao.validade_ate
    apuracao.temperatura_amostra = String(medicao.temp_amostra)
    apuracao.densidade_observada = String(medicao.densid_obs)
    apuracao.temperatura_ct = String(medicao.temp_ct)
    apuracao.densidade_20c = densidadeExibicao(medicao.densidade_20c)
    apuracao.fator_correcao = String(medicao.fator_correcao)
    if (data.value?.ordem.tipo === 'venda') {
      for (const componente of apuracao.componentes_estoque) {
        componente.medicao_laboratorio_id = medicao.id
        componente.fator_correcao = Number(medicao.fator_correcao)
        componente.densidade_20c = null
        componente.medicao_data_hora = medicao.data_hora_medicao
        componente.medicao_validade_ate = medicao.validade_ate
        componente.medicao_erro = null
      }
    }
  } catch (error) {
    apuracao.medicao_erro = mensagemDeErro(error, 'Não foi possível buscar a medição do laboratório.')
    if (avisar) toast.add({ title: apuracao.medicao_erro, color: 'error' })
  } finally {
    apuracao.medicao_carregando = false
  }
}

async function calcularConversao(apuracao: Apuracao, avisar = true) {
  const dados = lerDadosLaboratoriais({
    temp_amostra: apuracao.temperatura_amostra,
    densid_obs: apuracao.densidade_observada,
    temp_ct: apuracao.temperatura_ct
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

  apuracao.calculando = true
  try {
    const conversao = apuracao.movimento.produtos?.tabela_alcool
      ? await lookupAlcool(tempAmostra, densidade, tempCt)
      : await lookupPetroleo(tempAmostra, densidade, tempCt)
    apuracao.densidade_20c = densidadeExibicao(conversao.dens20)
    apuracao.fator_correcao = String(conversao.fcv)
    if (avisar) {
      toast.add({
        title: `Conversão calculada: FCV ${conversao.fcv}`,
        color: 'success'
      })
    }
    return true
  } catch (error) {
    if (avisar) {
      toast.add({ title: mensagemDeErro(error, 'Não foi possível calcular a conversão.'), color: 'error' })
    }
    return false
  } finally {
    apuracao.calculando = false
  }
}

async function emitir(apuracao: Apuracao) {
  if (apuracao.analise) return
  if (apuracao.parcelas_rodas.length) {
    const erro = !permiteRodas(apuracao) ? 'Sobre rodas não habilitado.' : validarParcelasRodas(apuracao.parcelas_rodas, volumeDestinoAmbiente(apuracao) ?? 0)
    if (erro || !apuracao.recebimento_efetivo) {
      toast.add({ title: erro || 'Informe o horário efetivo do recebimento.', color: 'warning' })
      return
    }
  }
  const movimento = apuracao.movimento
  let dadosAnaliseManual: ReturnType<typeof lerDadosLaboratoriais> = null
  if (analiseNaOrdem(apuracao)) {
    if (!ordemEmOperacao.value) {
      toast.add({
        title: 'A análise da transferência só pode ser emitida quando a ordem estiver Em operação.',
        color: 'warning'
      })
      return
    }
    dadosAnaliseManual = lerDadosLaboratoriais({
      temp_amostra: apuracao.temperatura_amostra,
      densid_obs: apuracao.densidade_observada,
      temp_ct: apuracao.temperatura_ct
    })
    if (!await calcularConversao(apuracao, false)) {
      toast.add({
        title: 'Preencha os dados da análise da transferência antes de emitir.',
        color: 'warning'
      })
      return
    }
  } else if (!apuracao.medicao_laboratorio_id) {
    toast.add({ title: 'Aguarde uma medição oficial do laboratório antes de emitir.', color: 'warning' })
    return
  }
  const fcv = numOrNull(apuracao.fator_correcao)
  const densidade20 = numOrNull(apuracao.densidade_20c)
  const volume20 = volumeApurado20(apuracao)
  if (fcv == null || densidade20 == null || volume20 == null) {
    toast.add({ title: 'Busque o FCV antes de emitir.', color: 'warning' })
    return
  }
  if (destino(apuracao) && numOrNull(apuracao.valor_seta) == null) {
    toast.add({ title: 'Informe a seta. Use zero quando estiver na seta.', color: 'warning' })
    return
  }
  const componenteSemTanque = apuracao.componentes_estoque.find(item => !item.tanque_id)
  if (componenteSemTanque) {
    toast.add({ title: `Selecione o tanque de ${componenteSemTanque.produto_nome}.`, color: 'warning' })
    return
  }
  const componenteSemMedicao = data.value?.ordem.tipo === 'venda'
    ? null
    : apuracao.componentes_estoque.find(item => !item.medicao_laboratorio_id || item.fator_correcao == null)
  if (componenteSemMedicao) {
    toast.add({ title: `Registre a medição horária de ${componenteSemMedicao.produto_nome}.`, color: 'warning' })
    return
  }
  if (!apuracao.componentes_estoque.length && !apuracao.tanque_id) {
    toast.add({ title: `Selecione o tanque de ${destino(apuracao) ? 'destino' : 'origem'}.`, color: 'warning' })
    return
  }

  apuracao.salvando = true
  let emitido = false
  try {
    let existenteQuery = client
      .from('ordens_analises')
      .select('id')
      .eq('ordem_id', ordemId.value)
      .neq('status', 'cancelada')
      .limit(1)
    existenteQuery = movimento.produto_id
      ? existenteQuery.eq('produto_id', movimento.produto_id)
      : existenteQuery.in('movimentacao_id', apuracao.movimentos.map(item => item.id))
    const { data: existentes, error: existenteError } = await existenteQuery
    if (existenteError) throw existenteError
    if (existentes?.length) {
      toast.add({ title: 'Este produto já possui certificado nesta ordem.', color: 'warning' })
      await refresh()
      criarApuracoes()
      return
    }

    const agora = new Date()
    const origem = volumeOrigem(apuracao)
    const destinoAmbiente = destino(apuracao) ? volumeDestinoAmbiente(apuracao) : null
    const placasCertificado = placas(apuracao)
    const terminal = destino(apuracao) ? movimento.terminal_dest_id : movimento.terminal_orig_id
    const componentesEstoque = apuracao.componentes_estoque.map(componente => ({
      composicao_id: componente.composicao_id,
      produto_id: componente.produto_id,
      percentual: componente.percentual,
      ordem: componente.ordem,
      tanque_id: componente.tanque_id,
      medicao_laboratorio_id: componente.medicao_laboratorio_id,
      fator_correcao: componente.fator_correcao,
      densidade_20c: componente.densidade_20c
    }))
    const tanquePrincipal = componentesEstoque[0]?.tanque_id || apuracao.tanque_id
    const { data: certificado, error } = await client
      .from('ordens_analises')
      .insert({
        tipo_analise: destino(apuracao) ? 'destino' : 'origem',
        status: 'concluida',
        terminal_id: terminal || data.value?.ordem.terminal_id || auth.usuario?.terminalId || null,
        movimentacao_id: movimento.id,
        ordem_id: ordemId.value,
        n_compartimento: apuracao.movimentos.length === 1 ? movimento.n_compartimento : null,
        usuario_id: auth.usuario?.id || null,
        produto_id: movimento.produto_id,
        produto_nome: produtoNome(apuracao),
        transportadora: transportadora(apuracao) || null,
        motorista: motorista(apuracao) || null,
        notas_fiscais: [...new Set(apuracao.movimentos.map(item => item.nota_fiscal).filter(Boolean))].join(' / ') || null,
        placa_cavalo: placasCertificado[0] || null,
        carreta1: placasCertificado[1] || null,
        carreta2: placasCertificado[2] || null,
        medicao_laboratorio_id: apuracao.medicao_laboratorio_id,
        temperatura_amostra: dadosAnaliseManual?.temp_amostra ?? numOrNull(apuracao.temperatura_amostra),
        densidade_observada: dadosAnaliseManual?.densid_obs ?? numOrNull(apuracao.densidade_observada),
        temperatura_ct: dadosAnaliseManual?.temp_ct ?? numOrNull(apuracao.temperatura_ct),
        densidade_20c: densidade20,
        fator_correcao: fcv,
        origem_ambiente: origem,
        origem_20c: destino(apuracao) ? null : volume20,
        destino_ambiente: destinoAmbiente,
        destino_20c: destino(apuracao) ? volume20 : null,
        capacidade_aferida: null,
        valor_seta: destino(apuracao) ? numOrNull(apuracao.valor_seta) : null,
        acao_seta: destino(apuracao) ? acaoSeta(apuracao) : null,
        analise_concluida: true,
        data_analise: dataHojeSaoPaulo(agora),
        hora_analise: dataHoraSaoPaulo(agora.toISOString()).slice(11, 19),
        tipo_operacao: movimento.tipo_op,
        tanque_id: tanquePrincipal,
        recebimento_rodas: apuracao.parcelas_rodas,
        recebimento_efetivo: apuracao.parcelas_rodas.length ? new Date(`${apuracao.recebimento_efetivo}:00-03:00`).toISOString() : null,
        componentes_estoque: componentesEstoque
      })
      .select('*')
      .single()
    if (error) throw error

    apuracao.analise = certificado as Analise
    emitido = true
    toast.add({ title: `Certificado #${certificado.numero_controle ?? ''} emitido`, color: 'success' })
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao emitir certificado'), color: 'error' })
  } finally {
    apuracao.salvando = false
  }

  if (emitido && apuracoes.value.every(item => item.analise)) {
    const dataOrdem = data.value?.ordem.data_ordem
    await navigateTo({
      path: '/circuito/visao-geral',
      query: dataOrdem ? { data: dataOrdem } : {}
    })
  }
}

async function regularizarEstoque(apuracao: Apuracao) {
  if (!apuracao.analise || apuracao.analise.tanque_id) return
  if (!apuracao.tanque_id) {
    toast.add({ title: `Selecione o tanque de ${destino(apuracao) ? 'destino' : 'origem'}.`, color: 'warning' })
    return
  }

  apuracao.salvando = true
  try {
    const { error } = await client
      .from('ordens_analises')
      .update({ tanque_id: apuracao.tanque_id })
      .eq('id', apuracao.analise.id)
    if (error) throw error
    toast.add({ title: 'Movimentação do estoque registrada.', color: 'success' })
    await refresh()
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao regularizar estoque'), color: 'error' })
  } finally {
    apuracao.salvando = false
  }
}

function solicitarCancelamento(analise: Analise) {
  certificadoCancelamento.value = analise
  cancelamentoOpen.value = true
}

async function aoCancelarCertificado() {
  certificadoCancelamento.value = null
  await refresh()
}
</script>

<template>
  <div class="flex max-w-5xl flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Certificados da ordem #{{ data?.ordem.n_controle ?? '—' }}
        </h1>
        <p class="mt-1 text-sm text-muted">
          Uma apuração por produto, somando os compartimentos com o mesmo conteúdo.
        </p>
      </div>
      <UButton
        :to="`/circuito/ordem/${ordemId}`"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar à ordem
      </UButton>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>

    <UCard
      v-for="apuracao in apuracoes"
      v-else
      :key="apuracao.movimento.produto_id || apuracao.movimento.id"
    >
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div class="flex items-center gap-2">
            <h2 class="font-semibold">
              {{ apuracao.multiplos_compartimentos ? 'Compartimentos' : 'Compartimento' }}
              {{ apuracao.compartimentos_texto }}
            </h2>
            <UBadge
              :color="apuracao.analise ? 'success' : 'warning'"
              variant="subtle"
            >
              {{ apuracao.analise ? 'Certificado emitido' : 'Pendente' }}
            </UBadge>
          </div>
          <p class="mt-1 text-sm text-muted">
            {{ produtoNome(apuracao) }}
          </p>
        </div>
        <p
          v-if="apuracao.analise"
          class="text-sm font-medium"
        >
          Certificado #{{ apuracao.analise.numero_controle ?? '—' }}
        </p>
      </div>

      <div class="mt-5 grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-2 lg:grid-cols-5">
        <div class="sm:col-span-2 lg:col-span-5">
          <p class="text-xs text-muted">
            Movimentação carregada automaticamente
          </p>
          <p class="font-medium">
            {{ movimentacaoLabel(apuracao) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Placa cavalo
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 0) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Reboque 1
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 1) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Reboque 2
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 2) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Transportadora
          </p>
          <p class="font-medium">
            {{ transportadora(apuracao) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Motorista
          </p>
          <p class="font-medium">
            {{ motorista(apuracao) || '—' }}
          </p>
        </div>
      </div>

      <div
        class="mt-5 rounded-lg border border-default bg-elevated/40 p-3"
      >
        <template v-if="apuracao.componentes_estoque.length">
          <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
            <div>
              <p class="font-medium">
                Baixa física por componente
              </p>
              <p class="text-xs text-muted">
                {{ data?.ordem.tipo === 'venda'
                  ? 'A medição do produto vendido gera a baixa inicial dos componentes. O CACL consolida os volumes oficiais a 20 °C.'
                  : 'O certificado permanece único. Cada componente usa sua medição horária e seu próprio FCV.' }}
              </p>
            </div>
            <div class="flex items-center gap-2">
              <UBadge
                color="primary"
                variant="subtle"
              >
                Componentes separados
              </UBadge>
              <UButton
                v-if="!apuracao.analise"
                icon="i-lucide-refresh-cw"
                color="neutral"
                variant="soft"
                size="xs"
                @click="data?.ordem.tipo === 'venda' ? carregarMedicao(apuracao, true) : carregarMedicoesComponentes(apuracao, true)"
              >
                {{ data?.ordem.tipo === 'venda' ? 'Atualizar medição' : 'Atualizar medições' }}
              </UButton>
            </div>
          </div>
          <div class="grid gap-3 lg:grid-cols-2">
            <div
              v-for="componente in apuracao.componentes_estoque"
              :key="componente.produto_id"
              class="rounded-lg border border-default bg-default/40 p-3"
            >
              <div class="mb-3 flex items-start justify-between gap-3">
                <div>
                  <p class="text-sm font-medium">
                    {{ componente.produto_nome }} · {{ componente.percentual.toLocaleString('pt-BR') }}%
                  </p>
                  <p class="text-xs text-muted">
                    {{ litros(volumeComponente(apuracao, componente)) }} L ambiente
                    · {{ litros(volumeComponente(apuracao, componente, true)) }} L a 20 °C
                  </p>
                  <p
                    v-if="componente.fator_correcao != null"
                    class="mt-1 text-xs text-muted"
                  >
                    FCV {{ componente.fator_correcao.toLocaleString('pt-BR', { minimumFractionDigits: 4, maximumFractionDigits: 4 }) }}
                    <template v-if="componente.medicao_data_hora">
                      · medição de {{ new Date(componente.medicao_data_hora).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
                    </template>
                  </p>
                </div>
                <UIcon
                  v-if="componente.medicao_carregando"
                  name="i-lucide-loader-circle"
                  class="size-4 animate-spin text-muted"
                />
              </div>
              <UFormField
                label="Tanque de origem"
                required
              >
                <USelect
                  v-model="componente.tanque_id"
                  :items="tanqueItemsComponente(apuracao, componente.produto_id)"
                  value-key="value"
                  placeholder="Selecione pela referência"
                  :disabled="Boolean(apuracao.analise)"
                  class="w-full"
                />
              </UFormField>
              <p
                v-if="!tanqueItemsComponente(apuracao, componente.produto_id).length"
                class="mt-2 text-xs text-error"
              >
                Nenhum tanque em operação deste componente foi encontrado no terminal de origem.
              </p>
              <p
                v-if="componente.medicao_erro"
                class="mt-2 text-xs text-warning"
              >
                {{ componente.medicao_erro }}
              </p>
            </div>
          </div>
        </template>
        <template v-else>
          <UFormField
            :label="`Tanque de ${destino(apuracao) ? 'destino' : 'origem'}`"
            required
            :hint="apuracao.analise?.tanque_id ? `Estoque vinculado ao tanque ${tanqueNome(apuracao.analise.tanque_id)}` : destino(apuracao) ? 'Selecione o tanque que recebeu o produto' : 'Selecione o tanque que forneceu o produto'"
          >
            <USelect
              v-model="apuracao.tanque_id"
              :items="tanqueItems(apuracao)"
              value-key="value"
              placeholder="Selecione pela referência"
              :disabled="Boolean(apuracao.analise?.tanque_id)"
              class="w-full"
            />
          </UFormField>
          <p
            v-if="!tanqueItems(apuracao).length"
            class="mt-2 text-xs text-error"
          >
            Nenhum tanque em operação deste produto foi encontrado no terminal de
            {{ destino(apuracao) ? 'destino' : 'origem' }}.
          </p>
        </template>
      </div>

      <UAlert
        v-if="analiseNaOrdem(apuracao) && !apuracao.analise && !ordemEmOperacao"
        class="mt-5"
        color="warning"
        variant="subtle"
        icon="i-lucide-clock-3"
        title="Análise disponível na etapa Em operação"
        description="Avance a ordem pelo circuito. As temperaturas, a densidade e o cálculo da conversão serão liberados somente durante a operação."
      />

      <div
        v-else
        class="mt-5 rounded-lg border border-default bg-elevated/40 p-4"
      >
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div>
            <div class="flex items-center gap-2">
              <p class="font-medium">
                {{ analiseNaOrdem(apuracao) ? 'Análise da transferência' : 'Análise oficial do laboratório' }}
              </p>
              <UBadge
                v-if="analiseNaOrdem(apuracao)"
                color="primary"
                variant="subtle"
              >
                Informada nesta ordem
              </UBadge>
              <UBadge
                v-else-if="apuracao.medicao_laboratorio_id"
                color="success"
                variant="subtle"
              >
                Vinculada
              </UBadge>
            </div>
            <p class="mt-1 text-xs text-muted">
              {{ analiseNaOrdem(apuracao)
                ? 'Informe os três dados medidos na transferência. A densidade a 20 °C e o FCV são calculados pelo sistema.'
                : 'Os valores laboratoriais são preenchidos automaticamente e não podem ser alterados pelo operador.' }}
            </p>
          </div>
          <UButton
            v-if="!apuracao.analise && !analiseNaOrdem(apuracao)"
            icon="i-lucide-refresh-cw"
            color="neutral"
            variant="soft"
            size="sm"
            :loading="apuracao.medicao_carregando"
            @click="carregarMedicao(apuracao, true)"
          >
            Atualizar medição
          </UButton>
        </div>

        <div
          v-if="analiseNaOrdem(apuracao)"
          class="mt-4"
        >
          <div class="grid gap-4 md:grid-cols-5">
            <UFormField
              label="Temp. amostra"
              required
            >
              <UInput
                v-model="apuracao.temperatura_amostra"
                inputmode="decimal"
                :readonly="Boolean(apuracao.analise)"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Temp. CT"
              required
            >
              <UInput
                v-model="apuracao.temperatura_ct"
                inputmode="decimal"
                :readonly="Boolean(apuracao.analise)"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Dens. observada"
              required
            >
              <UInput
                v-model="apuracao.densidade_observada"
                inputmode="decimal"
                :readonly="Boolean(apuracao.analise)"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20 °C">
              <UInput
                v-model="apuracao.densidade_20c"
                readonly
                placeholder="Calculada"
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <UInput
                v-model="apuracao.fator_correcao"
                readonly
                placeholder="Calculado"
                class="w-full"
              />
            </UFormField>
          </div>
          <div
            v-if="!apuracao.analise"
            class="mt-3 flex justify-end"
          >
            <UButton
              icon="i-lucide-calculator"
              color="neutral"
              variant="soft"
              size="sm"
              :loading="apuracao.calculando"
              @click="calcularConversao(apuracao)"
            >
              Buscar FCV
            </UButton>
          </div>
          <p
            v-if="!apuracao.analise"
            class="mt-2 text-xs text-muted"
          >
            Aceita vírgula decimal. A densidade pode ser informada como 0,8320 ou 832.
          </p>
        </div>
        <div
          v-else-if="apuracao.medicao_carregando"
          class="mt-4 flex items-center gap-2 text-sm text-muted"
        >
          <UIcon
            name="i-lucide-loader-circle"
            class="size-4 animate-spin"
          />
          Buscando a medição aplicável…
        </div>
        <UAlert
          v-else-if="apuracao.medicao_erro"
          class="mt-4"
          color="warning"
          variant="subtle"
          icon="i-lucide-flask-conical-off"
          title="Medição não encontrada"
          :description="apuracao.medicao_erro"
        />
        <div
          v-else
          class="mt-4"
        >
          <p
            v-if="apuracao.medicao_data_hora"
            class="mb-3 text-xs text-muted"
          >
            Coletada em {{ new Date(apuracao.medicao_data_hora).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
            <template v-if="apuracao.medicao_validade_ate">
              · válida até {{ new Date(apuracao.medicao_validade_ate).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
            </template>
          </p>
          <div class="grid gap-4 md:grid-cols-5">
            <UFormField label="Temp. amostra">
              <UInput
                v-model="apuracao.temperatura_amostra"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. CT">
              <UInput
                v-model="apuracao.temperatura_ct"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="apuracao.densidade_observada"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20 °C">
              <UInput
                v-model="apuracao.densidade_20c"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <UInput
                v-model="apuracao.fator_correcao"
                readonly
                class="w-full"
              />
            </UFormField>
          </div>
        </div>
      </div>

      <div class="mt-5 grid gap-4 md:grid-cols-3">
        <UFormField
          v-if="destino(apuracao)"
          label="Seta (L)"
          required
        >
          <LitrosInput
            v-model="apuracao.valor_seta"
            signed
            step="0.001"
            :readonly="Boolean(apuracao.analise)"
            class="w-full"
          />
        </UFormField>
      </div>

      <div class="mt-5 grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-3">
        <div>
          <p class="text-xs text-muted">
            Origem ambiente
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(volumeOrigem(apuracao)) }} L
          </p>
        </div>
        <div v-if="destino(apuracao)">
          <p class="text-xs text-muted">
            Destino ambiente
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(apuracao.analise?.destino_ambiente ?? volumeDestinoAmbiente(apuracao)) }} L
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            {{ destino(apuracao) ? 'Destino a 20 °C' : 'Origem a 20 °C' }}
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(destino(apuracao) ? (apuracao.analise?.destino_20c ?? volumeApurado20(apuracao)) : (apuracao.analise?.origem_20c ?? volumeApurado20(apuracao))) }} L
          </p>
        </div>
      </div>

      <div
        v-if="!apuracao.analise && permiteRodas(apuracao)"
        class="mt-5 space-y-3"
      >
        <RecebimentoSobreRodas
          v-model="apuracao.parcelas_rodas"
          :movimentos="apuracao.movimentos"
          :total="volumeDestinoAmbiente(apuracao) ?? 0"
        />
        <UFormField
          v-if="apuracao.parcelas_rodas.length"
          label="Horário efetivo do recebimento (Brasília)"
          required
        >
          <UInput
            v-model="apuracao.recebimento_efetivo"
            type="datetime-local"
          />
        </UFormField>
      </div>
      <div
        v-if="!apuracao.analise && (!analiseNaOrdem(apuracao) || ordemEmOperacao)"
        class="mt-5 flex justify-end"
      >
        <UButton
          :loading="apuracao.salvando"
          icon="i-lucide-file-check"
          @click="emitir(apuracao)"
        >
          {{ analiseNaOrdem(apuracao) ? 'Emitir análise' : 'Emitir certificado' }}
        </UButton>
      </div>
      <div
        v-if="apuracao.analise && !apuracao.analise.tanque_id"
        class="mt-5 flex items-center justify-between gap-3 rounded-lg border border-warning/40 bg-warning/5 p-3"
      >
        <p class="text-sm text-warning">
          Certificado antigo sem movimentação vinculada ao estoque físico.
        </p>
        <UButton
          :loading="apuracao.salvando"
          color="warning"
          icon="i-lucide-package-minus"
          @click="regularizarEstoque(apuracao)"
        >
          Registrar baixa
        </UButton>
      </div>
      <div
        v-if="apuracao.analise"
        class="mt-3 flex justify-end"
      >
        <UButton
          color="error"
          variant="ghost"
          icon="i-lucide-ban"
          @click="solicitarCancelamento(apuracao.analise)"
        >
          Cancelar certificado
        </UButton>
      </div>
    </UCard>

    <UCard v-if="!pending && !apuracoes.length">
      <p class="text-sm text-muted">
        Esta ordem não possui compartimentos para apuração.
      </p>
    </UCard>

    <CancelarCertificadoModal
      v-model:open="cancelamentoOpen"
      :certificado="certificadoCancelamento"
      @cancelado="aoCancelarCertificado"
    />
  </div>
</template>
