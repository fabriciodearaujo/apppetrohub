<script setup lang="ts">
import { dataHojeSaoPaulo, dataHoraSaoPaulo, dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Row = {
  id: string
  data_mov: string
  data_descarga: string | null
  nota_fiscal: string | null
  entrada_amb: number | null
  entrada_vinte: number | null
  placa: string[] | null
  tipo_op: string
  cliente: string | null
  observacoes: string | null
  terminal_orig_id: string | null
  terminal_dest_id: string | null
  produto_id: string | null
  produtos: { nome: string, nome_dois: string | null } | null
}

const dataIni = ref(dataHojeSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const produtoId = ref<string | undefined>()
const editOpen = ref(false)
const salvando = ref(false)
const edit = reactive({
  id: '',
  data_descarga: '',
  observacoes: '',
  nota_fiscal: ''
})

const { data: terminais } = await useAsyncData('desc-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('desc-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'estoques-descargas',
  async () => {
    let q = client
      .from('movimentacoes')
      .select(`
        id, data_mov, data_descarga, nota_fiscal, entrada_amb, entrada_vinte,
        placa, tipo_op, cliente, observacoes, terminal_orig_id, terminal_dest_id, produto_id,
        produtos ( nome, nome_dois )
      `)
      .eq('tipo_mov_dest', 'entrada')
      .gte('data_mov', `${dataIni.value}T00:00:00`)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: false })
      .limit(300)

    if (terminalId.value) q = q.eq('terminal_dest_id', terminalId.value)
    if (produtoId.value) q = q.eq('produto_id', produtoId.value)

    const { data, error } = await q
    if (error) throw error

    // Inclui também registros cuja data_descarga cai no período (mesmo com data_mov fora)
    let qDesc = client
      .from('movimentacoes')
      .select(`
        id, data_mov, data_descarga, nota_fiscal, entrada_amb, entrada_vinte,
        placa, tipo_op, cliente, observacoes, terminal_orig_id, terminal_dest_id, produto_id,
        produtos ( nome, nome_dois )
      `)
      .eq('tipo_mov_dest', 'entrada')
      .gte('data_descarga', `${dataIni.value}T00:00:00`)
      .lte('data_descarga', `${dataFim.value}T23:59:59.999`)
      .limit(300)

    if (terminalId.value) qDesc = qDesc.eq('terminal_dest_id', terminalId.value)
    if (produtoId.value) qDesc = qDesc.eq('produto_id', produtoId.value)

    const extra = await qDesc
    const map = new Map<string, Row>()
    for (const r of [...(data || []), ...(extra.data || [])]) {
      map.set(r.id, r as unknown as Row)
    }
    return [...map.values()].sort((a, b) =>
      (b.data_descarga || b.data_mov).localeCompare(a.data_descarga || a.data_mov)
    )
  },
  { watch: [dataIni, dataFim, terminalId, produtoId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))

function nomeTerminal(id: string | null) {
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function origem(r: Row) {
  if (r.tipo_op === 'compra' || r.cliente) return r.cliente || '—'
  return nomeTerminal(r.terminal_orig_id)
}

function abrirEdit(r: Row) {
  edit.id = r.id
  edit.data_descarga = dataHoraSaoPaulo(r.data_descarga || r.data_mov).slice(0, 16)
  edit.observacoes = r.observacoes || ''
  edit.nota_fiscal = r.nota_fiscal || ''
  editOpen.value = true
}

async function salvarEdit() {
  salvando.value = true
  try {
    const { error } = await client
      .from('movimentacoes')
      .update({
        data_descarga: edit.data_descarga ? dataHoraSaoPauloParaUtc(edit.data_descarga) : null,
        observacoes: edit.observacoes.trim() || null,
        nota_fiscal: edit.nota_fiscal.trim() || null
      })
      .eq('id', edit.id)
    if (error) throw error
    toast.add({ title: 'Descarga atualizada', color: 'success' })
    editOpen.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

const totalAmb = computed(() =>
  (data.value ?? []).reduce((s, r) => s + Number(r.entrada_amb || 0), 0)
)
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Controle de descargas
        </h1>
        <p class="text-sm text-muted mt-1">
          Entradas no terminal — data de descarga e observações.
        </p>
      </div>
      <UButton
        to="/sessoes/estoques"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-4">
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
        <UFormField label="Terminal destino">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="produtoId"
            :items="produtoItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div class="flex justify-between text-sm mb-3">
        <span class="text-muted">{{ data?.length ?? 0 }} descargas</span>
        <span class="font-medium tabular-nums">Total amb.: {{ litros(totalAmb) }} L</span>
      </div>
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
        Nenhuma descarga no filtro.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Mov.
              </th>
              <th class="py-2 pr-3 font-medium">
                Descarga
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 pr-3 font-medium">
                Origem
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Amb.
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                20°C
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in data"
              :key="r.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ new Date(r.data_mov).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.data_descarga ? new Date(r.data_descarga).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) : '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.nota_fiscal || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ origem(r) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.produtos?.nome_dois || r.produtos?.nome || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ (r.placa || []).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(r.entrada_amb ?? 0) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(r.entrada_vinte ?? 0) }}
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="abrirEdit(r)"
                >
                  Editar
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="editOpen"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Atualizar descarga"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Data/hora descarga">
            <UInput
              v-model="edit.data_descarga"
              type="datetime-local"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Nota fiscal">
            <UInput
              v-model="edit.nota_fiscal"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Observações">
            <UTextarea
              v-model="edit.observacoes"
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
            @click="editOpen = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvando"
            @click="salvarEdit"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
