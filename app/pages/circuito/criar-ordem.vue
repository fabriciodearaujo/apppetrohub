<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const router = useRouter()

const salvando = ref(false)

const form = reactive({
  sentido: 'saida' as 'entrada' | 'saida',
  tipo_op: 'compra',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  data_ordem: new Date().toISOString().slice(0, 10),
  produto_id: undefined as string | undefined,
  placa: '',
  origem: '',
  destino: '',
  nota_fiscal: '',
  data_emissao: new Date().toISOString().slice(0, 10),
  quantidade_amb: '',
  quantidade_20: '',
  valor_unit: '',
  valor_nf: ''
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

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)
const empresaItems = computed(() =>
  (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id }))
)
const produtoItems = computed(() =>
  (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

async function salvar() {
  const qAmb = Number(form.quantidade_amb)
  const q20 = Number(form.quantidade_20 || form.quantidade_amb)
  if (!form.terminal_id || !form.produto_id || !qAmb) {
    toast.add({ title: 'Preencha terminal, produto e quantidade.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const isEntrada = form.sentido === 'entrada'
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
        status_term_orig: '1',
        status_term_dest: '1'
      })
      .select('id, n_controle')
      .single()

    if (ordemError) throw ordemError

    if (form.nota_fiscal.trim()) {
      const { error: nfError } = await client.from('notas_fiscais').insert({
        ordem_id: ordem.id,
        origem: form.origem.trim() || null,
        nota_fiscal: form.nota_fiscal.trim(),
        data_emissao: form.data_emissao || null,
        quantidade_amb: qAmb,
        quantidade_20: q20,
        produto_id: form.produto_id,
        valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
        valor_nf: form.valor_nf ? Number(form.valor_nf) : null
      })
      if (nfError) throw nfError
    }

    const placas = form.placa.trim()
      ? form.placa.split(/[,;/]+/).map(p => p.trim().toUpperCase()).filter(Boolean)
      : null

    const { error } = await client.from('movimentacoes').insert({
      ordem_id: ordem.id,
      tipo_op: form.tipo_op,
      tipo_mov: form.sentido,
      tipo_mov_orig: isEntrada ? null : 'saida',
      tipo_mov_dest: isEntrada ? 'entrada' : null,
      produto_id: form.produto_id,
      qtd_faturada: qAmb,
      saida_amb: isEntrada ? 0 : qAmb,
      saida_vinte: isEntrada ? 0 : q20,
      entrada_amb: isEntrada ? qAmb : 0,
      entrada_vinte: isEntrada ? q20 : 0,
      cliente: (isEntrada ? form.origem : form.destino).trim() || null,
      nota_fiscal: form.nota_fiscal.trim() || null,
      placa: placas,
      seta_carregada: isEntrada,
      status_circuito_orig: '1',
      status_circuito_dest: '1',
      valor_unit: form.valor_unit ? Number(form.valor_unit) : null,
      valor_nf: form.valor_nf ? Number(form.valor_nf) : null,
      usuario_id: auth.usuario?.id || null,
      empresa_id: form.empresa_id || null,
      data_mov: new Date(`${form.data_ordem}T12:00:00`).toISOString(),
      data_descarga: isEntrada ? new Date(`${form.data_ordem}T12:00:00`).toISOString() : null,
      terminal_orig_id: isEntrada ? null : form.terminal_id,
      terminal_dest_id: isEntrada ? form.terminal_id : null,
      descricao: `ordem circuito (${form.tipo_op})`
    })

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
          Entrada ou saída com nota fiscal opcional.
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
          label="Produto"
          required
        >
          <USelect
            v-model="form.produto_id"
            :items="produtoItems"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Placa(s)">
          <UInput
            v-model="form.placa"
            placeholder="ABC1D23 ou várias"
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
        <UFormField
          label="Qtd ambiente (L)"
          required
        >
          <UInput
            v-model="form.quantidade_amb"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Qtd a 20 °C (L)">
          <UInput
            v-model="form.quantidade_20"
            type="number"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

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
