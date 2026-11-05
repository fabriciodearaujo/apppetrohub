<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { FORMAS_PAGAMENTO } from '~/utils/circuito'
import { m3ParaLitros, normalizarPlaca } from '~/utils/frota'
import { cadastroEhReboque } from '~/utils/frotaClassificacao'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'
import { hojeOperacional, intervaloDiaOperacional } from '~/utils/extratoTanque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()

type Compartimento = {
  quantidadeL: number
  capacidadeL: number
  produto_id: string | undefined
  aditivado: boolean
  cliente: string
  nota_fiscal: string
  forma_pagamento: string | undefined
  ativo: boolean
}

const salvando = ref(false)
const veiculoId = ref<string | undefined>()
const placaCavaloAvulsa = ref('')
const reboqueUmId = ref<string | undefined>()
const reboqueDoisId = ref<string | undefined>()
const placaReboqueUmAvulsa = ref('')
const placaReboqueDoisAvulsa = ref('')
const capacidadesReboqueUmAvulso = ref<string[]>([])
const capacidadesReboqueDoisAvulso = ref<string[]>([])
const form = reactive({
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  data_ordem: hojeOperacional(),
  veic_parcial: false
})
const compartimentos = ref<Compartimento[]>([])
const { ids: produtosPermitidos, error: erroProdutos } = await useProdutosOperacao(() => form.terminal_id, 'venda')
watch(() => form.terminal_id, () => {
  for (const c of compartimentos.value) {
    c.produto_id = undefined
    c.aditivado = false
  }
})

const { data: veiculos } = await useAsyncData('venda-veiculos', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client
      .from('veiculos')
      .select('id, placa, tanques, tipo, transportadora_id')
      .eq('status', 'ativo')
      .order('placa')
      .range(inicio, fim)
    return { data, error }
  })
})

const { data: conjuntos } = await useAsyncData('venda-conjuntos', async () => {
  const { data, error } = await client
    .from('conjuntos')
    .select('cavalo_id, reboque_um_id, reboque_dois_id, motorista_id')
    .order('updated_at', { ascending: false })
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('venda-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('venda-empresas', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('venda-produtos', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, ativo, permite_venda')
    .order('nome')
  if (error) throw error
  return data
})

const { data: regrasAditivo } = await useAsyncData('venda-aditivo-regras', async () => {
  const { data, error } = await client.from('aditivo_regras')
    .select('produto_id, dose_ml_por_1000_l, padrao_aditivado, ativo')
    .eq('ativo', true)
  if (error) throw error
  return data
})

function regraAditivo(produtoId: string | undefined) {
  return regrasAditivo.value?.find(regra => regra.produto_id === produtoId)
}

watch(() => compartimentos.value.map(c => c.produto_id), (ids, anteriores) => {
  compartimentos.value.forEach((c, i) => {
    if (ids[i] === anteriores?.[i]) return
    c.aditivado = regraAditivo(c.produto_id)?.padrao_aditivado ?? false
  })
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
    .filter(p => produtosPermitidos.value.has(p.id))
    .map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

const veiculoCadastradoId = computed(() =>
  idCadastrado(veiculoId.value)
)
const veiculo = computed(() => veiculos.value?.find(v => v.id === veiculoCadastradoId.value))
const placaCavalo = computed(() => veiculo.value?.placa || placaCavaloAvulsa.value)
const conjuntoSelecionado = computed(() =>
  conjuntos.value?.find(conjunto => conjunto.cavalo_id === veiculoCadastradoId.value)
)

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
    toast.add({ title: 'Informe uma placa válida.', color: 'warning' })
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
    toast.add({ title: 'Informe uma placa de reboque válida.', color: 'warning' })
    return
  }

  const outraPlaca = posicao === 1 ? placaReboqueDois.value : placaReboqueUm.value
  if (outraPlaca && normalizarPlaca(outraPlaca) === placa) {
    toast.add({ title: 'Este reboque já foi selecionado.', color: 'warning' })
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
    toast.add({ title: 'Esta placa está cadastrada como veículo/cavalo.', color: 'warning' })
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
    quantidadeL: capacidadeL,
    forma_pagamento: undefined,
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
    .filter(({ c }) => c.ativo && c.produto_id && c.cliente.trim() && c.forma_pagamento)
)

const gruposPorProduto = computed(() => {
  const grupos = new Map<string, {
    chave: string
    produtoId: string
    nome: string
    cliente: string
    pagamento: string
    notaFiscal: string
    aditivado: boolean
    aditivoLitros: number
    numeros: number[]
    quantidade: number
  }>()
  for (const { c, i } of preenchidos.value) {
    const produtoId = c.produto_id!
    const cliente = c.cliente.trim()
    const pagamento = c.forma_pagamento!
    const notaFiscal = c.nota_fiscal.trim()
    const chave = JSON.stringify([produtoId, cliente.toLocaleLowerCase('pt-BR'), pagamento, c.aditivado, notaFiscal])
    const grupo = grupos.get(chave) ?? {
      chave,
      produtoId,
      nome: produtoItems.value.find(item => item.value === produtoId)?.label || 'Produto',
      cliente,
      pagamento,
      notaFiscal,
      aditivado: c.aditivado,
      aditivoLitros: 0,
      numeros: [],
      quantidade: 0
    }
    grupo.numeros.push(i + 1)
    grupo.quantidade += Number(c.quantidadeL)
    if (grupo.aditivado) {
      grupo.aditivoLitros += Number(c.quantidadeL)
        * Number(regraAditivo(produtoId)?.dose_ml_por_1000_l || 0) / 1_000_000
    }
    grupos.set(chave, grupo)
  }
  return [...grupos.values()]
})

async function salvar() {
  if (salvando.value) return
  try {
    intervaloDiaOperacional(form.data_ordem)
  } catch {
    toast.add({ title: 'Escolha uma data válida para entrada no circuito.', color: 'warning' })
    return
  }
  const capacidadesAvulsas = [
    ...(placaReboqueUmAvulsa.value ? capacidadesReboqueUmAvulso.value : []),
    ...(placaReboqueDoisAvulsa.value ? capacidadesReboqueDoisAvulso.value : [])
  ]
  if (capacidadesAvulsas.some(valor => !Number.isFinite(Number(valor)) || Number(valor) <= 0 || Number(valor) > 200000)) {
    toast.add({ title: 'Informe todas as capacidades dos compartimentos novos, em litros.', color: 'warning' })
    return
  }
  const bocas = compartimentos.value.filter(c => c.ativo)
  if (bocas.some(c => !Number.isFinite(Number(c.quantidadeL)) || Number(c.quantidadeL) <= 0 || Number(c.quantidadeL) > c.capacidadeL)) {
    toast.add({ title: 'Informe quantidade positiva dentro da capacidade do compartimento.', color: 'warning' })
    return
  }
  if (!form.terminal_id) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!placaCavalo.value) {
    toast.add({ title: 'Selecione o veículo.', color: 'warning' })
    return
  }
  if (!placasReboques.value.length) {
    toast.add({ title: 'Selecione ao menos um reboque.', color: 'warning' })
    return
  }
  if (!preenchidos.value.length) {
    toast.add({
      title: 'Preencha ao menos um compartimento (produto, cliente e pagamento).',
      color: 'warning'
    })
    return
  }
  const incompleto = compartimentos.value.findIndex(c =>
    c.ativo && (!c.produto_id || !c.cliente.trim() || !c.forma_pagamento)
  )
  if (incompleto >= 0) {
    toast.add({ title: `Complete o compartimento ${incompleto + 1} ou desative-o.`, color: 'warning' })
    return
  }
  const regraInvalida = compartimentos.value.findIndex(c => c.ativo && c.aditivado && !regraAditivo(c.produto_id))
  if (regraInvalida >= 0) {
    toast.add({ title: `O produto do compartimento ${regraInvalida + 1} não possui regra de aditivação.`, color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { data: ordens, error } = await client.rpc('programar_vendas_com_frota', {
      p_ordem: {
        sentido: 'saida',
        tipo_op: 'venda',
        terminal_id: form.terminal_id,
        empresa_id: form.empresa_id || null,
        data_ordem: form.data_ordem,
        veic_parcial: form.veic_parcial || preenchidos.value.length < compartimentos.value.length,
        placa: placasSelecionadas.value,
        descricao: 'venda programada',
        anp: false,
        motorista_id: conjuntoSelecionado.value?.motorista_id || null,
        transportadora_id: veiculo.value?.transportadora_id || null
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
      p_compartimentos: preenchidos.value.map(({ c, i }) => ({
        numero: i + 1,
        capacidade_l: c.capacidadeL,
        quantidade_amb: Number(c.quantidadeL),
        produto_id: c.produto_id!,
        nota_fiscal: c.nota_fiscal.trim(),
        aditivado: c.aditivado,
        cliente: c.cliente.trim(),
        forma_pagamento: c.forma_pagamento!
      }))
    })
    if (error) throw error

    toast.add({
      title: ordens?.length === 1
        ? `Venda #${ordens[0]?.n_controle ?? ''} criada`
        : `${ordens?.length ?? 0} vendas criadas por produto, cliente, pagamento, aditivação e NF`,
      color: 'success'
    })
    await router.push({ path: '/vendas/programacao', query: { data: form.data_ordem } })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}
</script>

<template>
  <div class="flex w-full max-w-6xl flex-col gap-6">
    <UAlert
      v-if="erroProdutos"
      color="error"
      title="Não foi possível carregar os produtos permitidos neste terminal. Atualize a página."
    />
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Nova venda
        </h1>
        <p class="text-sm text-muted mt-1">
          Programa vendas por produto, cliente, pagamento, aditivação e Nota Fiscal.
        </p>
      </div>
      <UButton
        to="/vendas/programacao"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <div class="grid gap-4 md:grid-cols-2">
        <UFormField
          label="Data de entrada no circuito"
          help="Escolha hoje ou uma data futura. A venda fica na programação e aparece no circuito somente a partir desse dia. Horário de Brasília."
          required
        >
          <UInput
            v-model="form.data_ordem"
            type="date"
            class="w-full"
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
          />
        </UFormField>
        <UFormField label="Empresa">
          <USelect
            v-model="form.empresa_id"
            :items="empresaItems"
            placeholder="Opcional"
            class="w-full"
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
            Informe a capacidade de cada compartimento para montar a venda corretamente.
            Ao programar a venda, o reboque e o conjunto também serão salvos na Gestão de Frota.
          </p>
        </div>

        <div
          v-if="placaReboqueUmAvulsa"
          class="flex flex-col gap-3 rounded-lg border border-default p-4"
        >
          <div class="flex items-center justify-between gap-3">
            <span class="text-sm font-medium">Reboque {{ placaReboqueUmAvulsa }}</span>
            <UButton
              size="xs"
              variant="soft"
              icon="i-lucide-plus"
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
              class="flex-1"
            >
              <LitrosInput
                v-model="capacidadesReboqueUmAvulso[indice]"
                class="w-full"
              />
            </UFormField>
            <UButton
              v-if="capacidadesReboqueUmAvulso.length > 1"
              color="error"
              variant="ghost"
              icon="i-lucide-trash-2"
              aria-label="Remover compartimento"
              @click="removerCompartimentoAvulso(1, indice)"
            />
          </div>
        </div>

        <div
          v-if="placaReboqueDoisAvulsa"
          class="flex flex-col gap-3 rounded-lg border border-default p-4"
        >
          <div class="flex items-center justify-between gap-3">
            <span class="text-sm font-medium">Reboque {{ placaReboqueDoisAvulsa }}</span>
            <UButton
              size="xs"
              variant="soft"
              icon="i-lucide-plus"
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
              class="flex-1"
            >
              <LitrosInput
                v-model="capacidadesReboqueDoisAvulso[indice]"
                class="w-full"
              />
            </UFormField>
            <UButton
              v-if="capacidadesReboqueDoisAvulso.length > 1"
              color="error"
              variant="ghost"
              icon="i-lucide-trash-2"
              aria-label="Remover compartimento"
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
        <div class="grid gap-3 md:grid-cols-2 lg:grid-cols-4">
          <UFormField
            label="Quantidade (L ambiente)"
            required
          >
            <UInput
              v-model="c.quantidadeL"
              type="number"
              :min="0.001"
              :max="c.capacidadeL"
              :step="0.001"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Produto"
            required
          >
            <USelect
              v-model="c.produto_id"
              :items="produtoItems"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Cliente"
            required
          >
            <ClienteBusca
              v-model="c.cliente"
              consultar-anp
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Pagamento"
            required
          >
            <USelect
              v-model="c.forma_pagamento"
              :items="FORMAS_PAGAMENTO"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Nota Fiscal (opcional)"
            help="Informe se disponível. Pode repetir a mesma nota em outros compartimentos. Preserve os zeros à esquerda."
          >
            <UInput
              v-model="c.nota_fiscal"
              placeholder="Número da NF"
              class="w-full"
            />
          </UFormField>
          <UFormField
            v-if="regraAditivo(c.produto_id)"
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
        </div>
      </template>
    </CircuitoCompartimentosVeiculo>

    <UCard v-if="gruposPorProduto.length">
      <h2 class="font-medium mb-2">
        Vendas que serão criadas
      </h2>
      <div
        v-for="grupo in gruposPorProduto"
        :key="grupo.chave"
        class="text-sm text-muted"
      >
        {{ grupo.nome }} · {{ grupo.cliente }} · compartimento{{ grupo.numeros.length > 1 ? 's' : '' }}
        {{ grupo.numeros.join(' e ') }} · {{ grupo.quantidade.toLocaleString('pt-BR') }} L
        <template v-if="grupo.aditivado">
          · aditivado · previsão {{ grupo.aditivoLitros.toLocaleString('pt-BR', { maximumFractionDigits: 3 }) }} L de aditivo
        </template>
        · NF {{ grupo.notaFiscal || 'não informada' }}
      </div>
    </UCard>

    <div class="flex justify-end gap-2">
      <UButton
        to="/vendas/programacao"
        variant="ghost"
        color="neutral"
      >
        Cancelar
      </UButton>
      <UButton
        :loading="salvando"
        icon="i-lucide-check"
        @click="salvar"
      >
        Programar {{ gruposPorProduto.length === 1 ? 'venda' : 'vendas' }}
      </UButton>
    </div>
  </div>
</template>
