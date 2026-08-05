<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { m3ParaLitros } from '~/utils/frota'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()
const { lookupAlcool, lookupPetroleo } = useConversao()

type Compartimento = {
  capacidadeL: number
  ativo: boolean
  produto_id: string | undefined
  quantidade_amb: string
  quantidade_20: string
  temperatura: string
  densidade: string
  densidade_20: number | null
  fator_correcao: number | null
  calculando: boolean
}

const salvando = ref(false)
const veiculoId = ref<string | undefined>()
const compartimentos = ref<Compartimento[]>([])

const form = reactive({
  sentido: 'saida' as 'entrada' | 'saida',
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
  { label: 'Transferência', value: 'transf' },
  { label: 'Outro', value: 'outro' }
]

const sentidoItems = [
  { label: 'Entrada', value: 'entrada' },
  { label: 'Saída', value: 'saida' }
]

const { data: veiculos } = await useAsyncData('circ-ordem-veic', async () => {
  const { data, error } = await client
    .from('veiculos')
    .select('id, placa, tanques')
    .eq('status', 'ativo')
    .order('placa')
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
    .select('id, nome, nome_dois, ativo, tabela_alcool')
    .order('nome')
  if (error) throw error
  return data
})

const veiculoItems = computed(() =>
  (veiculos.value ?? []).map(v => ({ label: v.placa, value: v.id }))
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

const veiculo = computed(() => veiculos.value?.find(v => v.id === veiculoId.value))

function novoCompartimento(capacidadeL: number): Compartimento {
  return {
    capacidadeL,
    ativo: true,
    produto_id: undefined,
    quantidade_amb: String(capacidadeL),
    quantidade_20: '',
    temperatura: '',
    densidade: '',
    densidade_20: null,
    fator_correcao: null,
    calculando: false
  }
}

watch(veiculoId, (id) => {
  const v = veiculos.value?.find(x => x.id === id)
  if (!v) {
    compartimentos.value = []
    return
  }
  const litrosArr = m3ParaLitros(v.tanques || [])
  if (!litrosArr.length) {
    compartimentos.value = []
    toast.add({
      title: 'Veículo sem tanques cadastrados. Cadastre em Frota.',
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
const total20 = computed(() =>
  preenchidos.value.reduce((acc, { c }) => {
    const q20 = Number(c.quantidade_20 || c.quantidade_amb)
    return acc + (q20 || 0)
  }, 0)
)

function numOrNull(v: string) {
  const n = Number(String(v).replace(',', '.'))
  return Number.isFinite(n) && String(v).trim() !== '' ? n : null
}

async function recalcular20(c: Compartimento) {
  const temp = numOrNull(c.temperatura)
  const dens = numOrNull(c.densidade)
  const qAmb = numOrNull(c.quantidade_amb)

  if (temp == null || dens == null) {
    c.densidade_20 = null
    c.fator_correcao = null
    return
  }

  c.calculando = true
  try {
    const prod = produtos.value?.find(p => p.id === c.produto_id)
    const r = prod?.tabela_alcool
      ? await lookupAlcool(temp, dens)
      : await lookupPetroleo(temp, dens)
    c.densidade_20 = r.dens20
    c.fator_correcao = r.fcv
    if (qAmb != null && r.fcv != null) {
      c.quantidade_20 = String(Number((qAmb * r.fcv).toFixed(3)))
    }
  } catch {
    toast.add({ title: 'Não foi possível calcular correção a 20 °C.', color: 'warning' })
  } finally {
    c.calculando = false
  }
}

async function salvar() {
  if (!form.terminal_id) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  if (!veiculo.value) {
    toast.add({ title: 'Selecione o veículo.', color: 'warning' })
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
    const placa = [veiculo.value.placa]

    if (form.nota_fiscal.trim()) {
      const { error: nfError } = await client.from('notas_fiscais').insert({
        ordem_id: ordem.id,
        origem: form.origem.trim() || null,
        nota_fiscal: form.nota_fiscal.trim(),
        data_emissao: form.data_emissao || null,
        quantidade_amb: totalAmb.value,
        quantidade_20: total20.value || totalAmb.value,
        produto_id: preenchidos.value[0]?.c.produto_id || null,
        valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
        valor_nf: form.valor_nf ? Number(form.valor_nf) : null
      })
      if (nfError) throw nfError
    }

    const rows = preenchidos.value.map(({ c, i }) => {
      const qAmb = Number(c.quantidade_amb)
      const q20 = Number(c.quantidade_20 || c.quantidade_amb)
      return {
        ordem_id: ordem.id,
        tipo_op: form.tipo_op,
        tipo_mov: form.sentido,
        tipo_mov_orig: isEntrada ? null : 'saida',
        tipo_mov_dest: isEntrada ? 'entrada' : null,
        produto_id: c.produto_id!,
        qtd_faturada: qAmb,
        saida_amb: isEntrada ? 0 : qAmb,
        saida_vinte: isEntrada ? 0 : q20,
        entrada_amb: isEntrada ? qAmb : 0,
        entrada_vinte: isEntrada ? q20 : 0,
        cliente,
        nota_fiscal: form.nota_fiscal.trim() || null,
        placa,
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
        n_compartimento: i + 1,
        temperatura_declarada: numOrNull(c.temperatura),
        densidade_observada_declarada: numOrNull(c.densidade),
        densidade_20_declarada: c.densidade_20,
        fator_correcao_declarado: c.fator_correcao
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
          label="Veículo"
          required
        >
          <USelect
            v-model="veiculoId"
            :items="veiculoItems"
            placeholder="Selecione a placa"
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
      :placa="veiculo?.placa"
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
              @update:model-value="recalcular20(c)"
            />
          </UFormField>
          <UFormField
            label="Qtd ambiente (L)"
            required
          >
            <UInput
              v-model="c.quantidade_amb"
              type="number"
              class="w-full"
              @blur="recalcular20(c)"
            />
          </UFormField>
          <UFormField label="Qtd a 20 °C (L)">
            <UInput
              v-model="c.quantidade_20"
              type="number"
              class="w-full"
              :placeholder="c.calculando ? 'Calculando…' : 'Opcional'"
            />
          </UFormField>
          <UFormField label="Temperatura (°C)">
            <UInput
              v-model="c.temperatura"
              type="number"
              step="0.1"
              class="w-full"
              @blur="recalcular20(c)"
            />
          </UFormField>
          <UFormField label="Densidade observada">
            <UInput
              v-model="c.densidade"
              type="number"
              step="0.0001"
              class="w-full"
              @blur="recalcular20(c)"
            />
          </UFormField>
          <p
            v-if="c.densidade_20 != null || c.fator_correcao != null"
            class="md:col-span-2 text-xs text-muted"
          >
            dens 20 °C {{ c.densidade_20 ?? '—' }}
            · FCV {{ c.fator_correcao ?? '—' }}
          </p>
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
        Totais dos compartimentos: {{ totalAmb.toLocaleString('pt-BR') }} L amb
        · {{ total20.toLocaleString('pt-BR') }} L a 20 °C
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
