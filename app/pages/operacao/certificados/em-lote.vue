<script setup lang="ts">
import { dataHojeSaoPaulo, dataHoraSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { volume20FromAmb } from '~/utils/conversao'
import { statusOrdemCircuito } from '~/utils/circuito'
import { mensagemDeErro } from '~/utils/erroApi'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'], key: route => route.fullPath })

type Ordem = Database['public']['Tables']['ordens']['Row']
type Movimento = Database['public']['Tables']['movimentacoes']['Row'] & {
  produtos?: { nome: string, nome_dois: string | null } | null
}
type Tanque = Pick<Database['public']['Tables']['tanques']['Row'], 'id' | 'referencia' | 'produto_id' | 'terminal_id'>
type Medicao = Database['public']['Tables']['temp_e_dens']['Row']
type VendaPendente = Ordem & {
  movimentacoes: Array<Pick<Movimento, 'id' | 'produto_id' | 'placa' | 'qtd_faturada' | 'saida_amb' | 'entrada_amb'> & {
    produtos: { nome: string, nome_dois: string | null } | null
  }> | null
  ordens_analises: Array<{
    movimentacao_id: string | null
    produto_id: string | null
    tipo_analise: string
    status: string
  }> | null
}
type Componente = {
  composicaoId: string
  produtoId: string
  produtoNome: string
  percentual: number
  ordem: number
  tanqueId: string | undefined
}
type Linha = {
  chave: string
  ordem: Ordem
  movimentos: Movimento[]
  produtoId: string
  produtoNome: string
  terminalId: string | null
  volumeAmbiente: number
  placas: string[]
  notasFiscais: string
  motorista: string | null
  transportadora: string | null
  medicao: Medicao | null
  medicaoErro: string | null
  tanqueId: string | undefined
  componentes: Componente[]
  modoComponentes: boolean
  emitido: number | null
  certificadoExistente: boolean
  erro: string | null
}

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const uuid = /^[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}$/i
const ids = [...new Set(String(route.query.ordens || '').split(',').filter(id => uuid.test(id)))].slice(0, 50)
const dataRetorno = typeof route.query.data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(route.query.data)
  ? route.query.data
  : null
const terminalRetorno = typeof route.query.terminal === 'string' && uuid.test(route.query.terminal)
  ? route.query.terminal
  : null
const origemCertificados = route.query.origem === 'certificados'
const voltar = origemCertificados
  ? { path: '/operacao/certificados', query: { data: dataRetorno, terminal: terminalRetorno } }
  : { path: '/circuito/visao-geral', query: dataRetorno ? { data: dataRetorno } : {} }
const dataSelecao = ref(dataRetorno || dataHojeSaoPaulo())
const terminalSelecao = ref<string | undefined>(terminalRetorno || auth.usuario?.terminalId || undefined)
const vendasMarcadas = ref<string[]>([])

const linhas = shallowRef<Linha[]>([])
const tanques = ref<Tanque[]>([])
const carregando = ref(false)
const carregamentoErro = ref<string | null>(null)
const emitindo = ref(false)
const confirmarAberto = ref(false)
const processados = ref(0)
const totalEmissao = ref(0)

const { data: terminaisSelecao } = await useAsyncData('cert-lote-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id,nome,ativo').order('nome')
  if (error) throw error
  return data
})

const opcoesTerminais = computed(() => (terminaisSelecao.value ?? [])
  .filter(terminal => terminal.ativo)
  .map(terminal => ({ label: terminal.nome, value: terminal.id })))

const { data: vendasPendentes, pending: buscandoVendas, error: erroVendas } = await useAsyncData(
  'cert-lote-vendas-pendentes',
  async () => {
    if (ids.length) return [] as VendaPendente[]
    let query = client.from('ordens').select(`
      id,n_controle,tipo,data_ordem,status_term_orig,status_term_dest,
      terminal_id,terminal_id_orig,terminal_id_dest,
      movimentacoes (id,produto_id,placa,qtd_faturada,saida_amb,entrada_amb,produtos(nome,nome_dois)),
      ordens_analises (movimentacao_id,produto_id,tipo_analise,status)
    `).eq('tipo', 'venda').eq('data_ordem', dataSelecao.value).order('n_controle')
    if (terminalSelecao.value) {
      query = query.or(`terminal_id.eq.${terminalSelecao.value},terminal_id_orig.eq.${terminalSelecao.value}`)
    }
    const { data, error } = await query
    if (error) throw error
    return ((data ?? []) as unknown as VendaPendente[]).filter((ordem) => {
      if (statusOrdemCircuito(ordem) !== '3') return false
      return (ordem.movimentacoes ?? []).some(movimento => !(ordem.ordens_analises ?? []).some(analise =>
        analise.status !== 'cancelada'
        && analise.tipo_analise === 'origem'
        && (analise.movimentacao_id === movimento.id
          || (movimento.produto_id != null && analise.produto_id === movimento.produto_id))
      ))
    })
  },
  { watch: [dataSelecao, terminalSelecao] }
)

function alterarVendaMarcada(id: string, marcada: unknown) {
  const novas = new Set(vendasMarcadas.value)
  if (marcada === true) {
    if (novas.size >= 50) {
      toast.add({ title: 'Selecione no máximo 50 vendas por vez.', color: 'warning' })
      return
    }
    novas.add(id)
  } else {
    novas.delete(id)
  }
  vendasMarcadas.value = [...novas]
}

function selecionarVendasVisiveis() {
  vendasMarcadas.value = (vendasPendentes.value ?? []).slice(0, 50).map(ordem => ordem.id)
}

function conferirVendasMarcadas() {
  if (!vendasMarcadas.value.length) return
  if (vendasMarcadas.value.length > 50) {
    toast.add({ title: 'Selecione no máximo 50 vendas por vez.', color: 'warning' })
    return
  }
  return navigateTo({
    path: '/operacao/certificados/em-lote',
    query: {
      ordens: vendasMarcadas.value.join(','),
      data: dataSelecao.value,
      terminal: terminalSelecao.value,
      origem: origemCertificados ? 'certificados' : undefined
    }
  })
}

watch([dataSelecao, terminalSelecao], () => {
  vendasMarcadas.value = []
})

function placasMovimento(valor: string[] | string | null) {
  if (Array.isArray(valor)) return valor.filter(Boolean)
  if (typeof valor !== 'string') return []
  return valor.split(/\s*[/,;]\s*/).map(item => item.trim()).filter(Boolean)
}

function opcoesTanque(produtoId: string, terminalId: string | null) {
  return tanques.value
    .filter(tanque => tanque.produto_id === produtoId && tanque.terminal_id === terminalId)
    .map(tanque => ({ label: tanque.referencia, value: tanque.id }))
}

function selecionarTanque(linha: Linha, tanqueId: string | undefined, componente?: Componente) {
  if (componente) componente.tanqueId = tanqueId
  else linha.tanqueId = tanqueId
  triggerRef(linhas)
}

function motivosPendencia(linha: Linha) {
  const motivos: string[] = []
  if (linha.certificadoExistente) return motivos
  if (linha.ordem.tipo !== 'venda') motivos.push('Somente vendas entram nesta rotina.')
  if (!linha.produtoId) motivos.push('Produto não definido na movimentação.')
  if (statusOrdemCircuito(linha.ordem) !== '3') motivos.push('A ordem precisa estar Em operação.')
  if (!linha.terminalId || (terminalRetorno && linha.terminalId !== terminalRetorno)) {
    motivos.push('Terminal de origem diferente do selecionado.')
  }
  if (linha.volumeAmbiente <= 0) motivos.push('Volume ambiente inválido.')
  if (!linha.medicao || Number(linha.medicao.fator_correcao) <= 0 || Number(linha.medicao.densidade_20c) <= 0) {
    motivos.push(linha.medicaoErro || 'Falta medição oficial válida para esta venda.')
  }
  if (linha.modoComponentes && linha.componentes.length < 2) {
    motivos.push('Composição do produto incompleta para este terminal.')
  }
  if (linha.componentes.length) {
    for (const componente of linha.componentes) {
      if (!componente.tanqueId) motivos.push('Selecione o tanque de cada componente.')
    }
  } else if (!linha.modoComponentes && !linha.tanqueId) {
    motivos.push('Selecione o tanque de origem.')
  }
  return [...new Set(motivos)]
}

const prontas = computed(() => linhas.value.filter(linha => !linha.certificadoExistente && !motivosPendencia(linha).length))
const concluidas = computed(() => linhas.value.filter(linha => linha.certificadoExistente).length)

async function carregar() {
  if (!ids.length) return
  carregando.value = true
  carregamentoErro.value = null
  try {
    const [ordensResult, movimentosResult, analisesResult, tanquesResult, composicoesResult] = await Promise.all([
      client.from('ordens').select('*').in('id', ids),
      client.from('movimentacoes').select('*, produtos(nome,nome_dois)').in('ordem_id', ids).order('n_compartimento'),
      client.from('ordens_analises').select('id,ordem_id,produto_id,movimentacao_id,numero_controle,status,tipo_analise').in('ordem_id', ids).neq('status', 'cancelada'),
      client.from('tanques').select('id,referencia,produto_id,terminal_id').eq('status', 'Em operação').order('referencia'),
      client.from('produto_composicoes').select('*').eq('ativo', true).order('vigencia_inicio', { ascending: false })
    ])
    for (const result of [ordensResult, movimentosResult, analisesResult, tanquesResult, composicoesResult]) {
      if (result.error) throw result.error
    }

    const ordens = ordensResult.data ?? []
    const movimentos = (movimentosResult.data ?? []) as unknown as Movimento[]
    const analises = analisesResult.data ?? []
    tanques.value = (tanquesResult.data ?? []) as Tanque[]
    const composicoes = composicoesResult.data ?? []
    const terminaisIds = [...new Set(ordens.flatMap(ordem => [ordem.terminal_id_orig, ordem.terminal_id]).filter((id): id is string => Boolean(id)))]
    const [terminaisResult, itensResult] = await Promise.all([
      terminaisIds.length
        ? client.from('terminais').select('id,modo_produtos_compostos').in('id', terminaisIds)
        : Promise.resolve({ data: [], error: null }),
      composicoes.length
        ? client.from('produto_composicao_itens').select('*').in('composicao_id', composicoes.map(item => item.id)).order('ordem')
        : Promise.resolve({ data: [], error: null })
    ])
    if (terminaisResult.error) throw terminaisResult.error
    if (itensResult.error) throw itensResult.error

    const componenteIds = [...new Set((itensResult.data ?? []).map(item => item.componente_produto_id))]
    const componentesProdutosResult = componenteIds.length
      ? await client.from('produtos').select('id,nome,nome_dois').in('id', componenteIds)
      : { data: [], error: null }
    if (componentesProdutosResult.error) throw componentesProdutosResult.error

    const placas = [...new Set(movimentos.flatMap(movimento => placasMovimento(movimento.placa)))]
    const veiculosResult = placas.length
      ? await client.from('veiculos').select('id,placa,transportadora_id').in('placa', placas)
      : { data: [], error: null }
    if (veiculosResult.error) throw veiculosResult.error
    const veiculos = veiculosResult.data ?? []
    const conjuntosResult = veiculos.length
      ? await client.from('conjuntos').select('cavalo_id,motorista_id').in('cavalo_id', veiculos.map(item => item.id)).order('updated_at', { ascending: false })
      : { data: [], error: null }
    if (conjuntosResult.error) throw conjuntosResult.error
    const conjuntos = conjuntosResult.data ?? []
    const motoristaIds = [...new Set([...movimentos.map(item => item.motorista_id), ...conjuntos.map(item => item.motorista_id)].filter((id): id is string => Boolean(id)))]
    const motoristasResult = motoristaIds.length
      ? await client.from('motoristas').select('id,nome,nome_dois,transportadora_id').in('id', motoristaIds)
      : { data: [], error: null }
    if (motoristasResult.error) throw motoristasResult.error
    const motoristas = motoristasResult.data ?? []
    const transportadoraIds = [...new Set([
      ...movimentos.map(item => item.transportadora_id),
      ...veiculos.map(item => item.transportadora_id),
      ...motoristas.map(item => item.transportadora_id)
    ].filter((id): id is string => Boolean(id)))]
    const transportadorasResult = transportadoraIds.length
      ? await client.from('transportadoras').select('id,nome,nome_dois').in('id', transportadoraIds)
      : { data: [], error: null }
    if (transportadorasResult.error) throw transportadorasResult.error
    const transportadoras = transportadorasResult.data ?? []

    const preparadas: Linha[] = []
    for (const ordem of ordens) {
      const grupos = new Map<string, Movimento[]>()
      for (const movimento of movimentos.filter(item => item.ordem_id === ordem.id)) {
        const chave = movimento.produto_id || movimento.id
        grupos.set(chave, [...(grupos.get(chave) ?? []), movimento])
      }
      for (const grupo of grupos.values()) {
        const primeiro = grupo[0]!
        const produtoId = primeiro.produto_id || ''
        const terminalId = primeiro.terminal_orig_id || ordem.terminal_id_orig || ordem.terminal_id
        const placasGrupo = [...new Set(grupo.flatMap(item => placasMovimento(item.placa)))]
        const cavalo = veiculos.find(item => item.placa === placasGrupo[0])
        const conjunto = conjuntos.find(item => item.cavalo_id === cavalo?.id)
        const motoristaId = primeiro.motorista_id || conjunto?.motorista_id
        const motorista = motoristas.find(item => item.id === motoristaId)
        const transportadoraId = primeiro.transportadora_id || cavalo?.transportadora_id || motorista?.transportadora_id
        const transportadora = transportadoras.find(item => item.id === transportadoraId)
        const modo = terminaisResult.data?.find(item => item.id === terminalId)?.modo_produtos_compostos
        const hoje = dataHojeSaoPaulo()
        const composicao = modo === 'componentes_separados'
          ? composicoes.find(item => item.produto_id === produtoId && item.vigencia_inicio <= hoje
            && (!item.vigencia_fim || item.vigencia_fim >= hoje))
          : null
        const componentes = (itensResult.data ?? [])
          .filter(item => item.composicao_id === composicao?.id)
          .map((item) => {
            const opcoes = opcoesTanque(item.componente_produto_id, terminalId)
            return {
              composicaoId: item.composicao_id,
              produtoId: item.componente_produto_id,
              produtoNome: componentesProdutosResult.data?.find(produto => produto.id === item.componente_produto_id)?.nome_dois
                || componentesProdutosResult.data?.find(produto => produto.id === item.componente_produto_id)?.nome
                || 'Componente',
              percentual: Number(item.percentual),
              ordem: item.ordem,
              tanqueId: opcoes.length === 1 ? opcoes[0]?.value : undefined
            }
          })
        const opcoes = opcoesTanque(produtoId, terminalId)
        const existente = analises.find(item => item.ordem_id === ordem.id && item.tipo_analise === 'origem'
          && (item.produto_id === produtoId || grupo.some(movimento => movimento.id === item.movimentacao_id)))
        preparadas.push({
          chave: `${ordem.id}:${produtoId || primeiro.id}`,
          ordem,
          movimentos: grupo,
          produtoId,
          produtoNome: primeiro.produtos?.nome_dois || primeiro.produtos?.nome || 'Produto',
          terminalId,
          volumeAmbiente: grupo.reduce((total, movimento) => total + Number(movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0), 0),
          placas: placasGrupo,
          notasFiscais: [...new Set(grupo.map(item => item.nota_fiscal).filter(Boolean))].join(' / '),
          motorista: motorista?.nome_dois || motorista?.nome || null,
          transportadora: transportadora?.nome_dois || transportadora?.nome || null,
          medicao: null,
          medicaoErro: null,
          tanqueId: opcoes.length === 1 ? opcoes[0]?.value : undefined,
          componentes,
          modoComponentes: modo === 'componentes_separados' && Boolean(composicao),
          emitido: existente?.numero_controle ?? null,
          certificadoExistente: Boolean(existente),
          erro: null
        })
      }
    }

    await Promise.all(preparadas.filter(linha => !linha.certificadoExistente && linha.ordem.tipo === 'venda').map(async (linha) => {
      try {
        const { data: medicoes, error } = await client.rpc('buscar_medicao_laboratorio', {
          p_ordem_id: linha.ordem.id,
          p_movimentacao_id: linha.movimentos[0]!.id,
          p_tipo_analise: 'origem',
          p_momento: new Date().toISOString()
        })
        if (error) throw error
        linha.medicao = (medicoes?.[0] ?? null) as Medicao | null
      } catch (error) {
        linha.medicaoErro = mensagemDeErro(error, 'Não foi possível consultar a medição oficial.')
      }
    }))
    linhas.value = preparadas.sort((a, b) => (a.ordem.n_controle ?? 0) - (b.ordem.n_controle ?? 0))
  } catch (error) {
    carregamentoErro.value = mensagemDeErro(error, 'Não foi possível carregar as vendas selecionadas.')
  } finally {
    carregando.value = false
  }
}

async function emitirProntas() {
  confirmarAberto.value = false
  if (emitindo.value) return
  emitindo.value = true
  processados.value = 0
  let sucessos = 0
  let falhas = 0
  const fila = [...prontas.value]
  totalEmissao.value = fila.length
  for (const linha of fila) {
    try {
      const { data: ordemAtual, error: ordemErro } = await client.from('ordens').select('*').eq('id', linha.ordem.id).single()
      if (ordemErro) throw ordemErro
      if (ordemAtual.tipo !== 'venda' || statusOrdemCircuito(ordemAtual) !== '3') {
        throw new Error('A ordem não está mais Em operação.')
      }
      const { data: movimentosAtuais, error: movimentosErro } = await client.from('movimentacoes')
        .select('id,qtd_faturada,saida_amb,entrada_amb,terminal_orig_id')
        .eq('ordem_id', linha.ordem.id)
        .eq('produto_id', linha.produtoId)
      if (movimentosErro) throw movimentosErro
      const volumeAtual = (movimentosAtuais ?? []).reduce((total, movimento) =>
        total + Number(movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0), 0)
      if (movimentosAtuais?.length !== linha.movimentos.length
        || movimentosAtuais.some(movimento => !linha.movimentos.some(original => original.id === movimento.id))
        || volumeAtual !== linha.volumeAmbiente
        || movimentosAtuais.some(movimento => movimento.terminal_orig_id && movimento.terminal_orig_id !== linha.terminalId)) {
        throw new Error('A movimentação mudou. Atualize a conferência antes de emitir.')
      }
      const { data: existentes, error: existenteErro } = await client.from('ordens_analises')
        .select('numero_controle').eq('ordem_id', linha.ordem.id).eq('produto_id', linha.produtoId)
        .eq('tipo_analise', 'origem').neq('status', 'cancelada').limit(1)
      if (existenteErro) throw existenteErro
      if (existentes?.length) {
        linha.emitido = existentes[0]!.numero_controle
        linha.certificadoExistente = true
        triggerRef(linhas)
        continue
      }
      const { data: medicoes, error: medicaoErro } = await client.rpc('buscar_medicao_laboratorio', {
        p_ordem_id: linha.ordem.id,
        p_movimentacao_id: linha.movimentos[0]!.id,
        p_tipo_analise: 'origem',
        p_momento: new Date().toISOString()
      })
      if (medicaoErro) throw medicaoErro
      const medicao = (medicoes?.[0] ?? null) as Medicao | null
      if (!medicao || medicao.id !== linha.medicao?.id) {
        throw new Error('A medição mudou ou venceu. Atualize a conferência antes de emitir.')
      }
      const fcv = Number(medicao.fator_correcao)
      const volume20 = Math.round(volume20FromAmb(linha.volumeAmbiente, fcv))
      if (!Number.isFinite(volume20) || volume20 <= 0) throw new Error('Volume a 20 °C inválido.')
      const agora = new Date()
      const componentesEstoque = linha.componentes.map(componente => ({
        composicao_id: componente.composicaoId,
        produto_id: componente.produtoId,
        percentual: componente.percentual,
        ordem: componente.ordem,
        tanque_id: componente.tanqueId,
        medicao_laboratorio_id: medicao.id,
        fator_correcao: fcv,
        densidade_20c: null
      }))
      const primeiro = linha.movimentos[0]!
      const { data: certificado, error } = await client.from('ordens_analises').insert({
        tipo_analise: 'origem',
        status: 'concluida',
        terminal_id: linha.terminalId,
        movimentacao_id: primeiro.id,
        ordem_id: linha.ordem.id,
        n_compartimento: linha.movimentos.length === 1 ? primeiro.n_compartimento : null,
        usuario_id: auth.usuario?.id || null,
        produto_id: linha.produtoId,
        produto_nome: linha.produtoNome,
        transportadora: linha.transportadora,
        motorista: linha.motorista,
        notas_fiscais: linha.notasFiscais || null,
        placa_cavalo: linha.placas[0] || null,
        carreta1: linha.placas[1] || null,
        carreta2: linha.placas[2] || null,
        medicao_laboratorio_id: medicao.id,
        temperatura_amostra: medicao.temp_amostra,
        densidade_observada: medicao.densid_obs,
        temperatura_ct: medicao.temp_ct,
        densidade_20c: medicao.densidade_20c,
        fator_correcao: fcv,
        origem_ambiente: linha.volumeAmbiente,
        origem_20c: volume20,
        destino_ambiente: null,
        destino_20c: null,
        capacidade_aferida: null,
        valor_seta: null,
        acao_seta: null,
        analise_concluida: true,
        data_analise: dataHojeSaoPaulo(agora),
        hora_analise: dataHoraSaoPaulo(agora.toISOString()).slice(11, 19),
        tipo_operacao: primeiro.tipo_op,
        tanque_id: componentesEstoque[0]?.tanque_id || linha.tanqueId,
        componentes_estoque: componentesEstoque
      }).select('numero_controle').single()
      if (error) throw error
      linha.emitido = certificado.numero_controle
      linha.certificadoExistente = true
      linha.erro = null
      sucessos++
    } catch (error) {
      linha.erro = mensagemDeErro(error, 'Não foi possível emitir este certificado.')
      falhas++
    } finally {
      processados.value++
      triggerRef(linhas)
    }
  }
  emitindo.value = false
  toast.add({
    title: `${sucessos} certificado(s) emitido(s)${falhas ? ` · ${falhas} pendente(s)` : ''}`,
    color: falhas ? 'warning' : 'success'
  })
}

onMounted(carregar)
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Certificados de vendas em lote
        </h1>
        <p class="text-sm text-muted mt-1">
          Confira cada venda. A emissão cria um certificado individual por ordem e produto.
        </p>
      </div>
      <UButton
        :to="voltar"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        {{ origemCertificados ? 'Voltar aos certificados' : 'Voltar ao Kanban' }}
      </UButton>
    </div>

    <template v-if="!ids.length">
      <UCard>
        <div class="grid gap-3 md:grid-cols-2">
          <UFormField label="Data das vendas">
            <UInput
              v-model="dataSelecao"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="terminalSelecao"
              :items="opcoesTerminais"
              value-key="value"
              placeholder="Selecione o terminal"
              class="w-full"
            />
          </UFormField>
        </div>
      </UCard>
      <UAlert
        v-if="erroVendas"
        color="error"
        :title="mensagemDeErro(erroVendas, 'Não foi possível carregar as vendas pendentes.')"
      />
      <UCard v-else>
        <div class="flex flex-wrap items-center justify-between gap-3 mb-4">
          <div>
            <h2 class="font-semibold">
              Vendas em operação sem certificado
            </h2>
            <p class="text-sm text-muted">
              Marque até 50 vendas e confira tanques e medições antes de emitir.
            </p>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <UBadge
              color="primary"
              variant="subtle"
            >
              {{ vendasMarcadas.length }} selecionada(s)
            </UBadge>
            <UButton
              size="sm"
              variant="soft"
              color="neutral"
              :disabled="!vendasPendentes?.length || buscandoVendas"
              @click="selecionarVendasVisiveis"
            >
              Selecionar até 50
            </UButton>
            <UButton
              size="sm"
              :disabled="!vendasMarcadas.length || buscandoVendas"
              @click="conferirVendasMarcadas"
            >
              Conferir {{ vendasMarcadas.length }} para emissão
            </UButton>
          </div>
        </div>
        <p
          v-if="buscandoVendas"
          class="text-sm text-muted"
        >
          Carregando vendas…
        </p>
        <p
          v-else-if="!vendasPendentes?.length"
          class="text-sm text-muted"
        >
          Nenhuma venda em operação sem certificado para esta data e terminal.
        </p>
        <div
          v-else
          class="flex flex-col divide-y divide-default"
        >
          <label
            v-for="ordem in vendasPendentes"
            :key="ordem.id"
            class="flex items-center gap-3 py-3 cursor-pointer"
          >
            <UCheckbox
              :model-value="vendasMarcadas.includes(ordem.id)"
              :aria-label="`Selecionar venda #${ordem.n_controle}`"
              @update:model-value="alterarVendaMarcada(ordem.id, $event)"
            />
            <span class="min-w-0 text-sm">
              <span class="font-semibold">#{{ ordem.n_controle }}</span>
              · {{ ordem.movimentacoes?.[0]?.produtos?.nome_dois || ordem.movimentacoes?.[0]?.produtos?.nome || 'Produto' }}
              · {{ litros((ordem.movimentacoes ?? []).reduce((soma, movimento) => soma + Number(movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0), 0)) }} L
              <span class="text-muted">· {{ placasMovimento(ordem.movimentacoes?.[0]?.placa ?? null).join(' / ') || 'Sem placa' }}</span>
            </span>
          </label>
        </div>
      </UCard>
    </template>
    <UAlert
      v-else-if="carregamentoErro"
      color="error"
      :title="carregamentoErro"
    />
    <div
      v-else-if="carregando"
      class="text-sm text-muted"
    >
      Conferindo ordens, tanques e medições oficiais…
    </div>
    <template v-else>
      <UCard>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div class="flex flex-wrap gap-2">
            <UBadge
              color="primary"
              variant="subtle"
            >
              {{ linhas.length }} produto(s)
            </UBadge>
            <UBadge
              color="success"
              variant="subtle"
            >
              {{ prontas.length }} pronto(s)
            </UBadge>
            <UBadge
              color="neutral"
              variant="subtle"
            >
              {{ concluidas }} emitido(s)
            </UBadge>
          </div>
          <div class="flex gap-2">
            <UButton
              variant="soft"
              color="neutral"
              icon="i-lucide-refresh-cw"
              :disabled="emitindo"
              @click="carregar"
            >
              Atualizar conferência
            </UButton>
            <UButton
              icon="i-lucide-files"
              :disabled="!prontas.length || emitindo"
              :loading="emitindo"
              @click="confirmarAberto = true"
            >
              Emitir {{ prontas.length }} pronto(s)
            </UButton>
          </div>
        </div>
        <p
          v-if="emitindo"
          class="text-sm text-muted mt-3"
        >
          Processados {{ processados }} de {{ totalEmissao }}.
        </p>
      </UCard>

      <UCard v-if="!linhas.length">
        Nenhuma venda encontrada entre as ordens selecionadas.
      </UCard>
      <UCard
        v-for="linha in linhas"
        :key="linha.chave"
      >
        <div class="flex flex-col gap-4">
          <div class="flex flex-wrap items-start justify-between gap-2">
            <div>
              <h2 class="font-semibold">
                Ordem #{{ linha.ordem.n_controle }} · {{ linha.produtoNome }}
              </h2>
              <p class="text-sm text-muted">
                {{ linha.placas.join(' / ') || 'Sem placa' }} · {{ litros(linha.volumeAmbiente) }} L ambiente
              </p>
            </div>
            <div class="flex items-center gap-2">
              <UBadge
                :color="linha.certificadoExistente ? 'success' : motivosPendencia(linha).length ? 'warning' : 'primary'"
                variant="subtle"
              >
                {{ linha.certificadoExistente ? (linha.emitido ? `Certificado #${linha.emitido}` : 'Certificado emitido') : motivosPendencia(linha).length ? 'Pendente' : 'Pronto' }}
              </UBadge>
              <UButton
                size="xs"
                variant="ghost"
                :to="`/operacao/certificados/ordem/${linha.ordem.id}?movimentacao=${linha.movimentos[0]?.id}`"
              >
                Abrir detalhe
              </UButton>
            </div>
          </div>
          <div class="grid gap-3 md:grid-cols-3 text-sm">
            <div><span class="text-muted">Medição oficial:</span> {{ linha.medicao ? `FCV ${linha.medicao.fator_correcao} · ${new Date(linha.medicao.data_hora_medicao).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })}` : 'Não encontrada' }}</div>
            <div><span class="text-muted">Volume a 20 °C:</span> {{ linha.medicao ? `${litros(Math.round(volume20FromAmb(linha.volumeAmbiente, Number(linha.medicao.fator_correcao))))} L` : '—' }}</div>
            <div><span class="text-muted">NF:</span> {{ linha.notasFiscais || '—' }}</div>
          </div>
          <div
            v-if="!linha.certificadoExistente && linha.componentes.length"
            class="grid gap-3 md:grid-cols-2"
          >
            <UFormField
              v-for="componente in linha.componentes"
              :key="componente.produtoId"
              :label="`${componente.produtoNome} (${componente.percentual}%)`"
              required
            >
              <USelect
                :model-value="componente.tanqueId"
                :items="opcoesTanque(componente.produtoId, linha.terminalId)"
                placeholder="Selecione o tanque"
                class="w-full"
                @update:model-value="selecionarTanque(linha, $event, componente)"
              />
            </UFormField>
          </div>
          <UFormField
            v-else-if="!linha.certificadoExistente && !linha.modoComponentes"
            label="Tanque de origem"
            required
          >
            <USelect
              :model-value="linha.tanqueId"
              :items="opcoesTanque(linha.produtoId, linha.terminalId)"
              placeholder="Selecione o tanque"
              class="w-full md:max-w-sm"
              @update:model-value="selecionarTanque(linha, $event)"
            />
          </UFormField>
          <UAlert
            v-if="motivosPendencia(linha).length"
            color="warning"
            :title="motivosPendencia(linha).join(' ')"
          />
          <UAlert
            v-if="linha.erro"
            color="error"
            :title="linha.erro"
          />
        </div>
      </UCard>
    </template>

    <UModal
      v-model:open="confirmarAberto"
      title="Confirmar emissão em lote"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <p>Serão emitidos {{ prontas.length }} certificados individuais. Cada venda será validada novamente; falhas ficarão pendentes e não impedirão as demais.</p>
          <div class="flex justify-end gap-2">
            <UButton
              variant="ghost"
              color="neutral"
              @click="confirmarAberto = false"
            >
              Cancelar
            </UButton>
            <UButton
              :disabled="!prontas.length"
              @click="emitirProntas"
            >
              Confirmar emissão
            </UButton>
          </div>
        </div>
      </template>
    </UModal>
  </div>
</template>
