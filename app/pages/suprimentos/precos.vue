<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { numOrNull } from '~/utils/operacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Preco = Database['public']['Tables']['tabela_precos_refinaria']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)

const form = reactive({
  terminal_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  vigencia_inicio: dataHojeSaoPaulo(),
  vigencia_fim: '',
  preco: '',
  observacao: '',
  ativo: true
})

const { data: terminais } = await useAsyncData('preco-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('preco-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData('tabela-precos', async () => {
  const { data, error } = await client
    .from('tabela_precos_refinaria')
    .select('*')
    .order('vigencia_inicio', { ascending: false })
  if (error) throw error
  return data as Preco[]
})

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))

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

function novo() {
  editId.value = null
  Object.assign(form, {
    terminal_id: undefined,
    produto_id: undefined,
    vigencia_inicio: dataHojeSaoPaulo(),
    vigencia_fim: '',
    preco: '',
    observacao: '',
    ativo: true
  })
  open.value = true
}

function editar(p: Preco) {
  editId.value = p.id
  Object.assign(form, {
    terminal_id: p.terminal_id || undefined,
    produto_id: p.produto_id || undefined,
    vigencia_inicio: p.vigencia_inicio,
    vigencia_fim: p.vigencia_fim || '',
    preco: String(p.preco),
    observacao: p.observacao || '',
    ativo: p.ativo
  })
  open.value = true
}

async function salvar() {
  const preco = numOrNull(form.preco)
  if (preco == null || !form.produto_id) {
    toast.add({ title: 'Informe produto e preço.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      terminal_id: form.terminal_id || null,
      produto_id: form.produto_id,
      vigencia_inicio: form.vigencia_inicio,
      vigencia_fim: form.vigencia_fim || null,
      preco,
      ativo: form.ativo,
      observacao: form.observacao.trim() || null
    }
    if (editId.value) {
      const { error } = await client.from('tabela_precos_refinaria').update(body).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('tabela_precos_refinaria').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Preço salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(p: Preco) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir este preço?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('tabela_precos_refinaria').delete().eq('id', p.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Tabela de preços
        </h1>
        <p class="text-sm text-muted mt-1">
          Preços por produto / base (refinaria).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/suprimentos"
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
          Novo preço
        </UButton>
      </div>
    </div>

    <UCard>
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
                Base
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Vigência
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Preço
              </th>
              <th class="py-2 pr-3 font-medium">
                Ativo
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="p in data"
              :key="p.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ nomeTerminal(p.terminal_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(p.produto_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ p.vigencia_inicio.split('-').reverse().join('/') }}
                <span v-if="p.vigencia_fim"> → {{ p.vigencia_fim.split('-').reverse().join('/') }}</span>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums font-medium">
                {{ money(p.preco) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  :color="p.ativo ? 'success' : 'neutral'"
                  variant="subtle"
                >
                  {{ p.ativo ? 'sim' : 'não' }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right whitespace-nowrap">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="editar(p)"
                >
                  Editar
                </UButton>
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(p)"
                >
                  Excluir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="editId ? 'Editar preço' : 'Novo preço'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Base / terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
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
          <UFormField
            label="Preço"
            required
          >
            <UInput
              v-model="form.preco"
              type="number"
              step="0.0001"
              class="w-full"
            />
          </UFormField>
          <UCheckbox
            v-model="form.ativo"
            label="Ativo"
          />
          <UFormField label="Obs.">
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
    </UModal>
  </div>
</template>
