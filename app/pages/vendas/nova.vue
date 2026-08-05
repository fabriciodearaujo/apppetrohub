<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { FORMAS_PAGAMENTO } from '~/utils/circuito'
import { m3ParaLitros } from '~/utils/frota'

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
    .select('id, placa, tanques')
    .eq('status', 'ativo')
    .order('placa')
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
    .select('id, nome, nome_dois, ativo')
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

watch(veiculoId, (id) => {
  const v = veiculos.value?.find(x => x.id === id)
  if (!v) {
    compartimentos.value = []
    return
  }
  const litrosArr = m3ParaLitros(v.tanques || [])
  compartimentos.value = litrosArr.map(capacidadeL => ({
    capacidadeL,
    produto_id: undefined,
    cliente: '',
    forma_pagamento: undefined,
    ativo: true
  }))
})

const preenchidos = computed(() =>
  compartimentos.value.filter(
    c => c.ativo && c.produto_id && c.cliente.trim() && c.forma_pagamento
  )
)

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
      title: 'Preencha ao menos um compartimento (produto, cliente e pagamento).',
      color: 'warning'
    })
    return
  }

  salvando.value = true
  try {
    const { data: ordem, error: ordemError } = await client
      .from('ordens')
      .insert({
        empresa_id: form.empresa_id || null,
        usuario_id: auth.usuario?.id || null,
        tipo: 'venda',
        data_ordem: form.data_ordem,
        terminal_id: form.terminal_id,
        terminal_id_orig: form.terminal_id,
        veic_parcial: form.veic_parcial || preenchidos.value.length < compartimentos.value.length,
        status_term_orig: '1',
        status_term_dest: '1'
      })
      .select('id, n_controle')
      .single()

    if (ordemError) throw ordemError

    const placa = [veiculo.value.placa]
    const agora = new Date().toISOString()
    const rows = preenchidos.value.map(c => ({
      ordem_id: ordem.id,
      tipo_op: 'venda',
      tipo_mov: 'saida',
      tipo_mov_orig: 'saida',
      produto_id: c.produto_id!,
      qtd_faturada: c.capacidadeL,
      saida_amb: c.capacidadeL,
      saida_vinte: 0,
      entrada_amb: 0,
      entrada_vinte: 0,
      descricao: 'venda comum',
      placa,
      cliente: c.cliente.trim(),
      forma_pagamento: c.forma_pagamento!,
      anp: false,
      status_circuito_orig: '1',
      usuario_id: auth.usuario?.id || null,
      empresa_id: form.empresa_id || null,
      data_mov: agora,
      terminal_orig_id: form.terminal_id!
    }))

    const { error } = await client.from('movimentacoes').insert(rows)
    if (error) throw error

    toast.add({
      title: `Venda #${ordem.n_controle ?? ''} criada`,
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
  <div class="flex flex-col gap-6 max-w-3xl">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Nova venda
        </h1>
        <p class="text-sm text-muted mt-1">
          Programa carregamento por compartimento do veículo.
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
      </div>
      <div class="mt-4">
        <UCheckbox
          v-model="form.veic_parcial"
          label="Veículo parcial (nem todos os tanques)"
        />
      </div>
    </UCard>

    <UCard v-if="compartimentos.length">
      <h2 class="font-medium mb-4">
        Compartimentos — {{ veiculo?.placa }}
      </h2>
      <div class="flex flex-col gap-4">
        <div
          v-for="(c, i) in compartimentos"
          :key="i"
          class="rounded-lg border border-default p-4 flex flex-col gap-3"
        >
          <div class="flex items-center justify-between gap-2">
            <span class="text-sm font-medium">
              Tanque {{ i + 1 }} · {{ c.capacidadeL.toLocaleString('pt-BR') }} L
            </span>
            <UCheckbox
              v-model="c.ativo"
              label="Incluir"
            />
          </div>
          <div
            v-if="c.ativo"
            class="grid gap-3 md:grid-cols-3"
          >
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
        </div>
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
        Programar venda
      </UButton>
    </div>
  </div>
</template>
