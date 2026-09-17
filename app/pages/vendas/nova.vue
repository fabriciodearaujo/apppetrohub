<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { FORMAS_PAGAMENTO } from '~/utils/circuito'
import { m3ParaLitros } from '~/utils/frota'
import { cadastroEhReboque } from '~/utils/frotaClassificacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()

type Compartimento = {
  capacidadeL: number
  produto_id: string | undefined
  cliente: string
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

const { data: veiculos } = await useAsyncData('venda-veiculos', async () => {
  const { data, error } = await client
    .from('veiculos')
    .select('id, placa, tanques, tipo')
    .eq('status', 'ativo')
    .order('placa')
  if (error) throw error
  return data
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
    .filter(p => p.ativo && p.permite_venda)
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
    capacidadeL,
    produto_id: undefined,
    cliente: '',
    forma_pagamento: undefined,
    ativo: true
  }))
})

const preenchidos = computed(() =>
  compartimentos.value
    .map((c, i) => ({ c, i }))
    .filter(({ c }) => c.ativo && c.produto_id && c.cliente.trim() && c.forma_pagamento)
)

const gruposPorProduto = computed(() => {
  const grupos = new Map<string, { produtoId: string, nome: string, numeros: number[], quantidade: number }>()
  for (const { c, i } of preenchidos.value) {
    const produtoId = c.produto_id!
    const grupo = grupos.get(produtoId) ?? {
      produtoId,
      nome: produtoItems.value.find(item => item.value === produtoId)?.label || 'Produto',
      numeros: [],
      quantidade: 0
    }
    grupo.numeros.push(i + 1)
    grupo.quantidade += c.capacidadeL
    grupos.set(produtoId, grupo)
  }
  return [...grupos.values()]
})

async function salvar() {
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
  for (const grupo of gruposPorProduto.value) {
    const selecionados = preenchidos.value.filter(({ c }) =>
      c.produto_id === grupo.produtoId
    )
    if (new Set(selecionados.map(({ c }) => `${c.cliente.trim().toLocaleLowerCase('pt-BR')}|${c.forma_pagamento}`)).size > 1) {
      toast.add({ title: `${grupo.nome}: informe o mesmo cliente e pagamento nos compartimentos que formarão uma única venda.`, color: 'warning' })
      return
    }
  }

  salvando.value = true
  try {
    const { data: ordens, error } = await client.rpc('criar_ordens_por_produto', {
      p_ordem: {
        sentido: 'saida',
        tipo_op: 'venda',
        terminal_id: form.terminal_id,
        empresa_id: form.empresa_id || null,
        data_ordem: form.data_ordem,
        veic_parcial: form.veic_parcial || preenchidos.value.length < compartimentos.value.length,
        placa: placasSelecionadas.value,
        descricao: 'venda comum',
        anp: false
      },
      p_compartimentos: preenchidos.value.map(({ c, i }) => ({
        numero: i + 1,
        capacidade_l: c.capacidadeL,
        quantidade_amb: c.capacidadeL,
        produto_id: c.produto_id!,
        cliente: c.cliente.trim(),
        forma_pagamento: c.forma_pagamento!
      }))
    })
    if (error) throw error

    toast.add({
      title: ordens?.length === 1
        ? `Venda #${ordens[0]?.n_controle ?? ''} criada`
        : `${ordens?.length ?? 0} vendas criadas, uma por produto`,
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
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Nova venda
        </h1>
        <p class="text-sm text-muted mt-1">
          Programa uma venda por produto, reunindo os compartimentos iguais.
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
        <div class="grid gap-3 md:grid-cols-3">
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
        </div>
      </template>
    </CircuitoCompartimentosVeiculo>

    <UCard v-if="gruposPorProduto.length">
      <h2 class="font-medium mb-2">
        Vendas que serão criadas
      </h2>
      <p
        v-for="grupo in gruposPorProduto"
        :key="grupo.produtoId"
        class="text-sm text-muted"
      >
        {{ grupo.nome }} · compartimento{{ grupo.numeros.length > 1 ? 's' : '' }}
        {{ grupo.numeros.join(' e ') }} · {{ grupo.quantidade.toLocaleString('pt-BR') }} L
      </p>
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
