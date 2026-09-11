<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { m3ParaLitros, normalizarPlaca } from '~/utils/frota'
import { cadastroEhReboque } from '~/utils/frotaClassificacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()

type Compartimento = {
  capacidadeL: number
  ativo: boolean
  produto_id: string | undefined
  quantidade_amb: string
}

const salvando = ref(false)
const veiculoId = ref<string | undefined>()
const placaCavaloAvulsa = ref('')
const reboqueUmId = ref<string | undefined>()
const reboqueDoisId = ref<string | undefined>()
const compartimentos = ref<Compartimento[]>([])

const form = reactive({
  sentido: 'entrada' as 'entrada' | 'saida',
  tipo_op: 'compra',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  data_ordem: new Date().toISOString().slice(0, 10),
  origem: '',
  destino: '',
  nota_fiscal: '',
  data_emissao: new Date().toISOString().slice(0, 10),
  valor_unit: '',
  valor_nf: '',
  veic_parcial: false
})

const tipoOpItems = [
  { label: 'Compra', value: 'compra' },
  { label: 'Venda', value: 'venda' },
  { label: 'Outro', value: 'outro' }
]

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
  const { data, error } = await client
    .from('veiculos')
    .select('id, placa, tanques, transportadora_id, tipo')
    .eq('status', 'ativo')
    .order('placa')
  if (error) throw error
  return data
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
    .select('id, nome, nome_dois, ativo')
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
const PREFIXO_CAVALO_AVULSO = 'avulso:'
const veiculoItems = computed(() => {
  const cadastrados = (veiculos.value ?? [])
    .filter(veiculo => !ehReboque(veiculo))
    .map(v => ({ label: v.placa, value: v.id }))
  if (!placaCavaloAvulsa.value) return cadastrados
  return [
    { label: `${placaCavaloAvulsa.value} · não cadastrado`, value: `${PREFIXO_CAVALO_AVULSO}${placaCavaloAvulsa.value}` },
    ...cadastrados
  ]
})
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
  (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

const veiculoCadastradoId = computed(() =>
  veiculoId.value?.startsWith(PREFIXO_CAVALO_AVULSO) ? undefined : veiculoId.value
)
const veiculo = computed(() => veiculos.value?.find(v => v.id === veiculoCadastradoId.value))
const placaCavalo = computed(() => veiculo.value?.placa || placaCavaloAvulsa.value)
const conjuntoSelecionado = computed(() =>
  conjuntos.value?.find(conjunto => conjunto.cavalo_id === veiculoCadastradoId.value)
)

const reboquesSelecionados = computed(() => {
  const ids = [reboqueUmId.value, reboqueDoisId.value].filter(
    (id): id is string => Boolean(id)
  )
  return ids
    .map(id => veiculos.value?.find(item => item.id === id))
    .filter((item): item is NonNullable<typeof item> => Boolean(item))
})

const placasSelecionadas = computed(() => [
  ...(placaCavalo.value ? [placaCavalo.value] : []),
  ...reboquesSelecionados.value.map(item => item.placa)
])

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
  veiculoId.value = `${PREFIXO_CAVALO_AVULSO}${placa}`
}

function selecionarVeiculo(valor: string | undefined) {
  veiculoId.value = valor
  if (!valor?.startsWith(PREFIXO_CAVALO_AVULSO)) placaCavaloAvulsa.value = ''
}

function novoCompartimento(capacidadeL: number): Compartimento {
  return {
    capacidadeL,
    ativo: true,
    produto_id: undefined,
    quantidade_amb: String(capacidadeL)
  }
}

watch(veiculoId, () => {
  const conjunto = conjuntos.value?.find(item => item.cavalo_id === veiculoCadastradoId.value)
  reboqueUmId.value = conjunto?.reboque_um_id || undefined
  reboqueDoisId.value = conjunto?.reboque_dois_id || undefined
})

watch([veiculoId, reboqueUmId, reboqueDoisId], () => {
  if (!placaCavalo.value) {
    compartimentos.value = []
    return
  }
  if (!reboquesSelecionados.value.length) {
    compartimentos.value = []
    return
  }
  const tanquesReboques = reboquesSelecionados.value.flatMap(reboque => reboque.tanques || [])
  const litrosArr = m3ParaLitros(tanquesReboques)
  if (!litrosArr.length) {
    compartimentos.value = []
    toast.add({
      title: 'Os reboques selecionados não possuem tanques cadastrados. Revise em Frota.',
      color: 'warning'
    })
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

async function salvar() {
  if (form.tipo_op === 'compra' && form.sentido !== 'entrada') {
    toast.add({ title: 'Compra deve ser uma entrada no terminal.', color: 'warning' })
    return
  }
  if (form.tipo_op === 'venda' && form.sentido !== 'saida') {
    toast.add({ title: 'Venda deve ser uma saída do terminal.', color: 'warning' })
    return
  }
  if (!form.terminal_id) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!placaCavalo.value) {
    toast.add({ title: 'Selecione ou informe a placa do veículo.', color: 'warning' })
    return
  }
  if (!reboquesSelecionados.value.length) {
    toast.add({ title: 'Selecione ao menos um reboque.', color: 'warning' })
    return
  }
  if (!preenchidos.value.length) {
    toast.add({
      title: 'Preencha ao menos um compartimento (produto e quantidade).',
      color: 'warning'
    })
    return
  }
  for (const { c, i } of preenchidos.value) {
    const qAmb = Number(c.quantidade_amb)
    if (qAmb > c.capacidadeL) {
      toast.add({
        title: `Tanque ${i + 1}: quantidade acima da capacidade (${c.capacidadeL.toLocaleString('pt-BR')} L).`,
        color: 'warning'
      })
      return
    }
  }

  salvando.value = true
  try {
    const isEntrada = form.sentido === 'entrada'
    const veicParcial = form.veic_parcial
      || preenchidos.value.length < compartimentos.value.length

    const { data: ordem, error: ordemError } = await client
      .from('ordens')
      .insert({
        empresa_id: form.empresa_id || null,
        usuario_id: auth.usuario?.id || null,
        tipo: form.tipo_op,
        data_ordem: form.data_ordem,
        terminal_id: form.terminal_id,
        terminal_id_orig: isEntrada ? null : form.terminal_id,
        terminal_id_dest: isEntrada ? form.terminal_id : null,
        veic_parcial: veicParcial,
        status_term_orig: '1',
        status_term_dest: '1'
      })
      .select('id, n_controle')
      .single()

    if (ordemError) throw ordemError

    const cliente = (isEntrada ? form.origem : form.destino).trim() || null
    const dataMov = new Date(`${form.data_ordem}T12:00:00`).toISOString()
    const placa = placasSelecionadas.value

    if (form.nota_fiscal.trim()) {
      const { error: nfError } = await client.from('notas_fiscais').insert({
        ordem_id: ordem.id,
        origem: form.origem.trim() || null,
        nota_fiscal: form.nota_fiscal.trim(),
        data_emissao: form.data_emissao || null,
        quantidade_amb: totalAmb.value,
        quantidade_20: null,
        produto_id: preenchidos.value[0]?.c.produto_id || null,
        valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
        valor_nf: form.valor_nf ? Number(form.valor_nf) : null
      })
      if (nfError) throw nfError
    }

    const rows = preenchidos.value.map(({ c, i }) => {
      const qAmb = Number(c.quantidade_amb)
      return {
        ordem_id: ordem.id,
        tipo_op: form.tipo_op,
        tipo_mov: form.sentido,
        tipo_mov_orig: isEntrada ? null : 'saida',
        tipo_mov_dest: isEntrada ? 'entrada' : null,
        produto_id: c.produto_id!,
        qtd_faturada: qAmb,
        saida_amb: isEntrada ? 0 : qAmb,
        saida_vinte: null,
        entrada_amb: isEntrada ? qAmb : 0,
        entrada_vinte: null,
        cliente,
        nota_fiscal: form.nota_fiscal.trim() || null,
        placa,
        motorista_id: conjuntoSelecionado.value?.motorista_id || null,
        transportadora_id: veiculo.value?.transportadora_id || null,
        seta_carregada: isEntrada,
        status_circuito_orig: '1',
        status_circuito_dest: '1',
        valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
        valor_nf: form.valor_nf ? Number(form.valor_nf) : null,
        usuario_id: auth.usuario?.id || null,
        empresa_id: form.empresa_id || null,
        data_mov: dataMov,
        data_descarga: isEntrada ? dataMov : null,
        terminal_orig_id: isEntrada ? null : form.terminal_id!,
        terminal_dest_id: isEntrada ? form.terminal_id! : null,
        descricao: `ordem circuito (${form.tipo_op})`,
        n_compartimento: i + 1
      }
    })

    const { error } = await client.from('movimentacoes').insert(rows)
    if (error) throw error

    toast.add({
      title: `Ordem #${ordem.n_controle ?? ''} criada`,
      color: 'success'
    })
    await router.push('/circuito/visao-geral')
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-3xl">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Criar ordem
        </h1>
        <p class="text-sm text-muted mt-1">
          Entrada ou saída por compartimento do veículo, com NF opcional.
        </p>
      </div>
      <UButton
        to="/circuito/visao-geral"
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
          label="Sentido"
          required
        >
          <USelect
            v-model="form.sentido"
            :items="sentidoItems"
            :disabled="sentidoComercialBloqueado"
            class="w-full"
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
          />
        </UFormField>
        <UFormField
          label="Veículo / cavalo"
          help="Se a placa não estiver cadastrada, digite-a e escolha “Usar placa”."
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
        <UFormField
          v-if="form.sentido === 'entrada'"
          label="Origem"
        >
          <UInput
            v-model="form.origem"
            class="w-full"
          />
        </UFormField>
        <UFormField
          v-else
          label="Destino / cliente"
        >
          <UInput
            v-model="form.destino"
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
            />
          </UFormField>
          <UFormField
            label="Qtd ambiente (L)"
            required
          >
            <LitrosInput
              v-model="c.quantidade_amb"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
    </CircuitoCompartimentosVeiculo>

    <UCard>
      <h2 class="font-medium mb-4">
        Nota fiscal
      </h2>
      <div class="grid gap-4 md:grid-cols-2">
        <UFormField label="Número NF">
          <UInput
            v-model="form.nota_fiscal"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Emissão">
          <UInput
            v-model="form.data_emissao"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Valor unitário">
          <UInput
            v-model="form.valor_unit"
            type="number"
            step="0.0001"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Valor NF">
          <UInput
            v-model="form.valor_nf"
            type="number"
            step="0.01"
            class="w-full"
          />
        </UFormField>
      </div>
      <p
        v-if="preenchidos.length"
        class="mt-3 text-xs text-muted"
      >
        Total dos compartimentos: {{ totalAmb.toLocaleString('pt-BR') }} L ambiente
      </p>
    </UCard>

    <div class="flex justify-end gap-2">
      <UButton
        to="/circuito/visao-geral"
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
        Criar ordem
      </UButton>
    </div>
  </div>
</template>
