<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { mensagemDeErro } from '~/utils/erroApi'

definePageMeta({ middleware: ['auth'] })

type Medicao = Database['public']['Tables']['temp_e_dens']['Row']
type MovimentoLab = Pick<Database['public']['Tables']['movimentacoes']['Row'],
  'id' | 'ordem_id' | 'placa' | 'produto_id' | 'tipo_op' | 'tipo_mov_orig' | 'tipo_mov_dest'
  | 'terminal_orig_id' | 'terminal_dest_id' | 'n_compartimento'> & {
    ordens?: { n_controle: number | null, tipo: string } | null
  }

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { lookupAlcool, lookupPetroleo } = useConversao()

const buscaPlaca = ref('')
const open = ref(false)
const salvando = ref(false)
const cancelamentoOpen = ref(false)
const cancelando = ref(false)
const medicaoCancelamento = ref<Medicao | null>(null)
const motivoCancelamento = ref('')

function agoraLocalInput() {
  const agora = new Date()
  const local = new Date(agora.getTime() - agora.getTimezoneOffset() * 60000)
  return local.toISOString().slice(0, 16)
}

const form = reactive({
  escopo: 'horaria' as 'horaria' | 'veiculo',
  etapa: 'origem' as 'origem' | 'destino',
  placa: '',
  temp_amostra: '',
  densid_obs: '',
  temp_ct: '',
  produto_id: undefined as string | undefined,
  terminal_id: undefined as string | undefined,
  ordem_id: undefined as string | undefined,
  movimentacao_id: undefined as string | undefined,
  data_hora_medicao: agoraLocalInput()
})

const { data: produtos } = await useAsyncData('lab-produtos', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, ativo, tabela_alcool').order('nome')
  if (error) throw error
  return data
})

const { data: terminais } = await useAsyncData('lab-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: movimentacoes } = await useAsyncData('lab-movimentacoes', async () => {
  const desde = new Date(Date.now() - 7 * 86400000).toISOString()
  const { data, error } = await client
    .from('movimentacoes')
    .select('id, ordem_id, placa, produto_id, tipo_op, tipo_mov_orig, tipo_mov_dest, terminal_orig_id, terminal_dest_id, n_compartimento, ordens(n_controle,tipo)')
    .gte('data_mov', desde)
    .order('data_mov', { ascending: false })
    .limit(300)
  if (error) throw error
  return data as unknown as MovimentoLab[]
})

const { data, pending, refresh } = await useAsyncData('lab-temp-dens', async () => {
  let q = client.from('temp_e_dens').select('*').order('data_hora_medicao', { ascending: false }).limit(200)
  if (!auth.isAdmin && auth.usuario?.terminalId) q = q.eq('terminal_id', auth.usuario.terminalId)
  const { data, error } = await q
  if (error) throw error
  return data as Medicao[]
})

const filtradas = computed(() => {
  const q = buscaPlaca.value.trim().toLowerCase()
  if (!q) return data.value ?? []
  return (data.value ?? []).filter(m =>
    (m.placa || '').toLowerCase().includes(q)
    || nomeProduto(m.produto_id).toLowerCase().includes(q)
  )
})

const medias = computed(() => {
  const list = filtradas.value.filter(m => m.status === 'aprovada')
  if (!list.length) return null
  const avg = (fn: (m: Medicao) => number) => {
    const vals = list.map(fn).filter(v => !Number.isNaN(Number(v))).map(Number)
    return vals.reduce((a, b) => a + b, 0) / vals.length
  }
  return {
    temp_amostra: avg(m => m.temp_amostra),
    densid_obs: avg(m => m.densid_obs),
    temp_ct: avg(m => m.temp_ct),
    n: list.length
  }
})

const produtoItems = computed(() =>
  (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome, value: p.id }))
)
const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)
const movimentacaoItems = computed(() => (movimentacoes.value ?? [])
  .filter(m => !form.produto_id || m.produto_id === form.produto_id)
  .filter((m) => {
    if (!form.terminal_id) return true
    const terminal = form.etapa === 'destino' ? m.terminal_dest_id : m.terminal_orig_id
    return terminal === form.terminal_id
  })
  .map((m) => {
    const placa = m.placa?.filter(Boolean).join(' / ') || 'sem placa'
    return {
      label: `#${m.ordens?.n_controle ?? '—'} · ${placa} · ${m.tipo_op}${m.n_compartimento ? ` · comp. ${m.n_compartimento}` : ''}`,
      value: m.id
    }
  }))

watch(() => form.escopo, (escopo) => {
  form.etapa = escopo === 'horaria' ? 'origem' : 'destino'
  if (escopo === 'horaria') {
    form.placa = ''
    form.ordem_id = undefined
    form.movimentacao_id = undefined
  }
})

watch([() => form.movimentacao_id, () => form.etapa], ([id]) => {
  if (!id) return
  const movimento = movimentacoes.value?.find(item => item.id === id)
  if (!movimento) return
  form.ordem_id = movimento.ordem_id || undefined
  form.produto_id = movimento.produto_id || undefined
  form.terminal_id = form.etapa === 'destino'
    ? (movimento.terminal_dest_id || undefined)
    : (movimento.terminal_orig_id || undefined)
  form.placa = movimento.placa?.[0] || ''
})

function nomeProduto(id: string | null) {
  if (!id) return '—'
  return produtos.value?.find(p => p.id === id)?.nome || '—'
}

function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

function novo() {
  Object.assign(form, {
    escopo: 'horaria',
    etapa: 'origem',
    placa: '',
    temp_amostra: '',
    densid_obs: '',
    temp_ct: '',
    produto_id: undefined,
    terminal_id: auth.usuario?.terminalId || undefined,
    ordem_id: undefined,
    movimentacao_id: undefined,
    data_hora_medicao: agoraLocalInput()
  })
  open.value = true
}

async function salvar() {
  const tempAmostra = Number(form.temp_amostra)
  const densidade = Number(form.densid_obs)
  const tempCt = Number(form.temp_ct)
  if (!form.produto_id || !form.terminal_id || !form.data_hora_medicao
    || !Number.isFinite(tempAmostra) || !Number.isFinite(densidade) || !Number.isFinite(tempCt)) {
    toast.add({ title: 'Preencha produto, terminal, horário e todos os valores laboratoriais.', color: 'warning' })
    return
  }
  if (form.escopo === 'veiculo' && !form.movimentacao_id && !form.placa.trim()) {
    toast.add({ title: 'Selecione a ordem/movimentação ou informe a placa do caminhão.', color: 'warning' })
    return
  }
  const dataHora = new Date(form.data_hora_medicao)
  if (dataHora.getTime() > Date.now() + 5 * 60000) {
    toast.add({ title: 'O horário da medição não pode estar no futuro.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const validade = new Date(dataHora.getTime() + (form.escopo === 'horaria' ? 90 : 720) * 60000)
    const produto = produtos.value?.find(item => item.id === form.produto_id)
    const conversao = produto?.tabela_alcool
      ? await lookupAlcool(tempAmostra, densidade, tempCt)
      : await lookupPetroleo(tempAmostra, densidade, tempCt)
    const { error } = await client.from('temp_e_dens').insert({
      escopo: form.escopo,
      etapa: form.etapa,
      placa: form.placa.trim().toUpperCase() || null,
      temp_amostra: tempAmostra,
      densid_obs: densidade,
      temp_ct: tempCt,
      produto_id: form.produto_id,
      terminal_id: form.terminal_id,
      ordem_id: form.ordem_id || null,
      movimentacao_id: form.movimentacao_id || null,
      usuario_id: auth.usuario?.id || null,
      data_hora_medicao: dataHora.toISOString(),
      validade_ate: validade.toISOString(),
      densidade_20c: conversao.dens20,
      fator_correcao: conversao.fcv
    })
    if (error) throw error
    toast.add({ title: 'Medição oficial registrada', color: 'success' })
    open.value = false
    await refresh()
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao salvar'), color: 'error' })
  } finally {
    salvando.value = false
  }
}

function solicitarCancelamento(medicao: Medicao) {
  medicaoCancelamento.value = medicao
  motivoCancelamento.value = ''
  cancelamentoOpen.value = true
}

async function cancelarMedicao() {
  if (!medicaoCancelamento.value || motivoCancelamento.value.trim().length < 5) return
  cancelando.value = true
  try {
    const { error } = await client.rpc('cancelar_medicao_laboratorio', {
      p_medicao_id: medicaoCancelamento.value.id,
      p_motivo: motivoCancelamento.value.trim()
    })
    if (error) throw error
    cancelamentoOpen.value = false
    toast.add({ title: 'Medição cancelada', color: 'success' })
    await refresh()
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao cancelar medição'), color: 'error' })
  } finally {
    cancelando.value = false
  }
}

function fmt(n: number | null | undefined) {
  if (n == null) return '—'
  return Number(n).toFixed(2)
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Medições laboratoriais
        </h1>
        <p class="text-sm text-muted mt-1">
          Registre as análises oficiais que serão utilizadas automaticamente nas operações.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/laboratorio"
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
          Nova medição
        </UButton>
      </div>
    </div>

    <div class="flex flex-wrap gap-3 items-end">
      <UInput
        v-model="buscaPlaca"
        icon="i-lucide-search"
        placeholder="Filtrar por placa ou produto…"
        class="max-w-xs"
      />
      <div
        v-if="medias"
        class="flex flex-wrap gap-2 text-sm"
      >
        <UBadge
          variant="subtle"
          color="neutral"
        >
          n={{ medias.n }}
        </UBadge>
        <UBadge variant="subtle">
          Temp. amostra média: {{ fmt(medias.temp_amostra) }}
        </UBadge>
        <UBadge variant="subtle">
          Dens. obs média: {{ fmt(medias.densid_obs) }}
        </UBadge>
        <UBadge variant="subtle">
          Temp. CT média: {{ fmt(medias.temp_ct) }}
        </UBadge>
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
                Data/hora
              </th>
              <th class="py-2 pr-3 font-medium">
                Aplicação
              </th>
              <th class="py-2 pr-3 font-medium">
                Veículo / ordem
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                T. amostra
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens. obs
              </th>
              <th class="py-2 pr-3 font-medium">
                T. CT
              </th>
              <th class="py-2 pr-3 font-medium">
                Terminal
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="m in filtradas"
              :key="m.id"
              class="border-b border-default/60"
              :class="m.status === 'cancelada' ? 'opacity-55' : ''"
            >
              <td class="py-3 pr-3 whitespace-nowrap">
                <div>{{ new Date(m.data_hora_medicao).toLocaleString('pt-BR') }}</div>
                <div class="text-xs text-muted mt-0.5">
                  Válida até {{ new Date(m.validade_ate).toLocaleString('pt-BR') }}
                </div>
              </td>
              <td class="py-3 pr-3">
                <UBadge
                  :color="m.escopo === 'horaria' ? 'primary' : 'neutral'"
                  variant="subtle"
                >
                  {{ m.escopo === 'horaria' ? 'Horária · venda' : 'Por caminhão' }}
                </UBadge>
              </td>
              <td class="py-3 pr-3">
                <div class="font-mono">
                  {{ m.placa || '—' }}
                </div>
                <div
                  v-if="m.ordem_id"
                  class="text-xs text-muted mt-0.5"
                >
                  Vinculada à operação
                </div>
              </td>
              <td class="py-3 pr-3">
                {{ nomeProduto(m.produto_id) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.temp_amostra) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.densid_obs) }}
              </td>
              <td class="py-3 pr-3">
                {{ fmt(m.temp_ct) }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeTerminal(m.terminal_id) }}
              </td>
              <td class="py-3 text-right">
                <div class="flex items-center justify-end gap-1">
                  <UBadge
                    :color="m.status === 'aprovada' ? 'success' : 'error'"
                    variant="subtle"
                  >
                    {{ m.status === 'aprovada' ? 'Aprovada' : 'Cancelada' }}
                  </UBadge>
                  <UButton
                    v-if="m.status === 'aprovada'"
                    size="sm"
                    variant="ghost"
                    color="error"
                    icon="i-lucide-ban"
                    title="Cancelar medição"
                    @click="solicitarCancelamento(m)"
                  />
                </div>
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!filtradas.length"
          class="text-sm text-muted py-4"
        >
          Nenhuma medição encontrada.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      title="Nova medição"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UAlert
            color="primary"
            variant="subtle"
            icon="i-lucide-shield-check"
            title="Medição oficial"
            description="Após salvar, os valores não poderão ser editados. Uma correção exige o cancelamento justificado e um novo lançamento."
          />

          <UFormField label="Aplicação">
            <USelect
              v-model="form.escopo"
              :items="[
                { label: 'Horária — venda/devolução de armazenagem', value: 'horaria' },
                { label: 'Por caminhão — descarga ou transferência', value: 'veiculo' }
              ]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>

          <UFormField
            v-if="form.escopo === 'veiculo'"
            label="Ordem / movimentação"
            help="Selecione a movimentação para vincular a análise ao caminhão correto."
          >
            <USelectMenu
              v-model="form.movimentacao_id"
              :items="movimentacaoItems"
              value-key="value"
              label-key="label"
              searchable
              class="w-full"
              placeholder="Buscar por ordem ou placa"
            />
          </UFormField>

          <UFormField
            v-if="form.escopo === 'veiculo'"
            label="Etapa da medição"
          >
            <USelect
              v-model="form.etapa"
              :items="[
                { label: 'Destino — descarga/recebimento', value: 'destino' },
                { label: 'Origem — carregamento/transferência', value: 'origem' }
              ]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>

          <UFormField label="Data/hora">
            <UInput
              v-model="form.data_hora_medicao"
              type="datetime-local"
              class="w-full"
            />
          </UFormField>
          <UFormField
            v-if="form.escopo === 'veiculo'"
            label="Placa"
            help="Preenchida automaticamente ao selecionar a movimentação."
          >
            <UInput
              v-model="form.placa"
              class="w-full uppercase"
            />
          </UFormField>
          <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
            <UFormField label="Temp. amostra">
              <UInput
                v-model="form.temp_amostra"
                type="number"
                step="0.01"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.densid_obs"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. CT">
              <UInput
                v-model="form.temp_ct"
                type="number"
                step="0.01"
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
          <p class="text-xs text-muted">
            {{ form.escopo === 'horaria'
              ? 'Esta medição poderá ser utilizada em vendas do mesmo produto e terminal por até 90 minutos.'
              : 'Esta medição ficará vinculada ao caminhão/operação e será válida por até 12 horas.' }}
          </p>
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

    <UModal
      v-model:open="cancelamentoOpen"
      title="Cancelar medição oficial"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UAlert
            color="warning"
            variant="subtle"
            icon="i-lucide-triangle-alert"
            title="A medição continuará no histórico"
            description="Ela deixará de ser usada automaticamente, mas não será excluída da auditoria."
          />
          <UFormField
            label="Motivo do cancelamento"
            required
          >
            <UTextarea
              v-model="motivoCancelamento"
              :rows="4"
              class="w-full"
              placeholder="Informe o motivo da correção"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="cancelamentoOpen = false"
          >
            Voltar
          </UButton>
          <UButton
            color="error"
            :loading="cancelando"
            :disabled="motivoCancelamento.trim().length < 5"
            @click="cancelarMedicao"
          >
            Confirmar cancelamento
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
