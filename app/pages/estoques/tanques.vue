<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { hojeISO, litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()
const baseId: string = auth.usuario?.terminalId ?? ''
if (!baseId) throw createError({ statusCode: 403, statusMessage: 'Selecione uma base para consultar os tanques.' })

type Tanque = Database['public']['Tables']['tanques']['Row'] & { saldo?: number }

const { data: terminais } = await useAsyncData('tq-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('tq-produtos', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, ativo, permite_transferencia')
    .order('nome')
  if (error) throw error
  return data
})

const open = ref(false)
const salvando = ref(false)
const form = reactive({
  id: '',
  referencia: '',
  capacidade: '',
  lastro: '0',
  produto_id: undefined as string | undefined,
  terminal_id: undefined as string | undefined,
  status: 'Em operação'
})

const { data: tanques, pending, refresh } = await useAsyncData('estoques-tanques', async () => {
  const { data, error } = await client.from('tanques').select('*').eq('terminal_id', baseId).order('referencia')
  if (error) throw error

  const list = (data || []) as Tanque[]
  const dataRef = hojeISO()
  await Promise.all(list.map(async (t) => {
    const { data: saldo } = await client.rpc('fn_estoque_inicial_tanque', {
      p_tanque_id: t.id,
      p_data: dataRef,
      p_terminal_id: baseId
    })
    // saldo até hoje = inicial de amanhã; somar mov do dia
    const { data: movDia } = await client
      .from('movimentacoes_tanque')
      .select('tipo_mov, entrada_vinte, saida_vinte')
      .eq('terminal_id', baseId)
      .eq('tanque_id', t.id)
      .gte('data_mov', `${dataRef}T00:00:00`)
      .lte('data_mov', `${dataRef}T23:59:59`)

    const delta = (movDia || []).reduce((s, m) => {
      if (m.tipo_mov === 'saldo_inicial') return s
      return s + Number(m.entrada_vinte) - Number(m.saida_vinte)
    }, 0)
    t.saldo = Number(saldo || 0) + delta
  }))
  return list
})

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.id === baseId).map(t => ({ label: t.nome, value: t.id }))
)
const produtoItems = computed(() =>
  (produtos.value ?? [])
    .filter(p => p.ativo && p.permite_transferencia)
    .map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

function nomeProduto(id: string | null) {
  if (!id) return '—'
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function novo() {
  Object.assign(form, {
    id: '',
    referencia: '',
    capacidade: '',
    lastro: '0',
    produto_id: undefined,
    terminal_id: baseId,
    status: 'Em operação'
  })
  open.value = true
}

function editar(t: Tanque) {
  Object.assign(form, {
    id: t.id,
    referencia: t.referencia,
    capacidade: String(t.capacidade),
    lastro: String(t.lastro),
    produto_id: t.produto_id || undefined,
    terminal_id: t.terminal_id || undefined,
    status: t.status
  })
  open.value = true
}

async function salvar() {
  if (form.terminal_id !== baseId) {
    toast.add({ title: 'O tanque deve pertencer à base ativa.', color: 'warning' })
    return
  }
  if (!form.referencia.trim()) {
    toast.add({ title: 'Informe a referência.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const payload = {
      referencia: form.referencia.trim(),
      capacidade: Number(form.capacidade) || 0,
      lastro: Number(form.lastro) || 0,
      produto_id: form.produto_id || null,
      terminal_id: form.terminal_id || null,
      status: form.status
    }
    if (form.id) {
      const { error } = await client.from('tanques').update(payload).eq('id', form.id).eq('terminal_id', baseId)
      if (error) throw error
    } else {
      const { error } = await client.from('tanques').insert(payload)
      if (error) throw error
    }
    toast.add({ title: 'Tanque salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(t: Tanque) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: `Excluir tanque ${t.referencia}?`,
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('tanques').delete().eq('id', t.id).eq('terminal_id', baseId)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}

function ocupacao(t: Tanque) {
  if (!t.capacidade) return 0
  return Math.min(100, Math.max(0, (Number(t.saldo || 0) / Number(t.capacidade)) * 100))
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Tanques
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro e saldo atual (RPC + movimentações do dia).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/estoques/arqueacao"
          variant="soft"
          icon="i-lucide-ruler"
        >
          Tabelas de arqueação
        </UButton>
        <UButton
          to="/sessoes/operacao"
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
          Novo tanque
        </UButton>
      </div>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>

    <div
      v-else
      class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4"
    >
      <UCard
        v-for="t in tanques || []"
        :key="t.id"
      >
        <div class="flex flex-col gap-3">
          <div class="flex items-start justify-between gap-2">
            <div>
              <h2 class="font-semibold">
                {{ t.referencia }}
              </h2>
              <p class="text-sm text-muted">
                {{ nomeProduto(t.produto_id) }} · {{ nomeTerminal(t.terminal_id) }}
              </p>
            </div>
            <UBadge
              variant="subtle"
              color="neutral"
            >
              {{ t.status }}
            </UBadge>
          </div>
          <div>
            <div class="flex justify-between text-sm mb-1">
              <span>{{ litros(t.saldo) }} L</span>
              <span class="text-muted">{{ Math.round(ocupacao(t)) }}%</span>
            </div>
            <div class="h-2 rounded-full bg-muted overflow-hidden">
              <div
                class="h-full bg-primary transition-all"
                :style="{ width: `${ocupacao(t)}%` }"
              />
            </div>
            <p class="text-xs text-muted mt-1">
              Cap. {{ litros(t.capacidade) }} L · lastro {{ litros(t.lastro) }}
            </p>
          </div>
          <div class="flex gap-1">
            <UButton
              size="sm"
              variant="soft"
              :to="`/estoques/por-tanque?tanque=${t.id}`"
            >
              Movimentos
            </UButton>
            <UButton
              size="sm"
              variant="ghost"
              icon="i-lucide-pencil"
              @click="editar(t)"
            />
            <UButton
              size="sm"
              variant="ghost"
              color="error"
              icon="i-lucide-trash-2"
              @click="remover(t)"
            />
          </div>
        </div>
      </UCard>
    </div>

    <p
      v-if="!(tanques || []).length && !pending"
      class="text-sm text-muted"
    >
      Nenhum tanque. Cadastre terminais e produtos antes.
    </p>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="form.id ? 'Editar tanque' : 'Novo tanque'"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField
            label="Referência"
            required
          >
            <UInput
              v-model="form.referencia"
              class="w-full"
              placeholder="TQ-01"
            />
          </UFormField>
          <div class="grid grid-cols-2 gap-4">
            <UFormField label="Capacidade (L)">
              <LitrosInput
                v-model="form.capacidade"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Lastro (L)">
              <LitrosInput
                v-model="form.lastro"
                class="w-full"
              />
            </UFormField>
          </div>
          <UFormField label="Produto">
            <USelect
              v-model="form.produto_id"
              :items="produtoItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Status">
            <USelect
              v-model="form.status"
              :items="[
                { label: 'Em operação', value: 'Em operação' },
                { label: 'Manutenção', value: 'Manutenção' },
                { label: 'Inativo', value: 'Inativo' }
              ]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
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
