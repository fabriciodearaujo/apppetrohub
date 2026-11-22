<script setup lang="ts">
import type { Database } from '~/types/database.types'
import {
  TIPOS_CACL,
  colorStatusCacl,
  dataBr,
  deslocarDiaISO,
  diaSeguinteISO,
  diffVolumes,
  labelStatusCacl,
  numOrNull
} from '~/utils/operacao'
import { volume20CaclFromAmb } from '~/utils/conversao'
import { mensagemDeErro } from '~/utils/erroApi'
import { litros } from '~/utils/estoque'
import { dataHojeSaoPaulo, dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'
import { intervaloDiaOperacional } from '~/utils/extratoTanque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()
const { lookupCacl } = useConversao()
const buscandoFcv = ref<'inicial' | 'final' | null>(null)
const buscandoArqueacao = reactive<Record<FaseMedicao, boolean>>({ inicial: false, final: false })

type FaseMedicao = 'inicial' | 'final'

const arqueacao = reactive<Record<FaseMedicao, {
  automatico: boolean
  erro: string
  semTabela: boolean
}>>({
  inicial: { automatico: false, erro: '', semTabela: false },
  final: { automatico: false, erro: '', semTabela: false }
})

const timersArqueacao: Partial<Record<FaseMedicao, ReturnType<typeof setTimeout>>> = {}
const consultasArqueacao: Record<FaseMedicao, number> = { inicial: 0, final: 0 }

type Cacl = Database['public']['Tables']['cacl']['Row']

const dataFiltro = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const statusFiltro = ref<string | undefined>()
const open = ref(false)
const salvando = ref(false)
const erroFormulario = ref('')
const etapaSalvamento = ref('')
const acaoEmissao = ref(false)
const consultasPendentes = computed(() => buscandoAbertura.value || !!buscandoFcv.value || buscandoArqueacao.inicial || buscandoArqueacao.final)

function avisarFormulario(mensagem: string) {
  erroFormulario.value = mensagem
  toast.add({ title: mensagem, color: 'warning' })
}
const editId = ref<string | null>(null)
const aberturaHerdada = ref<Cacl | null>(null)
const aberturaManual = ref(false)
const buscandoAbertura = ref(false)
const avisoAbertura = ref('')
let consultaAbertura = 0

const form = reactive({
  data: dataHojeSaoPaulo(),
  tipo: 'verificacao',
  status: 'pendente',
  produto_id: undefined as string | undefined,
  tanque_id: undefined as string | undefined,
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  horario_inicial: '',
  altura_total_cm_inicial: '',
  volume_ambiente_inicial: '',
  volume_20_inicial: '',
  temperatura_tanque_inicial: '',
  densidade_observada_inicial: '',
  temperatura_amostra_inicial: '',
  densidade_20_inicial: '',
  fator_correcao_inicial: '',
  volume_agua_inicial: '',
  horario_final: '',
  altura_total_cm_final: '',
  volume_ambiente_final: '',
  volume_20_final: '',
  temperatura_tanque_final: '',
  densidade_observada_final: '',
  temperatura_amostra_final: '',
  densidade_20_final: '',
  fator_correcao_final: '',
  volume_agua_final: '',
  observacoes: ''
})

const dataAbertura = computed(() => diaSeguinteISO(form.data))

const { data: terminais } = await useAsyncData('op-cacl-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('op-cacl-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, tabela_alcool, ativo')
    .order('nome')
  if (error) throw error
  return data
})

async function buscarFcv(fase: 'inicial' | 'final') {
  if (fase === 'inicial' && aberturaHerdada.value) return
  const tempAmostra = numOrNull(fase === 'inicial' ? form.temperatura_amostra_inicial : form.temperatura_amostra_final)
  const tempTanque = numOrNull(fase === 'inicial' ? form.temperatura_tanque_inicial : form.temperatura_tanque_final)
  const dens = numOrNull(fase === 'inicial' ? form.densidade_observada_inicial : form.densidade_observada_final)
  if (tempAmostra == null || tempTanque == null || dens == null) {
    toast.add({ title: 'Informe temperatura do tanque, temperatura da amostra e densidade observada.', color: 'warning' })
    return
  }
  buscandoFcv.value = fase
  try {
    const prod = produtos.value?.find(x => x.id === form.produto_id)
    if (!prod || !form.produto_id) throw new Error('Selecione o produto do CACL.')
    const r = await lookupCacl(
      form.produto_id,
      tempAmostra,
      dens,
      tempTanque
    )
    if (fase === 'inicial' && aberturaHerdada.value) return
    if (fase === 'inicial') {
      form.densidade_20_inicial = String(r.dens20)
      form.fator_correcao_inicial = String(r.fcv)
      const amb = numOrNull(form.volume_ambiente_inicial)
      if (amb != null) form.volume_20_inicial = String(volume20CaclFromAmb(amb, r.fcv))
    } else {
      form.densidade_20_final = String(r.dens20)
      form.fator_correcao_final = String(r.fcv)
      const amb = numOrNull(form.volume_ambiente_final)
      if (amb != null) form.volume_20_final = String(volume20CaclFromAmb(amb, r.fcv))
    }
    toast.add({ title: `FCV ${r.fcv}${r.coeficiente == null ? '' : ` · coef. ${r.coeficiente}`} · dens20 ${r.dens20} (${r.fonte})`, color: 'success' })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro no lookup', color: 'error' })
  } finally {
    buscandoFcv.value = null
  }
}

const { data: tanques } = await useAsyncData('op-cacl-tanques', async () => {
  const { data, error } = await client
    .from('tanques')
    .select('id, referencia, produto_id, terminal_id, status')
    .eq('status', 'Em operação')
    .order('referencia')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('op-cacl-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, error: erroLista, refresh } = await useAsyncData(
  'operacao-cacl',
  async () => {
    let q = client
      .from('cacl')
      .select('*')
      .or(`data.eq.${dataFiltro.value},status.eq.pendente,status.eq.aguardando`)
      .order('data', { ascending: false })
      .order('numero_controle', { ascending: false })
      .limit(150)

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    if (statusFiltro.value) q = q.eq('status', statusFiltro.value)

    const { data, error } = await q
    if (error) throw error
    return data as Cacl[]
  },
  { watch: [dataFiltro, terminalId, statusFiltro] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const tanqueItems = computed(() => {
  const list = tanques.value ?? []
  const filtrados = form.terminal_id ? list.filter(t => t.terminal_id === form.terminal_id) : list
  return filtrados.map(t => ({ label: t.referencia, value: t.id }))
})
const statusItems = [
  { label: 'Pendente', value: 'pendente' },
  { label: 'Aguardando', value: 'aguardando' },
  { label: 'Emitido', value: 'emitido' },
  { label: 'Cancelado', value: 'cancelado' }
]

watch(() => form.tanque_id, (id) => {
  const t = tanques.value?.find(x => x.id === id)
  if (t?.produto_id) form.produto_id = t.produto_id
})

function limparAbertura() {
  form.horario_inicial = ''
  form.altura_total_cm_inicial = ''
  form.volume_ambiente_inicial = ''
  form.volume_20_inicial = ''
  form.temperatura_tanque_inicial = ''
  form.densidade_observada_inicial = ''
  form.temperatura_amostra_inicial = ''
  form.densidade_20_inicial = ''
  form.fator_correcao_inicial = ''
  form.volume_agua_inicial = ''
}

async function carregarAberturaAnterior() {
  const atual = ++consultaAbertura
  aberturaHerdada.value = null
  avisoAbertura.value = ''
  buscandoAbertura.value = false
  if (!open.value || editId.value || aberturaManual.value) return
  limparAbertura()
  if (!form.data || !form.tanque_id || !form.terminal_id) return

  const tanqueId = form.tanque_id
  const terminalIdSelecionado = form.terminal_id
  const dataAnterior = deslocarDiaISO(form.data, -1)
  buscandoAbertura.value = true
  try {
    const { data: anterior, error } = await client.from('cacl').select('*')
      .eq('tanque_id', tanqueId)
      .eq('terminal_id', terminalIdSelecionado)
      .lt('data', form.data)
      .eq('status', 'emitido')
      .order('data', { ascending: false })
      .order('horario_final', { ascending: false })
      .limit(1)
      .maybeSingle()
    if (error) throw error
    if (atual !== consultaAbertura) return
    if (!anterior) {
      avisoAbertura.value = 'Não há fechamento anterior emitido para este tanque. Informe a abertura manualmente.'
      return
    }
    const tanque = tanques.value?.find(item => item.id === tanqueId)
    if (anterior.produto_id !== tanque?.produto_id) {
      avisoAbertura.value = 'O produto do tanque mudou desde o fechamento anterior. Confira a abertura manualmente.'
      return
    }
    if (anterior.volume_ambiente_final == null || anterior.volume_20_final == null || !anterior.horario_final) {
      avisoAbertura.value = 'O fechamento anterior está incompleto. Confira a abertura manualmente.'
      return
    }

    const { data: movimentos, error: erroMovimentos } = await client.from('movimentacoes_tanque')
      .select('id')
      .eq('tanque_id', tanqueId)
      .is('cacl_id', null)
      .gt('data_mov', `${anterior.data}T${anterior.horario_final.slice(0, 8)}-03:00`)
      .lt('data_mov', intervaloDiaOperacional(form.data).inicio)
      .limit(1)
    if (erroMovimentos) throw erroMovimentos
    if (atual !== consultaAbertura) return
    if (movimentos?.length) {
      avisoAbertura.value = 'Há movimentações após o último fechamento. Confira os dias pendentes antes de herdar a abertura.'
      return
    }
    if (anterior.data !== dataAnterior) {
      avisoAbertura.value = `Último fechamento: ${dataBr(anterior.data)}. Sem movimentações registradas nos dias intermediários; a continuidade será validada novamente na emissão.`
    }
    // Cópia do registro emitido: não consulta novamente arqueação nem recalcula o FCV.
    aberturaHerdada.value = anterior
    consultasArqueacao.inicial++
    if (timersArqueacao.inicial) clearTimeout(timersArqueacao.inicial)
    const s = (v: number | null) => v == null ? '' : String(v)
    Object.assign(form, {
      horario_inicial: anterior.horario_inicial?.slice(0, 5) || '',
      altura_total_cm_inicial: s(anterior.altura_total_cm_final),
      volume_ambiente_inicial: s(anterior.volume_ambiente_final),
      volume_20_inicial: s(anterior.volume_20_final),
      temperatura_tanque_inicial: s(anterior.temperatura_tanque_final),
      densidade_observada_inicial: s(anterior.densidade_observada_final),
      temperatura_amostra_inicial: s(anterior.temperatura_amostra_final),
      densidade_20_inicial: s(anterior.densidade_20_final),
      fator_correcao_inicial: s(anterior.fator_correcao_final),
      volume_agua_inicial: s(anterior.volume_agua_final)
    })
  } catch (e) {
    if (atual === consultaAbertura) {
      avisoAbertura.value = e instanceof Error ? e.message : 'Não foi possível consultar o fechamento anterior.'
    }
  } finally {
    if (atual === consultaAbertura) buscandoAbertura.value = false
  }
}

function informarAberturaManual() {
  consultaAbertura++
  aberturaHerdada.value = null
  aberturaManual.value = true
  avisoAbertura.value = 'Abertura manual: confira a leitura física e o horário antes de emitir.'
  limparAbertura()
}

watch(
  [open, editId, () => form.data, () => form.tanque_id, () => form.terminal_id],
  carregarAberturaAnterior
)

function campoAltura(fase: FaseMedicao) {
  return fase === 'inicial' ? form.altura_total_cm_inicial : form.altura_total_cm_final
}

function preencherVolumeAmbiente(fase: FaseMedicao, volume: string) {
  if (fase === 'inicial') form.volume_ambiente_inicial = volume
  else form.volume_ambiente_final = volume
}

async function buscarVolumeArqueacao(fase: FaseMedicao, silencioso = false) {
  if (timersArqueacao[fase]) clearTimeout(timersArqueacao[fase])

  const tanqueId = form.tanque_id
  const alturaCm = numOrNull(campoAltura(fase))
  const consultaAtual = ++consultasArqueacao[fase]

  arqueacao[fase].erro = ''
  arqueacao[fase].automatico = false
  arqueacao[fase].semTabela = false

  if (!tanqueId || alturaCm == null) return false

  const alturaMm = Number((alturaCm * 10).toFixed(3))
  buscandoArqueacao[fase] = true

  try {
    const { data, error } = await client.rpc('consultar_volume_arqueacao', {
      p_tanque_id: tanqueId,
      p_altura_mm: alturaMm
    })
    if (error) throw error
    if (consultaAtual !== consultasArqueacao[fase]) return false

    const resultado = data?.[0]
    if (!resultado) throw new Error('A tabela de arqueação não retornou volume para esta altura.')

    preencherVolumeAmbiente(fase, String(Number(resultado.volume_l)))
    arqueacao[fase].automatico = true
    return true
  } catch (e) {
    if (consultaAtual !== consultasArqueacao[fase]) return false
    const mensagem = e instanceof Error
      ? e.message
      : (typeof e === 'object' && e && 'message' in e && typeof e.message === 'string')
          ? e.message
          : 'Não foi possível consultar a tabela de arqueação.'
    arqueacao[fase].erro = mensagem
    arqueacao[fase].semTabela = mensagem.includes('não possui tabela de arqueação ativa')
    if (!silencioso) toast.add({ title: mensagem, color: 'warning' })
    return false
  } finally {
    if (consultaAtual === consultasArqueacao[fase]) buscandoArqueacao[fase] = false
  }
}

function agendarConsultaArqueacao(fase: FaseMedicao) {
  if (fase === 'inicial' && aberturaHerdada.value) return
  if (timersArqueacao[fase]) clearTimeout(timersArqueacao[fase])

  const eraAutomatico = arqueacao[fase].automatico
  arqueacao[fase].automatico = false
  arqueacao[fase].erro = ''
  arqueacao[fase].semTabela = false
  if (eraAutomatico) preencherVolumeAmbiente(fase, '')

  if (!form.tanque_id || numOrNull(campoAltura(fase)) == null) return
  timersArqueacao[fase] = setTimeout(() => buscarVolumeArqueacao(fase, true), 450)
}

watch(
  [() => form.tanque_id, () => form.altura_total_cm_inicial],
  () => agendarConsultaArqueacao('inicial')
)

watch(
  [() => form.tanque_id, () => form.altura_total_cm_final],
  () => agendarConsultaArqueacao('final')
)

onBeforeUnmount(() => {
  if (timersArqueacao.inicial) clearTimeout(timersArqueacao.inicial)
  if (timersArqueacao.final) clearTimeout(timersArqueacao.final)
})

function recalcularVolume20(fase: 'inicial' | 'final') {
  if (fase === 'inicial' && aberturaHerdada.value) return
  const ambiente = numOrNull(fase === 'inicial' ? form.volume_ambiente_inicial : form.volume_ambiente_final)
  const fcv = numOrNull(fase === 'inicial' ? form.fator_correcao_inicial : form.fator_correcao_final)
  const volume20 = ambiente != null && fcv != null
    ? String(volume20CaclFromAmb(ambiente, fcv))
    : ''

  if (fase === 'inicial') form.volume_20_inicial = volume20
  else form.volume_20_final = volume20
}

watch(
  [() => form.volume_ambiente_inicial, () => form.fator_correcao_inicial],
  () => recalcularVolume20('inicial')
)

watch(
  [() => form.volume_ambiente_final, () => form.fator_correcao_final],
  () => recalcularVolume20('final')
)

const derivados = computed(() => {
  const amb = diffVolumes(numOrNull(form.volume_ambiente_inicial), numOrNull(form.volume_ambiente_final))
  const v20 = diffVolumes(numOrNull(form.volume_20_inicial), numOrNull(form.volume_20_final))
  return { amb, v20 }
})

function resetForm() {
  erroFormulario.value = ''
  consultaAbertura++
  aberturaHerdada.value = null
  aberturaManual.value = false
  avisoAbertura.value = ''
  arqueacao.inicial = { automatico: false, erro: '', semTabela: false }
  arqueacao.final = { automatico: false, erro: '', semTabela: false }
  Object.assign(form, {
    data: dataHojeSaoPaulo(),
    tipo: 'verificacao',
    status: 'pendente',
    produto_id: undefined,
    tanque_id: undefined,
    terminal_id: auth.usuario?.terminalId || undefined,
    empresa_id: auth.usuario?.empresaId || undefined,
    horario_inicial: '',
    altura_total_cm_inicial: '',
    volume_ambiente_inicial: '',
    volume_20_inicial: '',
    temperatura_tanque_inicial: '',
    densidade_observada_inicial: '',
    temperatura_amostra_inicial: '',
    densidade_20_inicial: '',
    fator_correcao_inicial: '',
    volume_agua_inicial: '',
    horario_final: '',
    altura_total_cm_final: '',
    volume_ambiente_final: '',
    volume_20_final: '',
    temperatura_tanque_final: '',
    densidade_observada_final: '',
    temperatura_amostra_final: '',
    densidade_20_final: '',
    fator_correcao_final: '',
    volume_agua_final: '',
    observacoes: ''
  })
}

function novo() {
  editId.value = null
  resetForm()
  open.value = true
}

function editar(c: Cacl) {
  if (c.status === 'cancelado') return
  if (c.status === 'emitido') {
    toast.add({ title: 'CACL emitido não pode ser alterado. Cancele-o para refazer a apuração.', color: 'warning' })
    return
  }
  erroFormulario.value = ''
  editId.value = c.id
  consultaAbertura++
  aberturaHerdada.value = null
  aberturaManual.value = false
  const s = (v: number | null) => (v == null ? '' : String(v))
  Object.assign(form, {
    data: c.data,
    tipo: c.tipo,
    status: c.status,
    produto_id: c.produto_id || undefined,
    tanque_id: c.tanque_id || undefined,
    terminal_id: c.terminal_id || undefined,
    empresa_id: c.empresa_id || undefined,
    horario_inicial: c.horario_inicial?.slice(0, 5) || '',
    altura_total_cm_inicial: s(c.altura_total_cm_inicial),
    volume_ambiente_inicial: s(c.volume_ambiente_inicial),
    volume_20_inicial: s(c.volume_20_inicial),
    temperatura_tanque_inicial: s(c.temperatura_tanque_inicial),
    densidade_observada_inicial: s(c.densidade_observada_inicial),
    temperatura_amostra_inicial: s(c.temperatura_amostra_inicial),
    densidade_20_inicial: s(c.densidade_20_inicial),
    fator_correcao_inicial: s(c.fator_correcao_inicial),
    volume_agua_inicial: s(c.volume_agua_inicial),
    horario_final: c.horario_final?.slice(0, 5) || '',
    altura_total_cm_final: s(c.altura_total_cm_final),
    volume_ambiente_final: s(c.volume_ambiente_final),
    volume_20_final: s(c.volume_20_final),
    temperatura_tanque_final: s(c.temperatura_tanque_final),
    densidade_observada_final: s(c.densidade_observada_final),
    temperatura_amostra_final: s(c.temperatura_amostra_final),
    densidade_20_final: s(c.densidade_20_final),
    fator_correcao_final: s(c.fator_correcao_final),
    volume_agua_final: s(c.volume_agua_final),
    observacoes: c.observacoes || ''
  })
  open.value = true
}

function payload(statusOverride?: string) {
  const amb = derivados.value.amb
  const v20 = derivados.value.v20
  return {
    data: form.data,
    data_abertura: dataAbertura.value,
    tipo: form.tipo,
    status: statusOverride || form.status,
    produto_id: form.produto_id || null,
    tanque_id: form.tanque_id || null,
    terminal_id: form.terminal_id || null,
    empresa_id: form.empresa_id || null,
    created_by: auth.usuario?.id || null,
    horario_inicial: form.horario_inicial || null,
    altura_total_cm_inicial: numOrNull(form.altura_total_cm_inicial),
    volume_ambiente_inicial: numOrNull(form.volume_ambiente_inicial),
    volume_20_inicial: numOrNull(form.volume_20_inicial),
    temperatura_tanque_inicial: numOrNull(form.temperatura_tanque_inicial),
    densidade_observada_inicial: numOrNull(form.densidade_observada_inicial),
    temperatura_amostra_inicial: numOrNull(form.temperatura_amostra_inicial),
    densidade_20_inicial: numOrNull(form.densidade_20_inicial),
    fator_correcao_inicial: numOrNull(form.fator_correcao_inicial),
    volume_agua_inicial: numOrNull(form.volume_agua_inicial),
    horario_final: form.horario_final || null,
    altura_total_cm_final: numOrNull(form.altura_total_cm_final),
    volume_ambiente_final: numOrNull(form.volume_ambiente_final),
    volume_20_final: numOrNull(form.volume_20_final),
    temperatura_tanque_final: numOrNull(form.temperatura_tanque_final),
    densidade_observada_final: numOrNull(form.densidade_observada_final),
    temperatura_amostra_final: numOrNull(form.temperatura_amostra_final),
    densidade_20_final: numOrNull(form.densidade_20_final),
    fator_correcao_final: numOrNull(form.fator_correcao_final),
    volume_agua_final: numOrNull(form.volume_agua_final),
    faturado_final: null,
    entrada_saida_ambiente: amb,
    entrada_saida_20: v20,
    diferenca_faturado: null,
    sobra_perda: null,
    estoque_final_calculado: null,
    resultado_dia_ambiente: null,
    resultado_dia_20: null,
    estoque_fechamento_esperado_ambiente: null,
    estoque_fechamento_esperado_20: null,
    entradas_dia_20: null,
    saidas_dia_20: null,
    observacoes: form.observacoes.trim() || null
  }
}

async function salvar(emitir = false) {
  if (salvando.value) return
  erroFormulario.value = ''
  if (consultasPendentes.value) {
    avisarFormulario('Aguarde a consulta da abertura, da arqueação ou do FCV terminar.')
    return
  }
  salvando.value = true
  acaoEmissao.value = emitir
  etapaSalvamento.value = 'Conferindo os dados…'
  try {
    await executarSalvamento(emitir)
  } catch (e) {
    erroFormulario.value = mensagemDeErro(e, 'Não foi possível concluir a operação.')
  } finally {
    salvando.value = false
    etapaSalvamento.value = ''
  }
}

async function executarSalvamento(emitir: boolean) {
  if (!aberturaHerdada.value && form.tanque_id && numOrNull(form.altura_total_cm_inicial) != null) {
    const consultou = await buscarVolumeArqueacao('inicial')
    if (!consultou && !arqueacao.inicial.semTabela) {
      avisarFormulario('Não foi possível obter o volume da abertura. Confira o aviso junto ao campo e tente salvar novamente.')
      return
    }
  }
  if (form.tanque_id && numOrNull(form.altura_total_cm_final) != null) {
    const consultou = await buscarVolumeArqueacao('final')
    if (!consultou && !arqueacao.final.semTabela) {
      avisarFormulario('Não foi possível obter o volume do fechamento. Confira o aviso junto ao campo e tente salvar novamente.')
      return
    }
  }

  recalcularVolume20('inicial')
  recalcularVolume20('final')

  if (!form.terminal_id || !form.tanque_id || !form.produto_id) {
    avisarFormulario('Informe terminal, tanque e produto.')
    return
  }
  if (emitir) {
    if (!form.horario_inicial || !form.horario_final || !dataAbertura.value) {
      avisarFormulario('Informe a data e os horários da abertura e do fechamento.')
      return
    }
    const volumes = [
      numOrNull(form.volume_ambiente_inicial),
      numOrNull(form.volume_20_inicial),
      numOrNull(form.volume_ambiente_final),
      numOrNull(form.volume_20_final)
    ]
    if (volumes.some(volume => volume == null)) {
      avisarFormulario('Informe os volumes ambiente e busque o FCV do fechamento e da abertura para calcular os volumes a 20 °C.')
      return
    }
    if (aberturaHerdada.value) {
      const anterior = aberturaHerdada.value
      const { data: atual, error: erroAnterior } = await client.from('cacl')
        .select('status, volume_ambiente_final, volume_20_final, horario_final')
        .eq('id', anterior.id)
        .single()
      if (erroAnterior || atual.status !== 'emitido'
        || atual.volume_ambiente_final !== anterior.volume_ambiente_final
        || atual.volume_20_final !== anterior.volume_20_final) {
        avisarFormulario('O fechamento anterior mudou. Reabra este CACL e confira a abertura.')
        return
      }
      // O backend usa America/Sao_Paulo para as janelas do CACL.
      const instante = (data: string, hora: string) =>
        dataHoraSaoPauloParaUtc(`${data}T${hora.slice(0, 5)}`)
      const inicio = instante(anterior.data, anterior.horario_final!)
      const fim = instante(form.data, form.horario_inicial)
      if (fim <= inicio) {
        avisarFormulario('O horário da abertura deve ser posterior ao fechamento anterior.')
        return
      }
      const { data: noturnas, error: erroMovimentos } = await client.from('movimentacoes_tanque')
        .select('id')
        .eq('tanque_id', form.tanque_id)
        .is('cacl_id', null)
        .gte('data_mov', inicio)
        .lte('data_mov', fim)
        .limit(1)
      if (erroMovimentos) {
        avisarFormulario(`Não foi possível verificar movimentações noturnas: ${erroMovimentos.message}`)
        return
      }
      if (noturnas?.length) {
        avisarFormulario('Houve movimentação entre o fechamento e a abertura. Confira a leitura física; a cópia automática não pode ser usada.')
        return
      }
    }
  }

  etapaSalvamento.value = 'Salvando o CACL…'
  try {
    const body = payload(emitir ? 'pendente' : (editId.value ? form.status : 'pendente'))
    let caclId = editId.value

    if (editId.value) {
      const { error } = await client.from('cacl').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { data: created, error } = await client.from('cacl').insert(body).select('id').single()
      if (error) throw error
      caclId = created.id
      // Preserve o pendente se a emissão falhar, evitando outra inserção ao tentar novamente.
      editId.value = created.id
    }

    let mensagem = emitir ? 'CACL emitido' : 'CACL salvo'
    if (emitir && caclId) {
      etapaSalvamento.value = 'Emitindo e conciliando o estoque…'
      const { data: conciliacao, error: conciliacaoError } = await client.rpc('emitir_cacl_reconciliado', {
        p_cacl_id: caclId
      })
      if (conciliacaoError) throw conciliacaoError

      const ajuste = conciliacao?.[0]?.ajuste_vinte ?? 0
      mensagem = `CACL emitido · virada ${litros(ajuste)} L a 20 °C`
    }

    toast.add({ title: mensagem, color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    console.error('[CACL] falha ao salvar', e)
    avisarFormulario(mensagemDeErro(e, 'Erro ao salvar'))
  }
}

async function cancelar(c: Cacl) {
  const ok = await confirmDialog({
    title: 'Cancelar CACL',
    description: `Cancelar CACL #${c.numero_controle}? Esta ação não pode ser desfeita.`,
    confirmLabel: 'Sim, cancelar',
    color: 'warning'
  })
  if (!ok) return
  const { error } = await client.rpc('cancelar_cacl_reconciliado', { p_cacl_id: c.id })
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}

function nomeProduto(id: string | null) {
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}
function nomeTanque(id: string | null) {
  return tanques.value?.find(x => x.id === id)?.referencia || '—'
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Histórico CACL
        </h1>
        <p class="text-sm text-muted mt-1">
          Abertura, movimentações e fechamento físico do dia.
        </p>
      </div>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto">
        <UButton
          to="/operacao/variacao-noturna"
          variant="soft"
          color="neutral"
          icon="i-lucide-moon"

          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Variação noturna
        </UButton>
        <UButton
          to="/sessoes/operacao"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"

          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          class="col-span-2 max-sm:min-h-11 max-sm:justify-center"

          @click="novo"
        >
          Novo CACL
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-3">
        <UFormField label="Data (e pendentes)">
          <UInput
            v-model="dataFiltro"
            type="date"
            class="w-full"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
          />
        </UFormField>
        <UFormField label="Status">
          <USelect
            v-model="statusFiltro"
            :items="statusItems"
            placeholder="Todos"
            class="w-full"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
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
        v-else-if="erroLista"
        role="alert"
        class="space-y-3"
      >
        <p class="text-sm text-error">
          Não foi possível carregar os CACLs. Confira sua conexão e tente novamente.
        </p>
        <UButton
          color="neutral"
          variant="outline"
          class="max-sm:min-h-11 max-sm:justify-center"

          @click="refresh()"
        >
          Tentar novamente
        </UButton>
      </div>
      <div
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum CACL encontrado.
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
                Fechamento
              </th>
              <th class="py-2 pr-3 font-medium">
                Abertura seguinte
              </th>
              <th class="py-2 pr-3 font-medium">
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Sobra/perda 20°C
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="c in data"
              :key="c.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ c.numero_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ dataBr(c.data) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ dataBr(c.data_abertura) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTanque(c.tanque_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(c.produto_id) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ c.sobra_perda != null && c.status === 'emitido' ? litros(c.sobra_perda) : '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  :color="colorStatusCacl(c.status)"
                  variant="subtle"
                >
                  {{ labelStatusCacl(c.status) }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right whitespace-nowrap">
                <UButton
                  v-if="c.status !== 'cancelado' && c.status !== 'emitido'"
                  size="xs"
                  variant="ghost"
                  class="max-sm:min-h-11 max-sm:justify-center"

                  @click="editar(c)"
                >
                  Editar
                </UButton>
                <UButton
                  size="xs"
                  variant="ghost"
                  :to="`/operacao/cacl/${c.id}`"

                  class="max-sm:min-h-11 max-sm:justify-center"
                >
                  Ver
                </UButton>
                <UButton
                  v-if="c.status !== 'cancelado'"
                  size="xs"
                  variant="ghost"
                  color="error"
                  class="max-sm:min-h-11 max-sm:justify-center"

                  @click="cancelar(c)"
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
      :title="editId ? `CACL #${data?.find(x => x.id === editId)?.numero_controle ?? ''}` : 'Novo CACL'"
      description="Confira as leituras do tanque antes de emitir."
      :dismissible="!salvando"
      :close="salvando ? false : { class: 'min-h-11 min-w-11 sm:min-h-0 sm:min-w-0' }"
      :ui="{
        content: 'h-dvh max-h-dvh w-full max-w-none rounded-none sm:h-auto sm:w-[calc(100vw-2rem)] sm:max-w-5xl sm:max-h-[calc(100dvh-4rem)] sm:rounded-lg',
        header: 'shrink-0 pr-16 pt-[max(1rem,env(safe-area-inset-top))]',
        body: 'min-h-0 overscroll-contain',
        footer: 'shrink-0 pb-[max(1rem,env(safe-area-inset-bottom))]'
      }"
    >
      <template #body>
        <fieldset
          :disabled="salvando"
          :aria-busy="salvando"
          class="flex min-w-0 flex-col gap-6 border-0 p-0 m-0"
        >
          <section aria-labelledby="cacl-identificacao">
            <h3
              id="cacl-identificacao"
              class="mb-3 text-base font-semibold"
            >
              Identificação
            </h3>
            <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
              <UFormField
                label="Data da operação"
                required
              >
                <UInput
                  v-model="form.data"
                  type="date"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UFormField label="Abertura no dia seguinte">
                <UInput
                  :model-value="dataAbertura"
                  type="date"
                  readonly
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                />
              </UFormField>
              <UFormField label="Tipo">
                <USelect
                  v-model="form.tipo"
                  :items="TIPOS_CACL"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UFormField
                label="Terminal"
                required
              >
                <USelect
                  v-model="form.terminal_id"
                  :items="terminalItems"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UFormField
                label="Tanque"
                required
              >
                <USelect
                  v-model="form.tanque_id"
                  :items="tanqueItems"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UFormField
                label="Produto"
                required
              >
                <USelect
                  v-model="form.produto_id"
                  :items="produtoItems"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UFormField label="Empresa">
                <USelect
                  v-model="form.empresa_id"
                  :items="empresaItems"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
            </div>
          </section>
          <div>
            <div
              v-if="buscandoAbertura"
              class="mb-3 text-sm text-muted"
            >
              Consultando o fechamento anterior…
            </div>
            <div
              v-else-if="aberturaHerdada"
              class="mb-3 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-success/40 p-3 text-sm"
            >
              <span>Abertura herdada do CACL #{{ aberturaHerdada.numero_controle }} de {{ dataBr(aberturaHerdada.data) }}. Confirme o horário. Sem leitura física pela manhã, eventual variação noturna também poderá aparecer no resultado diário.</span>
              <UButton
                size="xs"
                variant="soft"
                class="max-sm:min-h-11 max-sm:justify-center"

                @click="informarAberturaManual"
              >
                Informar leitura manual
              </UButton>
            </div>
            <div
              v-else-if="avisoAbertura"
              class="mb-3 text-sm text-warning"
            >
              {{ avisoAbertura }}
            </div>
          </div>
          <div class="grid gap-6 lg:grid-cols-2">
            <section
              aria-labelledby="cacl-abertura"
              class="min-w-0"
            >
              <div class="mb-4 border-b border-default pb-3">
                <h3
                  id="cacl-abertura"
                  class="text-base font-semibold"
                >
                  Abertura
                </h3>
                <p class="mt-1 text-sm text-muted">
                  {{ dataBr(form.data) }} · {{ aberturaHerdada ? 'Leitura herdada do fechamento anterior' : 'Leitura manual' }}
                </p>
              </div>
              <div class="grid gap-3 sm:grid-cols-2">
                <UFormField label="Horário">
                  <UInput
                    v-model="form.horario_inicial"
                    type="time"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField
                  label="Altura (cm)"
                  help="Aceita décimos de centímetro (equivalentes a milímetros)."
                >
                  <UInput
                    v-model="form.altura_total_cm_inicial"
                    type="number"
                    step="0.1"
                    :readonly="!!aberturaHerdada"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                    @blur="!aberturaHerdada && buscarVolumeArqueacao('inicial')"
                  />
                </UFormField>
                <UFormField label="Temperatura do tanque (°C)">
                  <UInput
                    v-model="form.temperatura_tanque_inicial"
                    type="number"
                    :readonly="!!aberturaHerdada"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField label="Temperatura da amostra (°C)">
                  <UInput
                    v-model="form.temperatura_amostra_inicial"
                    type="number"
                    :readonly="!!aberturaHerdada"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField label="Densidade observada">
                  <UInput
                    v-model="form.densidade_observada_inicial"
                    type="number"
                    step="0.0001"
                    :readonly="!!aberturaHerdada"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField label="Densidade a 20 °C">
                  <UInput
                    v-model="form.densidade_20_inicial"
                    type="number"
                    step="0.0001"
                    :readonly="!!aberturaHerdada"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField
                  label="Fator de correção (FCV)"
                  class="sm:col-span-2"
                >
                  <div class="flex flex-wrap gap-2">
                    <UInput
                      v-model="form.fator_correcao_inicial"
                      type="number"
                      step="0.0001"
                      :readonly="!!aberturaHerdada"
                      class="min-w-0 flex-1"
                      :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                    />
                    <UButton
                      :loading="buscandoFcv === 'inicial'"
                      :disabled="!!aberturaHerdada"
                      variant="soft"
                      class="max-sm:min-h-11 max-sm:justify-center"

                      @click="buscarFcv('inicial')"
                    >
                      Buscar FCV
                    </UButton>
                  </div>
                </UFormField>
                <UFormField
                  label="Volume ambiente (L)"
                  :help="aberturaHerdada ? 'Copiado do último fechamento emitido válido.' : arqueacao.inicial.automatico ? 'Preenchido pela tabela de arqueação ativa.' : 'Informe manualmente somente se o tanque não possuir tabela ativa.'"
                  :error="arqueacao.inicial.erro || undefined"
                >
                  <LitrosInput
                    v-model="form.volume_ambiente_inicial"
                    :readonly="!!aberturaHerdada || arqueacao.inicial.automatico"
                    :disabled="buscandoArqueacao.inicial"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField
                  label="Volume a 20 °C (L) · calculado"
                  help="Calculado automaticamente pelo volume ambiente × FCV."
                >
                  <LitrosInput
                    v-model="form.volume_20_inicial"
                    readonly
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
              </div>
            </section>

            <section
              aria-labelledby="cacl-fechamento"
              class="min-w-0 lg:border-l lg:border-default lg:pl-6"
            >
              <div class="mb-4 border-b border-default pb-3">
                <h3
                  id="cacl-fechamento"
                  class="text-base font-semibold"
                >
                  Fechamento
                </h3>
                <p class="mt-1 text-sm text-muted">
                  {{ dataBr(form.data) }} · abertura seguinte em {{ dataBr(dataAbertura) }}
                </p>
              </div>
              <div class="grid gap-3 sm:grid-cols-2">
                <UFormField label="Horário">
                  <UInput
                    v-model="form.horario_final"
                    type="time"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField
                  label="Altura (cm)"
                  help="Aceita décimos de centímetro (equivalentes a milímetros)."
                >
                  <UInput
                    v-model="form.altura_total_cm_final"
                    type="number"
                    step="0.1"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                    @blur="buscarVolumeArqueacao('final')"
                  />
                </UFormField>
                <UFormField label="Temperatura do tanque (°C)">
                  <UInput
                    v-model="form.temperatura_tanque_final"
                    type="number"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField label="Temperatura da amostra (°C)">
                  <UInput
                    v-model="form.temperatura_amostra_final"
                    type="number"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField label="Densidade observada">
                  <UInput
                    v-model="form.densidade_observada_final"
                    type="number"
                    step="0.0001"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField label="Densidade a 20 °C">
                  <UInput
                    v-model="form.densidade_20_final"
                    type="number"
                    step="0.0001"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                  />
                </UFormField>
                <UFormField
                  label="Fator de correção (FCV)"
                  class="sm:col-span-2"
                >
                  <div class="flex flex-wrap gap-2">
                    <UInput
                      v-model="form.fator_correcao_final"
                      type="number"
                      step="0.0001"
                      class="min-w-0 flex-1"
                      :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                    />
                    <UButton
                      :loading="buscandoFcv === 'final'"
                      variant="soft"
                      class="max-sm:min-h-11 max-sm:justify-center"

                      @click="buscarFcv('final')"
                    >
                      Buscar FCV
                    </UButton>
                  </div>
                </UFormField>
                <UFormField
                  label="Volume ambiente (L)"
                  :help="arqueacao.final.automatico ? 'Preenchido pela tabela de arqueação ativa.' : 'Informe manualmente somente se o tanque não possuir tabela ativa.'"
                  :error="arqueacao.final.erro || undefined"
                >
                  <LitrosInput
                    v-model="form.volume_ambiente_final"
                    :readonly="arqueacao.final.automatico"
                    :disabled="buscandoArqueacao.final"
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
                <UFormField
                  label="Volume a 20 °C (L) · calculado"
                  help="Calculado automaticamente pelo volume ambiente × FCV."
                >
                  <LitrosInput
                    v-model="form.volume_20_final"
                    readonly
                    class="w-full"
                    :ui="{ base: 'max-sm:min-h-11 max-sm:text-base tabular-nums read-only:bg-elevated read-only:text-muted' }"
                  />
                </UFormField>
              </div>
            </section>
          </div>

          <div class="border-y border-default bg-elevated/40 p-4 text-sm grid gap-4 sm:grid-cols-2">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <span class="text-muted">Variação ambiente (L)</span><span class="shrink-0 text-lg font-semibold tabular-nums">{{ derivados.amb != null ? litros(derivados.amb) : '—' }}</span>
            </div>
            <div class="flex items-center justify-between gap-3">
              <span class="text-muted">Variação a 20 °C (L)</span><span class="text-lg font-semibold tabular-nums">{{ derivados.v20 != null ? litros(derivados.v20) : '—' }}</span>
            </div>
            <div class="text-muted sm:col-span-2">
              A sobra/perda compara o fechamento físico com a abertura física e as movimentações ocorridas entre as leituras.
            </div>
          </div>

          <UFormField label="Observações">
            <UTextarea
              v-model="form.observacoes"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
        </fieldset>
      </template>
      <template #footer>
        <div class="flex w-full flex-col gap-3">
          <div
            v-if="erroFormulario"
            role="alert"
            class="max-h-24 overflow-y-auto rounded-md border border-error/40 bg-error/5 p-3 text-sm sm:max-h-none"
          >
            <p class="font-medium text-error">
              {{ erroFormulario }}
            </p>
            <p class="mt-1 text-muted">
              Os campos foram mantidos. Confira os dados e tente a ação novamente. Se houve falha de conexão durante o envio, confira a lista antes de reenviar: a operação pode ter sido recebida.
            </p>
          </div>
          <p
            v-if="salvando || consultasPendentes"
            role="status"
            aria-live="polite"
            class="text-sm text-muted"
          >
            {{ salvando ? etapaSalvamento : 'Consultando as medições. Aguarde para salvar.' }}
          </p>
          <div class="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap sm:justify-end">
            <UButton
              variant="ghost"
              color="neutral"
              :disabled="salvando"
              class="max-sm:min-h-11 max-sm:justify-center"

              @click="open = false"
            >
              Fechar
            </UButton>
            <UButton
              :loading="salvando && !acaoEmissao"
              :disabled="salvando || consultasPendentes"
              variant="outline"
              color="neutral"
              class="max-sm:min-h-11 max-sm:justify-center"

              @click="salvar(false)"
            >
              Salvar pendente
            </UButton>
            <UButton
              :loading="salvando && acaoEmissao"
              :disabled="salvando || consultasPendentes"
              icon="i-lucide-check"
              class="col-span-2 max-sm:min-h-11 max-sm:justify-center"

              @click="salvar(true)"
            >
              Emitir CACL
            </UButton>
          </div>
        </div>
      </template>
    </UModal>
  </div>
</template>
