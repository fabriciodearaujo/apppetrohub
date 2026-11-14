<script setup lang="ts">
import { agoraSaoPauloInput, dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Mov = Database['public']['Tables']['movimentacoes']['Row']

const open = ref(false)
const salvando = ref(false)

const form = reactive({
  tipo_op: 'transf',
  produto_id: undefined as string | undefined,
  terminal_orig_id: undefined as string | undefined,
  terminal_dest_id: undefined as string | undefined,
  qtd: '',
  descricao: '',
  data_mov: agoraSaoPauloInput()
})

const { data: terminais } = await useAsyncData('trf-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('trf-produtos', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, ativo, permite_transferencia')
    .order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData('estoques-transf', async () => {
  const { data, error } = await client
    .from('movimentacoes')
    .select('*')
    .in('tipo_op', ['transf', 'consumo'])
    .order('data_mov', { ascending: false })
    .limit(100)
  if (error) throw error
  return data as Mov[]
})

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)
const produtoItems = computed(() =>
  (produtos.value ?? [])
    .filter(p => p.ativo && p.permite_transferencia)
    .map(p => ({ label: p.nome_dois || p.nome, value: p.id }))
)

function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function nomeProduto(id: string | null) {
  if (!id) return '—'
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function novo() {
  Object.assign(form, {
    tipo_op: 'transf',
    produto_id: undefined,
    terminal_orig_id: auth.usuario?.terminalId || undefined,
    terminal_dest_id: undefined,
    qtd: '',
    descricao: '',
    data_mov: agoraSaoPauloInput()
  })
  open.value = true
}

async function salvar() {
  const qtd = Number(form.qtd)
  if (!form.produto_id || !form.terminal_orig_id || !qtd) {
    toast.add({ title: 'Preencha produto, origem e quantidade.', color: 'warning' })
    return
  }
  if (form.tipo_op === 'transf' && !form.terminal_dest_id) {
    toast.add({ title: 'Informe o terminal de destino.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const { data: ordem, error: ordemError } = await client
      .from('ordens')
      .insert({
        usuario_id: auth.usuario?.id || null,
        empresa_id: auth.usuario?.empresaId || null,
        tipo: form.tipo_op === 'transf' ? 'transferencia' : 'consumo',
        data_ordem: form.data_mov.slice(0, 10),
        terminal_id_orig: form.terminal_orig_id,
        terminal_id_dest: form.tipo_op === 'transf' ? form.terminal_dest_id! : null
      })
      .select('id')
      .single()

    if (ordemError) throw ordemError

    const { error } = await client.from('movimentacoes').insert({
      ordem_id: ordem.id,
      tipo_op: form.tipo_op,
      produto_id: form.produto_id,
      qtd_faturada: qtd,
      saida_amb: qtd,
      saida_vinte: qtd,
      entrada_amb: form.tipo_op === 'transf' ? qtd : 0,
      entrada_vinte: form.tipo_op === 'transf' ? qtd : 0,
      descricao: form.descricao.trim() || null,
      usuario_id: auth.usuario?.id || null,
      empresa_id: auth.usuario?.empresaId || null,
      data_mov: dataHoraSaoPauloParaUtc(form.data_mov),
      data_descarga: form.tipo_op === 'transf' ? dataHoraSaoPauloParaUtc(form.data_mov) : null,
      observacoes: form.descricao.trim() || null,
      tipo_mov_orig: 'saida',
      tipo_mov_dest: form.tipo_op === 'transf' ? 'entrada' : null,
      terminal_orig_id: form.terminal_orig_id,
      terminal_dest_id: form.tipo_op === 'transf' ? form.terminal_dest_id! : null
    })

    if (error) throw error
    toast.add({ title: 'Lançamento criado', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(m: Mov) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir este lançamento?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('movimentacoes').delete().eq('id', m.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  if (m.ordem_id) {
    await client.from('ordens').delete().eq('id', m.ordem_id)
  }
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Transferências
        </h1>
        <p class="text-sm text-muted mt-1">
          Transferências e consumos entre terminais.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/estoques"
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
          Nova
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
                Data
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Origem
              </th>
              <th class="py-2 pr-3 font-medium">
                Destino
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Qtd (L)
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="m in data || []"
              :key="m.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 text-muted whitespace-nowrap">
                {{ new Date(m.data_mov).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
              </td>
              <td class="py-3 pr-3 capitalize">
                {{ m.tipo_op }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeProduto(m.produto_id) }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeTerminal(m.terminal_orig_id) }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeTerminal(m.terminal_dest_id) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(m.qtd_faturada) }}
              </td>
              <td class="py-3 text-right">
                <UButton
                  size="sm"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-trash-2"
                  @click="remover(m)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!(data || []).length"
          class="text-sm text-muted py-4"
        >
          Nenhuma transferência. Cadastre terminais e produtos primeiro.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Nova transferência / consumo"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField label="Tipo">
            <USelect
              v-model="form.tipo_op"
              :items="[
                { label: 'Transferência', value: 'transf' },
                { label: 'Consumo', value: 'consumo' }
              ]"
              value-key="value"
              label-key="label"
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
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Terminal origem"
            required
          >
            <USelect
              v-model="form.terminal_orig_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField
            v-if="form.tipo_op === 'transf'"
            label="Terminal destino"
            required
          >
            <USelect
              v-model="form.terminal_dest_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Quantidade (L)"
            required
          >
            <LitrosInput
              v-model="form.qtd"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Descrição">
            <UInput
              v-model="form.descricao"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Data/hora">
            <UInput
              v-model="form.data_mov"
              type="datetime-local"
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
