<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { m3ParaLitros, normalizarPlaca } from '~/utils/frota'
import { cadastroEhReboque } from '~/utils/frotaClassificacao'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const { retorno, notificar, limparRetorno } = useRetornoAcao()

type Compartimento = {
  capacidadeL: number
  ativo: boolean
  produto_id: string | undefined
  aditivado: boolean
  quantidade_amb: string
  cliente: string
  nota_fiscal: string
}

const salvando = ref(false)
const ordemCriada = ref(false)
const veiculoId = ref<string | undefined>()
const placaCavaloAvulsa = ref('')
const reboqueUmId = ref<string | undefined>()
const reboqueDoisId = ref<string | undefined>()
const placaReboqueUmAvulsa = ref('')
const placaReboqueDoisAvulsa = ref('')
const capacidadesReboqueUmAvulso = ref<string[]>([])
const capacidadesReboqueDoisAvulso = ref<string[]>([])
const compartimentos = ref<Compartimento[]>([])
const quantidadesFiscais20 = ref<Record<string, string>>({})

const form = reactive({
  sentido: 'entrada' as 'entrada' | 'saida',
  tipo_op: 'compra',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  data_ordem: dataHojeSaoPaulo(),
  origem: '',
  destino: '',
  nota_fiscal: '',
  data_emissao: dataHojeSaoPaulo(),
  valor_unit: '',
  valor_nf: '',
  veic_parcial: false
})

const tipoOpItems = [
  { label: 'Compra', value: 'compra' },
  { label: 'Venda', value: 'venda' },
  { label: 'Transferência / Outro', value: 'outro' }
]
const { ids: produtosPermitidos, error: erroProdutos } = await useProdutosOperacao(
  () => form.terminal_id,
  () => ['compra', 'venda'].includes(form.tipo_op) ? form.tipo_op : 'transf'
)

const sentidoItems = [
  { label: 'Entrada', value: 'entrada' },
  { label: 'Saída', value: 'saida' }
]

const sentidoComercialBloqueado = computed(() => ['compra', 'venda'].includes(form.tipo_op))

watch(() => form.tipo_op, (tipo) => {
  if (tipo === 'compra') form.sentido = 'entrada'
  if (tipo === 'venda') form.sentido = 'saida'
}, { immediate: true })

const { data: veiculos } = await useAsyncData('circ-ordem-veic', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client
      .from('veiculos')
      .select('id, placa, tanques, transportadora_id, tipo')
      .eq('status', 'ativo')
      .order('placa')
      .range(inicio, fim)
    return { data, error }
  })
})

const { data: conjuntos } = await useAsyncData('circ-ordem-conj', async () => {
  const { data, error } = await client
    .from('conjuntos')
    .select('id, motorista_id, cavalo_id, reboque_um_id, reboque_dois_id, updated_at')
    .order('updated_at', { ascending: false })
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('circ-ordem-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('circ-ordem-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('circ-ordem-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, ativo, permite_compra, permite_venda, permite_transferencia')
    .order('nome')
  if (error) throw error
  return data
})

const { data: regrasAditivo } = await useAsyncData('circ-ordem-aditivo-regras', async () => {
  const { data, error } = await client
    .from('aditivo_regras')
    .select('produto_id, dose_ml_por_1000_l, padrao_aditivado, ativo')
    .eq('ativo', true)
  if (error) throw error
  return data
})

function regraAditivo(produtoId: string | undefined) {
  return regrasAditivo.value?.find(regra => regra.produto_id === produtoId)
}

watch(() => compartimentos.value.map(c => c.produto_id), () => {
  for (const c of compartimentos.value) {
    c.aditivado = regraAditivo(c.produto_id)?.padrao_aditivado ?? false
  }
})

const ehReboque = (veiculo: NonNullable<typeof veiculos.value>[number]) =>
  cadastroEhReboque(veiculo)
const PREFIXO_PLACA_AVULSA = 'avulso:'
const veiculoItems = computed(() => {
  const cadastrados = (veiculos.value ?? [])
    .filter(veiculo => !ehReboque(veiculo))
    .map(v => ({ label: v.placa, value: v.id }))
  if (!placaCavaloAvulsa.value) return cadastrados
  return [
    { label: `${placaCavaloAvulsa.value} · não cadastrado`, value: `${PREFIXO_PLACA_AVULSA}${placaCavaloAvulsa.value}` },
    ...cadastrados
  ]
})
function idCadastrado(valor: string | undefined) {
  return valor?.startsWith(PREFIXO_PLACA_AVULSA) ? undefined : valor
}

function itensReboque(idAtual: string | undefined, idOutro: string | undefined, placaAvulsa: string) {
  const cadastrados = (veiculos.value ?? [])
    .filter(v => (ehReboque(v) || v.id === idCadastrado(idAtual)) && v.id !== idCadastrado(idOutro))
    .map(v => ({ label: v.placa, value: v.id }))
  if (!placaAvulsa) return cadastrados
  return [
    { label: `${placaAvulsa} · não cadastrado`, value: `${PREFIXO_PLACA_AVULSA}${placaAvulsa}` },
    ...cadastrados
  ]
}

const reboqueUmItems = computed(() =>
  itensReboque(reboqueUmId.value, reboqueDoisId.value, placaReboqueUmAvulsa.value)
)
const reboqueDoisItems = computed(() =>
  itensReboque(reboqueDoisId.value, reboqueUmId.value, placaReboqueDoisAvulsa.value)
)
const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)
const empresaItems = computed(() =>
  (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id }))
)
const produtoItems = computed(() =>
  (produtos.value ?? [])
    .filter(produto => produtosPermitidos.value.has(produto.id))
    .map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

watch(produtoItems, () => {
  const permitidos = new Set(produtoItems.value.map(item => item.value))
  for (const compartimento of compartimentos.value) {
    if (compartimento.produto_id && !permitidos.has(compartimento.produto_id)) {
      compartimento.produto_id = undefined
    }
  }
}, { flush: 'post' })

const veiculoCadastradoId = computed(() =>
  idCadastrado(veiculoId.value)
)
const veiculo = computed(() => veiculos.value?.find(v => v.id === veiculoCadastradoId.value))
const placaCavalo = computed(() => veiculo.value?.placa || placaCavaloAvulsa.value)
const conjuntoSelecionado = computed(() =>
  conjuntos.value?.find(conjunto => conjunto.cavalo_id === veiculoCadastradoId.value)
)

const reboquesSelecionados = computed(() => {
  const ids = [idCadastrado(reboqueUmId.value), idCadastrado(reboqueDoisId.value)].filter(
    (id): id is string => Boolean(id)
  )
  return ids
    .map(id => veiculos.value?.find(item => item.id === id))
    .filter((item): item is NonNullable<typeof item> => Boolean(item))
})

const reboqueUm = computed(() =>
  veiculos.value?.find(item => item.id === idCadastrado(reboqueUmId.value))
)
const reboqueDois = computed(() =>
  veiculos.value?.find(item => item.id === idCadastrado(reboqueDoisId.value))
)
const placaReboqueUm = computed(() => reboqueUm.value?.placa || placaReboqueUmAvulsa.value)
const placaReboqueDois = computed(() => reboqueDois.value?.placa || placaReboqueDoisAvulsa.value)
const placasReboques = computed(() =>
  [placaReboqueUm.value, placaReboqueDois.value].filter((placa): placa is string => Boolean(placa))
)

const placasSelecionadas = computed(() => {
  const placas = [
    ...(placaCavalo.value ? [placaCavalo.value] : []),
    ...placasReboques.value
  ]
  const vistas = new Set<string>()
  return placas.filter((placa) => {
    const normalizada = normalizarPlaca(placa)
    if (vistas.has(normalizada)) return false
    vistas.add(normalizada)
    return true
  })
})

function capacidadesDoReboque(posicao: 1 | 2) {
  const cadastrado = posicao === 1 ? reboqueUm.value : reboqueDois.value
  if (cadastrado) return m3ParaLitros(cadastrado.tanques || [])
  const informadas = posicao === 1
    ? capacidadesReboqueUmAvulso.value
    : capacidadesReboqueDoisAvulso.value
  return informadas.map(Number).filter(capacidade => Number.isFinite(capacidade) && capacidade > 0)
}

function usarPlacaNaoCadastrada(valor: string) {
  const placa = normalizarPlaca(valor)
  if (placa.length < 6) {
    notificar({ title: 'Informe uma placa válida.', color: 'warning' })
    return
  }

  const cadastrado = (veiculos.value ?? []).find(item =>
    !ehReboque(item) && normalizarPlaca(item.placa) === placa
  )
  if (cadastrado) {
    placaCavaloAvulsa.value = ''
    veiculoId.value = cadastrado.id
    return
  }

  placaCavaloAvulsa.value = placa
  veiculoId.value = `${PREFIXO_PLACA_AVULSA}${placa}`
}

function selecionarVeiculo(valor: string | undefined) {
  veiculoId.value = valor
  if (!valor?.startsWith(PREFIXO_PLACA_AVULSA)) placaCavaloAvulsa.value = ''
}

function usarPlacaReboqueNaoCadastrada(valor: string, posicao: 1 | 2) {
  const placa = normalizarPlaca(valor)
  if (placa.length < 6) {
    notificar({ title: 'Informe uma placa de reboque válida.', color: 'warning' })
    return
  }

  const outraPlaca = posicao === 1 ? placaReboqueDois.value : placaReboqueUm.value
  if (outraPlaca && normalizarPlaca(outraPlaca) === placa) {
    notificar({ title: 'Este reboque já foi selecionado.', color: 'warning' })
    return
  }

  const cadastrado = (veiculos.value ?? []).find(item =>
    ehReboque(item) && normalizarPlaca(item.placa) === placa
  )
  if (cadastrado) {
    selecionarReboque(cadastrado.id, posicao)
    return
  }

  const cadastradoComoCavalo = (veiculos.value ?? []).some(item =>
    !ehReboque(item) && normalizarPlaca(item.placa) === placa
  )
  const placaDoVeiculoSelecionado = Boolean(placaCavalo.value)
    && normalizarPlaca(placaCavalo.value) === placa
  if (cadastradoComoCavalo && !placaDoVeiculoSelecionado) {
    notificar({ title: 'Esta placa está cadastrada como veículo/cavalo.', color: 'warning' })
    return
  }

  const idAvulso = `${PREFIXO_PLACA_AVULSA}${placa}`
  if (posicao === 1) {
    placaReboqueUmAvulsa.value = placa
    reboqueUmId.value = idAvulso
    capacidadesReboqueUmAvulso.value = ['']
  } else {
    placaReboqueDoisAvulsa.value = placa
    reboqueDoisId.value = idAvulso
    capacidadesReboqueDoisAvulso.value = ['']
  }
}

function selecionarReboque(valor: string | null | undefined, posicao: 1 | 2) {
  const id = valor || undefined
  if (posicao === 1) {
    reboqueUmId.value = id
    if (!id?.startsWith(PREFIXO_PLACA_AVULSA)) {
      placaReboqueUmAvulsa.value = ''
      capacidadesReboqueUmAvulso.value = []
    }
  } else {
    reboqueDoisId.value = id
    if (!id?.startsWith(PREFIXO_PLACA_AVULSA)) {
      placaReboqueDoisAvulsa.value = ''
      capacidadesReboqueDoisAvulso.value = []
    }
  }
}

function usarPlacaReboqueUm(valor: string) {
  usarPlacaReboqueNaoCadastrada(valor, 1)
}

function usarPlacaReboqueDois(valor: string) {
  usarPlacaReboqueNaoCadastrada(valor, 2)
}

function selecionarReboqueUm(valor: string | null) {
  selecionarReboque(valor, 1)
}

function selecionarReboqueDois(valor: string | null) {
  selecionarReboque(valor, 2)
}

function adicionarCompartimentoAvulso(posicao: 1 | 2) {
  const capacidades = posicao === 1
    ? capacidadesReboqueUmAvulso
    : capacidadesReboqueDoisAvulso
  capacidades.value.push('')
}

function removerCompartimentoAvulso(posicao: 1 | 2, indice: number) {
  const capacidades = posicao === 1
    ? capacidadesReboqueUmAvulso
    : capacidadesReboqueDoisAvulso
  if (capacidades.value.length > 1) capacidades.value.splice(indice, 1)
}

function novoCompartimento(capacidadeL: number): Compartimento {
  return {
    capacidadeL,
    ativo: true,
    produto_id: undefined,
    aditivado: false,
    quantidade_amb: String(capacidadeL),
    cliente: '',
    nota_fiscal: ''
  }
}

watch(veiculoId, () => {
  const conjunto = conjuntos.value?.find(item => item.cavalo_id === veiculoCadastradoId.value)
  reboqueUmId.value = conjunto?.reboque_um_id || undefined
  reboqueDoisId.value = conjunto?.reboque_dois_id || undefined
  placaReboqueUmAvulsa.value = ''
  placaReboqueDoisAvulsa.value = ''
  capacidadesReboqueUmAvulso.value = []
  capacidadesReboqueDoisAvulso.value = []
})

watch([
  veiculoId,
  reboqueUmId,
  reboqueDoisId,
  () => capacidadesReboqueUmAvulso.value.join('|'),
  () => capacidadesReboqueDoisAvulso.value.join('|')
], () => {
  if (!placaCavalo.value) {
    compartimentos.value = []
    return
  }
  if (!placasReboques.value.length) {
    compartimentos.value = []
    return
  }
  const capacidadesValidas = (capacidades: string[]) => capacidades
    .map(Number)
    .filter(capacidade => Number.isFinite(capacidade) && capacidade > 0)
  const litrosReboqueUm = reboqueUm.value
    ? m3ParaLitros(reboqueUm.value.tanques || [])
    : capacidadesValidas(capacidadesReboqueUmAvulso.value)
  const litrosReboqueDois = reboqueDois.value
    ? m3ParaLitros(reboqueDois.value.tanques || [])
    : capacidadesValidas(capacidadesReboqueDoisAvulso.value)
  const litrosArr = [...litrosReboqueUm, ...litrosReboqueDois]
  if (!litrosArr.length) {
    compartimentos.value = []
    return
  }
  compartimentos.value = litrosArr.map(novoCompartimento)
})

const preenchidos = computed(() =>
  compartimentos.value
    .map((c, i) => ({ c, i }))
    .filter(({ c }) => c.ativo && c.produto_id && Number(c.quantidade_amb) > 0)
)

const totalAmb = computed(() =>
  preenchidos.value.reduce((acc, { c }) => acc + Number(c.quantidade_amb), 0)
)

const gruposPorProduto = computed(() => {
  const grupos = new Map<string, {
    chave: string
    produtoId: string
    nome: string
    cliente: string
    notaFiscal: string
    numeros: number[]
    quantidade: number
    aditivado: boolean
    aditivoLitros: number
  }>()
  for (const { c, i } of preenchidos.value) {
    const produtoId = c.produto_id!
    const cliente = form.tipo_op === 'venda'
      ? c.cliente.trim() || form.destino.trim()
      : ''
    const chave = form.tipo_op === 'venda'
      ? JSON.stringify([produtoId, cliente.toLocaleLowerCase('pt-BR'), c.aditivado, c.nota_fiscal.trim()])
      : produtoId
    const grupo = grupos.get(chave) ?? {
      chave,
      produtoId,
      nome: produtoItems.value.find(item => item.value === produtoId)?.label || 'Produto',
      cliente,
      notaFiscal: form.tipo_op === 'venda' ? c.nota_fiscal.trim() : '',
      numeros: [],
      quantidade: 0,
      aditivado: form.tipo_op === 'venda' && c.aditivado,
      aditivoLitros: 0
    }
    grupo.numeros.push(i + 1)
    grupo.quantidade += Number(c.quantidade_amb)
    if (grupo.aditivado) {
      grupo.aditivoLitros += Number(c.quantidade_amb)
        * Number(regraAditivo(produtoId)?.dose_ml_por_1000_l || 0) / 1_000_000
    }
    grupos.set(chave, grupo)
  }
  return [...grupos.values()]
})

async function salvar() {
  if (salvando.value || ordemCriada.value) return
  limparRetorno()
  if (form.tipo_op === 'compra' && !form.nota_fiscal.trim()) {
    notificar({ title: 'Informe o número da Nota Fiscal.', color: 'warning' })
    return
  }
  if (form.tipo_op === 'compra' && form.sentido !== 'entrada') {
    notificar({ title: 'Compra deve ser uma entrada no terminal.', color: 'warning' })
    return
  }
  if (form.tipo_op === 'venda' && form.sentido !== 'saida') {
    notificar({ title: 'Venda deve ser uma saída do terminal.', color: 'warning' })
    return
  }
  if (!form.terminal_id) {
    notificar({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!placaCavalo.value) {
    notificar({ title: 'Selecione ou informe a placa do veículo.', color: 'warning' })
    return
  }
  if (!placasReboques.value.length) {
    notificar({ title: 'Selecione ou informe ao menos um reboque.', color: 'warning' })
    return
  }
  if (new Set(placasReboques.value.map(normalizarPlaca)).size !== placasReboques.value.length) {
    notificar({ title: 'Selecione reboques com placas diferentes.', color: 'warning' })
    return
  }
  const avulsosSemCapacidade = [
    { placa: placaReboqueUmAvulsa.value, capacidades: capacidadesReboqueUmAvulso.value },
    { placa: placaReboqueDoisAvulsa.value, capacidades: capacidadesReboqueDoisAvulso.value }
  ].find(item => item.placa && (
    !item.capacidades.length
    || item.capacidades.some(capacidade => !Number.isFinite(Number(capacidade)) || Number(capacidade) <= 0)
  ))
  if (avulsosSemCapacidade) {
    notificar({
      title: `Informe a capacidade de todos os compartimentos do reboque ${avulsosSemCapacidade.placa}.`,
      color: 'warning'
    })
    return
  }
  const reboqueSemTanque = reboquesSelecionados.value.find(reboque =>
    !m3ParaLitros(reboque.tanques || []).length
  )
  if (reboqueSemTanque) {
    notificar({
      title: `O reboque ${reboqueSemTanque.placa} não possui compartimentos cadastrados.`,
      color: 'warning'
    })
    return
  }
  if (!preenchidos.value.length) {
    notificar({
      title: 'Preencha ao menos um compartimento (produto e quantidade).',
      color: 'warning'
    })
    return
  }
  const incompleto = compartimentos.value.findIndex(c =>
    c.ativo && (!c.produto_id || !Number.isFinite(Number(c.quantidade_amb)) || Number(c.quantidade_amb) <= 0)
  )
  if (incompleto >= 0) {
    notificar({ title: `Preencha o produto e a quantidade do compartimento ${incompleto + 1}, ou desative-o.`, color: 'warning' })
    return
  }
  if (form.tipo_op === 'venda') {
    const semNota = compartimentos.value.findIndex(c => c.ativo && !c.nota_fiscal.trim())
    if (semNota >= 0) {
      notificar({ title: `Informe a Nota Fiscal do compartimento ${semNota + 1}.`, color: 'warning' })
      return
    }
    const semCliente = compartimentos.value.findIndex(c =>
      c.ativo && !(c.cliente.trim() || form.destino.trim())
    )
    if (semCliente >= 0) {
      notificar({
        title: `Informe o cliente do compartimento ${semCliente + 1} ou preencha o cliente padrão.`,
        color: 'warning'
      })
      return
    }
    const regraInvalida = compartimentos.value.findIndex(c => c.ativo && c.aditivado && !regraAditivo(c.produto_id))
    if (regraInvalida >= 0) {
      notificar({ title: `O produto do compartimento ${regraInvalida + 1} não possui regra de aditivação.`, color: 'warning' })
      return
    }
  }
  if (gruposPorProduto.value.length > 1 && (form.valor_unit.trim() || form.valor_nf.trim())) {
    notificar({ title: 'Para produtos ou clientes diferentes, informe os valores financeiros separadamente em cada ordem.', color: 'warning' })
    return
  }
  for (const { c, i } of preenchidos.value) {
    const qAmb = Number(c.quantidade_amb)
    if (qAmb > c.capacidadeL) {
      notificar({
        title: `Tanque ${i + 1}: quantidade acima da capacidade (${c.capacidadeL.toLocaleString('pt-BR')} L).`,
        color: 'warning'
      })
      return
    }
  }
  if (form.tipo_op === 'compra') {
    for (const grupo of gruposPorProduto.value) {
      const quantidadeFiscal = quantidadesFiscais20.value[grupo.produtoId]?.trim() || ''
      if (!quantidadeFiscal) {
        notificar({
          title: `${grupo.nome}: informe o volume fiscal total a 20 °C.`,
          color: 'warning'
        })
        return
      }
      const qVinte = Number(quantidadeFiscal)
      if (!Number.isFinite(qVinte) || qVinte <= 0) {
        notificar({
          title: `${grupo.nome}: informe um volume fiscal total a 20 °C válido.`,
          color: 'warning'
        })
        return
      }
    }
  }

  salvando.value = true
  try {
    const produtosComFiscalAtribuido = new Set<string>()
    const compartimentosPayload = preenchidos.value.map(({ c, i }) => {
      let quantidade20: number | null = null
      if (form.tipo_op === 'compra' && !produtosComFiscalAtribuido.has(c.produto_id!)) {
        produtosComFiscalAtribuido.add(c.produto_id!)
        const valorFiscal = quantidadesFiscais20.value[c.produto_id!]?.trim() || ''
        quantidade20 = valorFiscal ? Number(valorFiscal) : null
      }
      return {
        numero: i + 1,
        capacidade_l: c.capacidadeL,
        quantidade_amb: Number(c.quantidade_amb),
        quantidade_20: quantidade20,
        produto_id: c.produto_id!,
        aditivado: form.tipo_op === 'venda' && c.aditivado,
        nota_fiscal: form.tipo_op === 'venda' ? c.nota_fiscal.trim() : null,
        cliente: form.tipo_op === 'venda'
          ? c.cliente.trim() || form.destino.trim()
          : null
      }
    })
    const { data: ordens, error } = await client.rpc('criar_ordens_e_cadastrar_frota', {
      p_ordem: {
        sentido: form.sentido,
        tipo_op: form.tipo_op,
        terminal_id: form.terminal_id,
        empresa_id: form.empresa_id || null,
        data_ordem: form.data_ordem,
        origem: form.origem.trim() || null,
        destino: form.destino.trim() || null,
        nota_fiscal: form.tipo_op === 'venda' ? null : form.nota_fiscal.trim() || null,
        data_emissao: form.data_emissao || null,
        valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
        valor_nf: form.valor_nf ? Number(form.valor_nf) : null,
        veic_parcial: form.veic_parcial || preenchidos.value.length < compartimentos.value.length,
        placa: placasSelecionadas.value,
        motorista_id: conjuntoSelecionado.value?.motorista_id || null,
        transportadora_id: veiculo.value?.transportadora_id || null,
        descricao: `ordem circuito (${form.tipo_op})`
      },
      p_frota: {
        cavalo_placa: placaCavalo.value,
        motorista_id: conjuntoSelecionado.value?.motorista_id || null,
        transportadora_id: veiculo.value?.transportadora_id || null,
        reboques: [
          placaReboqueUm.value
            ? { placa: placaReboqueUm.value, capacidades_l: capacidadesDoReboque(1) }
            : null,
          placaReboqueDois.value
            ? { placa: placaReboqueDois.value, capacidades_l: capacidadesDoReboque(2) }
            : null
        ].filter(Boolean)
      },
      p_compartimentos: compartimentosPayload
    })
    if (error) throw error

    ordemCriada.value = true
    notificar({
      title: ordens?.length === 1
        ? `Ordem #${ordens[0]?.n_controle ?? ''} criada`
        : `${ordens?.length ?? 0} ordens criadas por produto, cliente e aditivação`,
      color: 'success'
    })
    await navigateTo('/circuito/visao-geral', { replace: true })
  } catch (e) {
    const mensagem = e && typeof e === 'object' && 'message' in e && typeof e.message === 'string'
      ? e.message
      : 'Não foi possível criar a ordem.'
    notificar({ title: ordemCriada.value ? 'Ordem criada, mas não foi possível abrir a Visão geral. Acesse-a pelo botão abaixo; não crie novamente.' : mensagem, color: 'error' })
  } finally {
    salvando.value = false
  }
}
</script>

<template>
  <div class="flex w-full min-w-0 max-w-6xl flex-col gap-6 pb-28 sm:pb-0">
    <div
      v-if="retorno"
      :role="retorno.erro ? 'alert' : 'status'"
      class="rounded-lg border p-3 text-sm"
      :class="retorno.erro ? 'border-error/40 bg-error/5' : 'border-success/40 bg-success/5'"
    >
      <p class="font-medium">
        {{ retorno.titulo }}
      </p>
      <p
        v-if="retorno.descricao"
        class="mt-1"
      >
        {{ retorno.descricao }}
      </p>
      <p
        v-if="retorno.erro"
        class="mt-1 text-muted"
      >
        Os campos foram mantidos. Corrija o que foi indicado. Se a conexão caiu durante o envio, confira a Visão geral antes de criar novamente.
      </p>
    </div>
    <p
      v-if="salvando"
      role="status"
      aria-live="polite"
      class="text-sm text-muted"
    >
      Criando as ordens e cadastrando a frota. Aguarde…
    </p>
    <fieldset
      :disabled="salvando || ordemCriada"
      :aria-busy="salvando"
      class="m-0 flex min-w-0 flex-col gap-6 border-0 p-0"
    >
      <UAlert
        v-if="erroProdutos"
        color="error"
        title="Não foi possível carregar os produtos permitidos neste terminal. Atualize a página."
      />
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 class="text-2xl font-semibold">
            Criar ordem
          </h1>
          <p class="text-sm text-muted mt-1">
            Entrada ou saída por produto. A análise é emitida durante a etapa operacional da ordem.
          </p>
        </div>
        <UButton
          to="/circuito/visao-geral"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Voltar
        </UButton>
      </div>

      <UCard>
        <div class="grid gap-4 md:grid-cols-2">
          <UFormField
            label="Sentido"
            required
          >
            <USelect
              v-model="form.sentido"
              :items="sentidoItems"
              :disabled="sentidoComercialBloqueado"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField
            label="Tipo"
            required
          >
            <USelect
              v-model="form.tipo_op"
              :items="tipoOpItems"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField
            label="Data"
            required
          >
            <UInput
              v-model="form.data_ordem"
              type="date"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField
            label="Veículo / cavalo"
            help="Se a placa não estiver cadastrada, ela será incluída automaticamente na Gestão de Frota ao criar a ordem."
            required
          >
            <UInputMenu
              :model-value="veiculoId"
              :items="veiculoItems"
              value-key="value"
              create-item
              placeholder="Digite a placa"
              class="w-full"
              @update:model-value="selecionarVeiculo"
              @create="usarPlacaNaoCadastrada"
            >
              <template #create-item-label="{ item }">
                Usar placa {{ normalizarPlaca(item) }}
              </template>
            </UInputMenu>
          </UFormField>
          <UFormField
            label="Reboque 1"
            help="Placas e compartimentos novos serão cadastrados automaticamente. Aceita a mesma placa do veículo quando for truck/veículo rígido."
          >
            <UInputMenu
              :model-value="reboqueUmId"
              :items="reboqueUmItems"
              value-key="value"
              clear
              create-item
              placeholder="Digite a placa"
              class="w-full"
              @update:model-value="selecionarReboqueUm"
              @create="usarPlacaReboqueUm"
            >
              <template #create-item-label="{ item }">
                Usar placa {{ normalizarPlaca(item) }}
              </template>
            </UInputMenu>
          </UFormField>
          <UFormField
            label="Reboque 2"
            help="Opcional; aceita placa não cadastrada."
          >
            <UInputMenu
              :model-value="reboqueDoisId"
              :items="reboqueDoisItems"
              value-key="value"
              clear
              create-item
              placeholder="Digite a placa"
              class="w-full"
              @update:model-value="selecionarReboqueDois"
              @create="usarPlacaReboqueDois"
            >
              <template #create-item-label="{ item }">
                Usar placa {{ normalizarPlaca(item) }}
              </template>
            </UInputMenu>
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
          <UFormField label="Empresa">
            <USelect
              v-model="form.empresa_id"
              :items="empresaItems"
              placeholder="Opcional"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField
            v-if="form.sentido === 'entrada'"
            label="Origem"
          >
            <UInput
              v-model="form.origem"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField
            v-else-if="form.tipo_op === 'venda'"
            label="Cliente padrão"
            help="Opcional. Preenche as bocas que ficarem sem cliente individual."
          >
            <ClienteBusca
              v-model="form.destino"
              placeholder="Use quando todas ou várias bocas forem do mesmo cliente"
              class="w-full"
            />
          </UFormField>
          <UFormField
            v-else
            label="Destino"
          >
            <UInput
              v-model="form.destino"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
        </div>
        <div class="mt-4">
          <UCheckbox
            v-model="form.veic_parcial"
            label="Veículo parcial (nem todos os tanques)"
          />
        </div>
      </UCard>

      <UCard v-if="placaReboqueUmAvulsa || placaReboqueDoisAvulsa">
        <div class="flex flex-col gap-5">
          <div>
            <h2 class="font-medium">
              Compartimentos dos reboques não cadastrados
            </h2>
            <p class="mt-1 text-sm text-muted">
              Informe a capacidade de cada compartimento para montar a ordem corretamente.
              Ao criar a ordem, o reboque e o conjunto também serão salvos na Gestão de Frota.
            </p>
          </div>

          <div
            v-if="placaReboqueUmAvulsa"
            class="flex flex-col gap-3 rounded-lg border border-default p-4"
          >
            <div class="flex flex-wrap items-center justify-between gap-3">
              <span class="text-sm font-medium">Reboque {{ placaReboqueUmAvulsa }}</span>
              <UButton
                size="xs"
                variant="soft"
                icon="i-lucide-plus"
                class="max-sm:min-h-11 max-sm:justify-center"
                @click="adicionarCompartimentoAvulso(1)"
              >
                Compartimento
              </UButton>
            </div>
            <div
              v-for="(_, indice) in capacidadesReboqueUmAvulso"
              :key="indice"
              class="flex items-end gap-2"
            >
              <UFormField
                :label="`Capacidade do compartimento ${indice + 1} (L)`"
                required
                class="min-w-0 flex-1"
              >
                <LitrosInput
                  v-model="capacidadesReboqueUmAvulso[indice]"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UButton
                v-if="capacidadesReboqueUmAvulso.length > 1"
                color="error"
                variant="ghost"
                icon="i-lucide-trash-2"
                aria-label="Remover compartimento"
                class="max-sm:min-h-11 max-sm:justify-center"
                @click="removerCompartimentoAvulso(1, indice)"
              />
            </div>
          </div>

          <div
            v-if="placaReboqueDoisAvulsa"
            class="flex flex-col gap-3 rounded-lg border border-default p-4"
          >
            <div class="flex flex-wrap items-center justify-between gap-3">
              <span class="text-sm font-medium">Reboque {{ placaReboqueDoisAvulsa }}</span>
              <UButton
                size="xs"
                variant="soft"
                icon="i-lucide-plus"
                class="max-sm:min-h-11 max-sm:justify-center"
                @click="adicionarCompartimentoAvulso(2)"
              >
                Compartimento
              </UButton>
            </div>
            <div
              v-for="(_, indice) in capacidadesReboqueDoisAvulso"
              :key="indice"
              class="flex items-end gap-2"
            >
              <UFormField
                :label="`Capacidade do compartimento ${indice + 1} (L)`"
                required
                class="min-w-0 flex-1"
              >
                <LitrosInput
                  v-model="capacidadesReboqueDoisAvulso[indice]"
                  class="w-full"
                  :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
                />
              </UFormField>
              <UButton
                v-if="capacidadesReboqueDoisAvulso.length > 1"
                color="error"
                variant="ghost"
                icon="i-lucide-trash-2"
                aria-label="Remover compartimento"
                class="max-sm:min-h-11 max-sm:justify-center"
                @click="removerCompartimentoAvulso(2, indice)"
              />
            </div>
          </div>
        </div>
      </UCard>

      <CircuitoCompartimentosVeiculo
        v-model:compartimentos="compartimentos"
        :placa="placasSelecionadas.join(' / ')"
      >
        <template #default="{ compartimento: c }">
          <div class="grid gap-3 md:grid-cols-2">
            <UFormField
              label="Produto"
              required
              class="md:col-span-2"
            >
              <USelect
                v-model="c.produto_id"
                :items="produtoItems"
                class="w-full"
                :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
              />
            </UFormField>
            <UFormField
              label="Qtd ambiente (L)"
              required
            >
              <LitrosInput
                v-model="c.quantidade_amb"
                class="w-full"
                :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
              />
            </UFormField>
            <UFormField
              v-if="form.tipo_op === 'venda' && regraAditivo(c.produto_id)"
              label="Aditivação"
              :help="regraAditivo(c.produto_id)?.padrao_aditivado
                ? 'Este produto é sempre aditivado.'
                : 'Desmarcado = comum. A dosagem só é baixada quando o carregamento for confirmado.'"
            >
              <UCheckbox
                v-model="c.aditivado"
                label="Aditivado"
                :disabled="regraAditivo(c.produto_id)?.padrao_aditivado"
              />
            </UFormField>
            <UFormField
              v-if="form.tipo_op === 'venda'"
              label="Cliente desta boca"
              :help="form.destino.trim() ? `Em branco usa: ${form.destino.trim()}` : undefined"
              :required="!form.destino.trim()"
            >
              <ClienteBusca
                v-model="c.cliente"
                placeholder="Informe o cliente"
                class="w-full"
              />
            </UFormField>
            <UFormField
              v-if="form.tipo_op === 'venda'"
              label="NF desta boca"
              required
              help="Repita o número se a mesma NF cobrir mais de uma boca."
            >
              <UInput
                v-model="c.nota_fiscal"
                placeholder="Número da NF"
                class="w-full"
                :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
              />
              <UButton
                variant="link"
                size="xs"
                :disabled="!c.nota_fiscal.trim()"
                class="max-sm:min-h-11 max-sm:justify-center"
                @click="compartimentos.forEach(outro => { if (outro.ativo && !outro.nota_fiscal.trim()) outro.nota_fiscal = c.nota_fiscal.trim() })"
              >
                Copiar para bocas sem NF
              </UButton>
            </UFormField>
          </div>
        </template>
      </CircuitoCompartimentosVeiculo>

      <UCard v-if="gruposPorProduto.length">
        <h2 class="font-medium mb-2">
          Ordens que serão criadas
        </h2>
        <p
          v-for="grupo in gruposPorProduto"
          :key="grupo.chave"
          class="text-sm text-muted"
        >
          {{ grupo.nome }}<template v-if="grupo.cliente">
            · {{ grupo.cliente }}
          </template>
          · compartimento{{ grupo.numeros.length > 1 ? 's' : '' }}
          {{ grupo.numeros.join(' e ') }} · {{ grupo.quantidade.toLocaleString('pt-BR') }} L
          <template v-if="form.tipo_op === 'venda'">
            · NF {{ grupo.notaFiscal || 'pendente' }}
          </template>
          <template v-if="grupo.aditivado">
            · aditivado · previsão {{ grupo.aditivoLitros.toLocaleString('pt-BR', { maximumFractionDigits: 3 }) }} L de aditivo
          </template>
        </p>
        <div
          v-if="form.tipo_op === 'compra'"
          class="mt-4 grid gap-4 md:grid-cols-2"
        >
          <UFormField
            v-for="grupo in gruposPorProduto"
            :key="`fiscal-${grupo.chave}`"
            :label="`Volume fiscal total a 20 °C — ${grupo.nome} (L)`"
            required
            :help="grupo.numeros.length > 1
              ? `Valor total da nota para os compartimentos ${grupo.numeros.join(' e ')}. Não repita por compartimento.`
              : `Valor da nota para o compartimento ${grupo.numeros[0]}.`"
          >
            <LitrosInput
              v-model="quantidadesFiscais20[grupo.produtoId]"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
        </div>
        <p
          v-if="gruposPorProduto.length > 1"
          class="mt-2 text-xs text-muted"
        >
          Produtos, clientes, tipos de aditivação ou NFs diferentes geram ordens separadas. Bocas com os mesmos dados permanecem juntas.
        </p>
      </UCard>

      <UCard>
        <h2 class="font-medium mb-4">
          Nota fiscal
        </h2>
        <div class="grid gap-4 md:grid-cols-2">
          <UFormField
            v-if="form.tipo_op !== 'venda'"
            label="Número da Nota Fiscal"
            :required="['compra', 'venda'].includes(form.tipo_op)"
            help="Obrigatório para compras e vendas. O texto informado será vinculado a todas as ordens deste lançamento."
          >
            <UInput
              v-model="form.nota_fiscal"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField label="Emissão">
            <UInput
              v-model="form.data_emissao"
              type="date"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField label="Valor unitário">
            <UInput
              v-model="form.valor_unit"
              type="number"
              step="0.0001"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
          <UFormField label="Valor NF">
            <UInput
              v-model="form.valor_nf"
              type="number"
              step="0.01"
              class="w-full"
              :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            />
          </UFormField>
        </div>
        <p
          v-if="preenchidos.length"
          class="mt-3 text-xs text-muted"
        >
          Total dos compartimentos: {{ totalAmb.toLocaleString('pt-BR') }} L ambiente
        </p>
        <p
          v-if="gruposPorProduto.length > 1"
          class="mt-2 text-xs text-muted"
        >
          Nas vendas, as ordens são separadas por produto, cliente, aditivação e NF de cada boca. Nas compras, a NF informada é vinculada a cada ordem com sua quantidade. Informe valores financeiros separadamente em cada ordem.
        </p>
      </UCard>
    </fieldset>
    <div class="fixed inset-x-0 bottom-0 z-40 grid grid-cols-[auto_minmax(0,1fr)] gap-2 border-t border-default bg-default px-4 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] shadow-lg sm:static sm:flex sm:justify-end sm:border-0 sm:bg-transparent sm:p-0 sm:shadow-none">
      <UButton
        to="/circuito/visao-geral"
        variant="ghost"
        color="neutral"
        class="max-sm:min-h-11 max-sm:justify-center"
      >
        {{ ordemCriada ? 'Ir para Visão geral' : 'Cancelar' }}
      </UButton>
      <UButton
        :loading="salvando"
        :disabled="salvando || ordemCriada"
        icon="i-lucide-check"
        class="max-sm:min-h-11 max-sm:justify-center"
        @click="salvar"
      >
        Criar {{ gruposPorProduto.length === 1 ? 'ordem' : 'ordens' }}
      </UButton>
    </div>
  </div>
</template>
