<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { FORMAS_PAGAMENTO } from '~/utils/circuito'
import { m3ParaLitros } from '~/utils/frota'
import { cadastroEhReboque } from '~/utils/frotaClassificacao'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'
import { conferirProgramacaoPedido, saldoItemPedido } from '~/utils/pedidosVenda'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()
const route = useRoute()

type Compartimento = {
  pedido_id: string | undefined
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
const reboqueUmId = ref<string | undefined>()
const reboqueDoisId = ref<string | undefined>()
const form = reactive({
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  data_ordem: new Date().toISOString().slice(0, 10),
  veic_parcial: false
})
const compartimentos = ref<Compartimento[]>([])
const { ids: produtosPermitidos, error: erroProdutos } = await useProdutosOperacao(() => form.terminal_id, 'venda')
const { data: pedidosData, error: pedidosErro } = await useAsyncData('programacao-pedidos', async () => {
  const pedidos = await buscarTodasPaginas(async (inicio, fim) => client.from('pedidos_venda').select('*').eq('status', 'confirmado').order('numero').range(inicio, fim))
  const programacoes = await buscarTodasPaginas(async (inicio, fim) => client.from('pedidos_venda_programacoes').select('*').order('id').range(inicio, fim))
  return { pedidos, programacoes }
})
const pedidosDisponiveis = computed(() => (pedidosData.value?.pedidos ?? []).filter(p => p.terminal_id === form.terminal_id && p.itens.some(i => saldoItemPedido(p, i, pedidosData.value?.programacoes ?? []) > 0)))
const pedidoItems = computed(() => pedidosDisponiveis.value.map(p => ({ label: `#${p.numero} · ${p.cliente}`, value: p.id })))
function selecionarPedido(c: Compartimento) {
  const pedido = pedidosDisponiveis.value.find(p => p.id === c.pedido_id)
  c.cliente = pedido?.cliente ?? ''
  const item = pedido?.itens.length === 1 ? pedido.itens[0] : undefined
  c.produto_id = item?.produto_id
  c.aditivado = item?.aditivado ?? false
}
function saldoBoca(c: Compartimento) {
  const pedido = pedidosDisponiveis.value.find(p => p.id === c.pedido_id)
  const item = pedido?.itens.find(i => i.produto_id === c.produto_id && i.aditivado === c.aditivado)
  return pedido && item ? saldoItemPedido(pedido, item, pedidosData.value?.programacoes ?? []).toLocaleString('pt-BR') + ' L' : 'Selecione produto e aditivação do pedido'
}
watch(() => form.terminal_id, () => {
  for (const c of compartimentos.value) {
    c.pedido_id = undefined
    selecionarPedido(c)
  }
})

const { data: veiculos } = await useAsyncData('venda-veiculos', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client
      .from('veiculos')
      .select('id, placa, tanques, tipo')
      .eq('status', 'ativo')
      .order('placa')
      .range(inicio, fim)
    return { data, error }
  })
})

const { data: conjuntos } = await useAsyncData('venda-conjuntos', async () => {
  const { data, error } = await client
    .from('conjuntos')
    .select('cavalo_id, reboque_um_id, reboque_dois_id')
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
    const itens = pedidosDisponiveis.value.find(p => p.id === c.pedido_id)?.itens.filter(it => it.produto_id === c.produto_id)
    c.aditivado = itens?.length === 1 ? itens[0]!.aditivado : regraAditivo(c.produto_id)?.padrao_aditivado ?? false
  })
})

const idsReboquesVinculados = computed(() => new Set(
  (conjuntos.value ?? []).flatMap(conjunto => [
    conjunto.reboque_um_id,
    conjunto.reboque_dois_id
  ]).filter((id): id is string => Boolean(id))
))
const ehReboque = (veiculo: NonNullable<typeof veiculos.value>[number]) =>
  idsReboquesVinculados.value.has(veiculo.id) || cadastroEhReboque(veiculo)
const veiculoItems = computed(() =>
  (veiculos.value ?? [])
    .filter(veiculo => !ehReboque(veiculo))
    .map(v => ({ label: v.placa, value: v.id }))
)
const reboqueUmItems = computed(() =>
  (veiculos.value ?? [])
    .filter(v => ehReboque(v) && v.id !== reboqueDoisId.value)
    .map(v => ({ label: v.placa, value: v.id }))
)
const reboqueDoisItems = computed(() =>
  (veiculos.value ?? [])
    .filter(v => ehReboque(v) && v.id !== reboqueUmId.value)
    .map(v => ({ label: v.placa, value: v.id }))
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

const veiculo = computed(() => veiculos.value?.find(v => v.id === veiculoId.value))
const reboquesSelecionados = computed(() => [reboqueUmId.value, reboqueDoisId.value]
  .filter((id): id is string => Boolean(id))
  .map(id => veiculos.value?.find(item => item.id === id))
  .filter((item): item is NonNullable<typeof item> => Boolean(item)))
const placasSelecionadas = computed(() => [
  ...(veiculo.value ? [veiculo.value.placa] : []),
  ...reboquesSelecionados.value.map(item => item.placa)
])

watch(veiculoId, (id) => {
  const conjunto = conjuntos.value?.find(item => item.cavalo_id === id)
  reboqueUmId.value = conjunto?.reboque_um_id || undefined
  reboqueDoisId.value = conjunto?.reboque_dois_id || undefined
})

watch([veiculoId, reboqueUmId, reboqueDoisId], () => {
  if (!veiculo.value || !reboquesSelecionados.value.length) {
    compartimentos.value = []
    return
  }
  const tanques = reboquesSelecionados.value.flatMap(reboque => reboque.tanques || [])
  const litrosArr = m3ParaLitros(tanques)
  if (!litrosArr.length) {
    compartimentos.value = []
    toast.add({
      title: 'Os reboques selecionados não possuem tanques cadastrados. Revise em Frota.',
      color: 'warning'
    })
    return
  }
  compartimentos.value = litrosArr.map(capacidadeL => ({
    pedido_id: pedidosDisponiveis.value.find(p => p.id === route.query.pedido)?.id,
    quantidadeL: capacidadeL,
    capacidadeL,
    produto_id: undefined,
    aditivado: false,
    cliente: '',
    nota_fiscal: '',
    forma_pagamento: undefined,
    ativo: true
  }))
  for (const c of compartimentos.value) selecionarPedido(c)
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
    const chave = JSON.stringify([produtoId, cliente.toLocaleLowerCase('pt-BR'), pagamento, c.aditivado, notaFiscal, c.pedido_id])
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
  const bocas = compartimentos.value.filter(c => c.ativo)
  const divergencia = conferirProgramacaoPedido(bocas.map(c => ({ ...c, quantidade_amb: Number(c.quantidadeL) })), pedidosData.value?.pedidos ?? [], pedidosData.value?.programacoes ?? [], form.terminal_id)
  if (divergencia || bocas.some(c => Number(c.quantidadeL) > c.capacidadeL)) {
    toast.add({ title: divergencia || 'Quantidade supera a capacidade do compartimento.', color: 'warning' })
    return
  }
  if (!form.terminal_id) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!veiculo.value) {
    toast.add({ title: 'Selecione o veículo.', color: 'warning' })
    return
  }
  if (!reboquesSelecionados.value.length) {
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
  const semNota = compartimentos.value.findIndex(c => c.ativo && !c.nota_fiscal.trim())
  if (semNota >= 0) {
    toast.add({ title: `Informe a Nota Fiscal do compartimento ${semNota + 1}.`, color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { data: ordens, error } = await client.rpc('criar_vendas_programadas_com_aditivacao', {
      p_ordem: {
        sentido: 'saida',
        tipo_op: 'venda',
        terminal_id: form.terminal_id,
        empresa_id: form.empresa_id || null,
        data_ordem: form.data_ordem,
        veic_parcial: form.veic_parcial || preenchidos.value.length < compartimentos.value.length,
        placa: placasSelecionadas.value,
        descricao: 'venda programada',
        anp: false
      },
      p_compartimentos: preenchidos.value.map(({ c, i }) => ({
        pedido_id: c.pedido_id!,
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
    await router.push('/vendas/programacao')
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

    <UAlert
      v-if="pedidosErro"
      color="error"
      title="Não foi possível carregar os pedidos. Atualize a página antes de programar."
    />
    <UButton
      to="/vendas/pedidos"
      variant="soft"
      class="self-start"
    >
      Consultar / criar pedido de venda
    </UButton>
    <UCard>
      <div class="grid gap-4 md:grid-cols-2">
        <UFormField
          label="Data"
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
          required
        >
          <UInputMenu
            v-model="veiculoId"
            :items="veiculoItems"
            value-key="value"
            placeholder="Digite a placa"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Reboque 1">
          <UInputMenu
            v-model="reboqueUmId"
            :items="reboqueUmItems"
            value-key="value"
            clear
            placeholder="Digite a placa"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Reboque 2">
          <UInputMenu
            v-model="reboqueDoisId"
            :items="reboqueDoisItems"
            value-key="value"
            clear
            placeholder="Digite a placa"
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

    <CircuitoCompartimentosVeiculo
      v-model:compartimentos="compartimentos"
      :placa="placasSelecionadas.join(' / ')"
    >
      <template #default="{ compartimento: c }">
        <div class="grid gap-3 md:grid-cols-2 lg:grid-cols-4">
          <UFormField
            label="Pedido confirmado"
            required
            :help="`Saldo disponível: ${saldoBoca(c)}`"
          >
            <UInputMenu
              v-model="c.pedido_id"
              :items="pedidoItems"
              value-key="value"
              class="w-full"
              @update:model-value="selecionarPedido(c)"
            />
          </UFormField>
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
            <UInput
              v-model="c.cliente"
              readonly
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
            label="Nota Fiscal"
            required
            help="NF desta boca. Pode repetir a mesma nota em outros compartimentos. Preserve os zeros à esquerda."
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
