<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Contrato = Database['public']['Tables']['contratos']['Row']

const TIPOS: Record<string, string> = {
  etanol: 'Contratos etanol',
  particulares: 'Contratos particulares',
  refinarias: 'Contratos refinarias'
}

const tipo = computed(() => {
  const t = String(route.params.tipo || '')
  return TIPOS[t] ? t : 'etanol'
})

const titulo = computed(() => TIPOS[tipo.value] || 'Contratos')

if (!TIPOS[String(route.params.tipo)]) {
  await navigateTo('/contratos/etanol')
}

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)

const form = reactive({
  numero: '',
  empresa_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  terminal_id: undefined as string | undefined,
  vigencia_inicio: dataHojeSaoPaulo(),
  vigencia_fim: '',
  volume: '',
  preco: '',
  status: 'ativo',
  observacao: ''
})

const { data: empresas } = await useAsyncData('ctr-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('ctr-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('ctr-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  () => `contratos-${tipo.value}`,
  async () => {
    const { data, error } = await client
      .from('contratos')
      .select('*')
      .eq('tipo', tipo.value)
      .order('created_at', { ascending: false })
    if (error) throw error
    return data as Contrato[]
  },
  { watch: [tipo] }
)

const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const statusItems = [
  { label: 'Ativo', value: 'ativo' },
  { label: 'Rascunho', value: 'rascunho' },
  { label: 'Suspenso', value: 'suspenso' },
  { label: 'Encerrado', value: 'encerrado' }
]

function nomeEmpresa(id: string | null) {
  const e = empresas.value?.find(x => x.id === id)
  return e?.nome_dois || e?.nome || '—'
}
function nomeProduto(id: string | null) {
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function novo() {
  editId.value = null
  Object.assign(form, {
    numero: '',
    empresa_id: undefined,
    produto_id: undefined,
    terminal_id: auth.usuario?.terminalId || undefined,
    vigencia_inicio: dataHojeSaoPaulo(),
    vigencia_fim: '',
    volume: '',
    preco: '',
    status: 'ativo',
    observacao: ''
  })
  open.value = true
}

function editar(c: Contrato) {
  editId.value = c.id
  Object.assign(form, {
    numero: c.numero || '',
    empresa_id: c.empresa_id || undefined,
    produto_id: c.produto_id || undefined,
    terminal_id: c.terminal_id || undefined,
    vigencia_inicio: c.vigencia_inicio || '',
    vigencia_fim: c.vigencia_fim || '',
    volume: c.volume != null ? String(c.volume) : '',
    preco: c.preco != null ? String(c.preco) : '',
    status: c.status,
    observacao: c.observacao || ''
  })
  open.value = true
}

async function salvar() {
  salvando.value = true
  try {
    const body = {
      tipo: tipo.value,
      numero: form.numero.trim() || null,
      empresa_id: form.empresa_id || null,
      produto_id: form.produto_id || null,
      terminal_id: form.terminal_id || null,
      vigencia_inicio: form.vigencia_inicio || null,
      vigencia_fim: form.vigencia_fim || null,
      volume: numOrNull(form.volume),
      preco: numOrNull(form.preco),
      status: form.status,
      observacao: form.observacao.trim() || null,
      created_by: auth.usuario?.id || null
    }
    if (editId.value) {
      const { error } = await client.from('contratos').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('contratos').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Contrato salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(c: Contrato) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir este contrato?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('contratos').delete().eq('id', c.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}

function money(n: number | null | undefined) {
  if (n == null) return '—'
  return n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          {{ titulo }}
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro e vigência de contratos.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/contratos"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="novo"
        >
          Novo
        </UButton>
      </div>
    </div>

    <div class="flex flex-wrap gap-2">
      <UButton
        v-for="(label, key) in TIPOS"
        :key="key"
        size="sm"
        :variant="tipo === key ? 'solid' : 'soft'"
        color="neutral"
        :to="`/contratos/${key}`"
      >
        {{ label.replace('Contratos ', '') }}
      </UButton>
    </div>

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum contrato cadastrado.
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
                Empresa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Vigência
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Volume
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Preço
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
                {{ c.numero || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeEmpresa(c.empresa_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(c.produto_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ c.vigencia_inicio?.split('-').reverse().join('/') || '—' }}
                <span v-if="c.vigencia_fim"> → {{ c.vigencia_fim.split('-').reverse().join('/') }}</span>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(c.volume) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ money(c.preco) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="c.status === 'ativo' ? 'success' : c.status === 'suspenso' ? 'warning' : 'neutral'"
                >
                  {{ c.status }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right whitespace-nowrap">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="editar(c)"
                >
                  Editar
                </UButton>
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(c)"
                >
                  Excluir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <USlideover
      v-model:open="open"
      :ui="{ content: 'w-full max-w-5xl' }"
      :title="editId ? 'Editar contrato' : 'Novo contrato'"
    >
      <template #body>
        <div class="grid gap-3 sm:grid-cols-2 p-1">
          <UFormField label="Número">
            <UInput
              v-model="form.numero"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Status">
            <USelect
              v-model="form.status"
              :items="statusItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Empresa">
            <USelect
              v-model="form.empresa_id"
              :items="empresaItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Produto">
            <USelect
              v-model="form.produto_id"
              :items="produtoItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal / base">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Volume (L)">
            <LitrosInput
              v-model="form.volume"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Vigência início">
            <UInput
              v-model="form.vigencia_inicio"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Vigência fim">
            <UInput
              v-model="form.vigencia_fim"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Preço">
            <UInput
              v-model="form.preco"
              type="number"
              step="0.0001"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Observação"
            class="sm:col-span-2"
          >
            <UTextarea
              v-model="form.observacao"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            variant="ghost"
            color="neutral"
            @click="open = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvando"
            @click="salvar"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </USlideover>
  </div>
</template>
