<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Lanc = Database['public']['Tables']['conta_corrente_lancamentos']['Row']

const dataIni = ref(new Date(new Date().getFullYear(), new Date().getMonth(), 1).toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>()
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  data: new Date().toISOString().slice(0, 10),
  terminal_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  empresa_id: undefined as string | undefined,
  nf: '',
  forma_pag: '',
  qtd: '',
  entrada: '',
  preco: '',
  observacao: ''
})

const { data: terminais } = await useAsyncData('cc-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('cc-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('cc-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: precos } = await useAsyncData('cc-precos', async () => {
  const { data, error } = await client
    .from('tabela_precos_refinaria')
    .select('*')
    .eq('ativo', true)
    .order('vigencia_inicio', { ascending: false })
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'conta-corrente',
  async () => {
    let q = client
      .from('conta_corrente_lancamentos')
      .select('*')
      .gte('data', dataIni.value)
      .lte('data', dataFim.value)
      .order('data', { ascending: true })
      .order('created_at', { ascending: true })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return data as Lanc[]
  },
  { watch: [dataIni, dataFim, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}
function nomeProduto(id: string | null) {
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function money(n: number | null | undefined) {
  if (n == null) return '—'
  return n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL', maximumFractionDigits: 4 })
}

function precoTabelaPara(produtoId?: string, terminal?: string, data?: string) {
  const d = data || form.data
  const list = (precos.value ?? []).filter((p) => {
    if (!p.ativo) return false
    if (produtoId && p.produto_id !== produtoId) return false
    if (terminal && p.terminal_id && p.terminal_id !== terminal) return false
    if (p.vigencia_inicio > d) return false
    if (p.vigencia_fim && p.vigencia_fim < d) return false
    return true
  })
  return list[0]?.preco ?? null
}

watch([() => form.produto_id, () => form.terminal_id, () => form.data], () => {
  const pt = precoTabelaPara(form.produto_id, form.terminal_id, form.data)
  if (pt != null && !form.preco) {
    // só sugere se vazio
  }
})

const comSaldo = computed(() => {
  let saldo = 0
  return (data.value ?? []).map((l) => {
    const entrada = Number(l.entrada ?? l.total_nf ?? 0)
    saldo += entrada
    return { ...l, saldo_final: saldo }
  })
})

const totalPeriodo = computed(() =>
  comSaldo.value.reduce((s, l) => s + Number(l.entrada ?? l.total_nf ?? 0), 0)
)

function novo() {
  Object.assign(form, {
    data: new Date().toISOString().slice(0, 10),
    terminal_id: terminalId.value,
    produto_id: undefined,
    empresa_id: undefined,
    nf: '',
    forma_pag: '',
    qtd: '',
    entrada: '',
    preco: '',
    observacao: ''
  })
  open.value = true
}

async function salvar() {
  const qtd = numOrNull(form.qtd)
  const preco = numOrNull(form.preco)
  const precoTab = precoTabelaPara(form.produto_id, form.terminal_id, form.data)
  const total = numOrNull(form.entrada) ?? (qtd != null && preco != null ? qtd * preco : null)
  const dif = preco != null && precoTab != null ? preco - precoTab : null

  salvando.value = true
  try {
    const { error } = await client.from('conta_corrente_lancamentos').insert({
      data: form.data,
      terminal_id: form.terminal_id || null,
      produto_id: form.produto_id || null,
      empresa_id: form.empresa_id || null,
      nf: form.nf.trim() || null,
      forma_pag: form.forma_pag.trim() || null,
      qtd,
      entrada: total,
      preco,
      preco_tabela: precoTab,
      total_nf: total,
      dif_preco: dif,
      observacao: form.observacao.trim() || null,
      created_by: auth.usuario?.id || null
    })
    if (error) throw error
    toast.add({ title: 'Lançamento criado', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(l: Lanc) {
  const ok = await confirmDialog({
    title: "Excluir",
    description: "Excluir lançamento?",
    confirmLabel: "Excluir"
  })
  if (!ok) return
  await client.from('conta_corrente_lancamentos').delete().eq('id', l.id)
  await refresh()
}

function exportar() {
  downloadCsv(
    stampFilename('conta_corrente'),
    ['Data', 'Base', 'NF', 'Produto', 'Qtd', 'Preco', 'Preco_tabela', 'Dif', 'Total', 'Saldo'],
    comSaldo.value.map(l => [
      l.data,
      nomeTerminal(l.terminal_id),
      l.nf || '',
      nomeProduto(l.produto_id),
      l.qtd ?? '',
      l.preco ?? '',
      l.preco_tabela ?? '',
      l.dif_preco ?? '',
      l.entrada ?? l.total_nf ?? '',
      l.saldo_final
    ])
  )
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Conta-corrente refinarias
        </h1>
        <p class="text-sm text-muted mt-1">
          Lançamentos com preço de tabela e saldo acumulado.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/suprimentos/precos"
          variant="soft"
          icon="i-lucide-badge-dollar-sign"
        >
          Preços
        </UButton>
        <UButton
          to="/sessoes/financeiro"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!comSaldo.length"
          @click="exportar"
        >
          CSV
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="novo"
        >
          Lançar
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-3">
        <UFormField label="De">
          <UInput
            v-model="dataIni"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Até">
          <UInput
            v-model="dataFim"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Base">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div class="flex justify-between text-sm mb-3">
        <span class="text-muted">{{ comSaldo.length }} lançamentos</span>
        <span class="font-medium tabular-nums">Total período: {{ money(totalPeriodo) }}</span>
      </div>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Data
              </th>
              <th class="py-2 pr-3 font-medium">
                Base
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Qtd
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Preço
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Tab.
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Dif.
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Total
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Saldo
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="l in comSaldo"
              :key="l.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ l.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTerminal(l.terminal_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.nf || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(l.produto_id) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.qtd) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ money(l.preco) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ money(l.preco_tabela) }}
              </td>
              <td
                class="py-2.5 pr-3 text-right tabular-nums"
                :class="(l.dif_preco || 0) > 0 ? 'text-error' : (l.dif_preco || 0) < 0 ? 'text-success' : ''"
              >
                {{ money(l.dif_preco) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ money(l.entrada ?? l.total_nf) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums font-medium">
                {{ money(l.saldo_final) }}
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(l)"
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
      :ui="{ content: 'w-full max-w-4xl' }"
      title="Novo lançamento"
    >
      <template #body>
        <div class="grid gap-3 sm:grid-cols-2 p-1">
          <UFormField label="Data">
            <UInput
              v-model="form.data"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Base">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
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
          <UFormField label="Empresa">
            <USelect
              v-model="form.empresa_id"
              :items="empresaItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="NF">
            <UInput
              v-model="form.nf"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Forma pag.">
            <UInput
              v-model="form.forma_pag"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Qtd (L)">
            <LitrosInput
              v-model="form.qtd"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Preço unit.">
            <UInput
              v-model="form.preco"
              type="number"
              step="0.0001"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Total (opcional)"
            class="sm:col-span-2"
          >
            <UInput
              v-model="form.entrada"
              type="number"
              step="0.01"
              placeholder="Calcula qtd × preço se vazio"
              class="w-full"
            />
          </UFormField>
          <p
            v-if="precoTabelaPara(form.produto_id, form.terminal_id, form.data) != null"
            class="sm:col-span-2 text-xs text-muted"
          >
            Preço tabela vigente: {{ money(precoTabelaPara(form.produto_id, form.terminal_id, form.data)) }}
          </p>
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
