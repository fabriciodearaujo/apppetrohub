<script setup lang="ts">
import type { Database, Json } from '~/types/database.types'
import { mensagemDeErro } from '~/utils/erroApi'
import {
  calcularMedicaoCompartimentos,
  lerDadosLaboratoriais,
  numeroLaboratorial,
  type MedicaoCompartimento
} from '~/utils/medicaoCompartimentos'

definePageMeta({ middleware: ['auth'] })

type Medicao = Database['public']['Tables']['temp_e_dens']['Row'] & {
  movimentacoes?: { compartimentos: Json } | null
}
type CompartimentoLab = { numero: number, capacidade_l: number, quantidade_amb: number }
type CamposCompartimento = { numero: number, temp_amostra: string, densid_obs: string, temp_ct: string }
type MovimentoLab = Pick<Database['public']['Tables']['movimentacoes']['Row'],
  'id' | 'ordem_id' | 'placa' | 'produto_id' | 'tipo_op' | 'tipo_mov_orig' | 'tipo_mov_dest'
  | 'terminal_orig_id' | 'terminal_dest_id' | 'n_compartimento' | 'compartimentos'> & {
    ordens?: {
      n_controle: number | null
      tipo: string
      terminal_id: string | null
      terminal_id_orig: string | null
      terminal_id_dest: string | null
    } | null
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
const detalhesMedicaoId = ref<string | null>(null)
const medicoesCompartimentos = ref<CamposCompartimento[]>([])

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

const { data: movimentacoes, refresh: refreshMovimentacoes } = await useAsyncData('lab-movimentacoes', async () => {
  const { data, error } = await client
    .from('movimentacoes')
    .select('id, ordem_id, placa, produto_id, tipo_op, tipo_mov_orig, tipo_mov_dest, terminal_orig_id, terminal_dest_id, n_compartimento, compartimentos, ordens(n_controle,tipo,terminal_id,terminal_id_orig,terminal_id_dest)')
    .order('created_at', { ascending: false })
    .limit(300)
  if (error) throw error
  return data as unknown as MovimentoLab[]
})

const { data, pending, refresh } = await useAsyncData('lab-temp-dens', async () => {
  let q = client.from('temp_e_dens').select('*').order('data_hora_medicao', { ascending: false }).limit(200)
  if (!auth.isAdmin && auth.usuario?.terminalId) q = q.eq('terminal_id', auth.usuario.terminalId)
  const { data, error } = await q
  if (error) throw error
  const ids = [...new Set((data ?? []).map(medicao => medicao.movimentacao_id).filter((id): id is string => Boolean(id)))]
  const { data: movimentos, error: erroMovimentos } = ids.length
    ? await client.from('movimentacoes').select('id, compartimentos').in('id', ids)
    : { data: [], error: null }
  if (erroMovimentos) throw erroMovimentos
  const porId = new Map((movimentos ?? []).map(movimento => [movimento.id, movimento]))
  return (data ?? []).map(medicao => ({
    ...medicao,
    movimentacoes: medicao.movimentacao_id ? porId.get(medicao.movimentacao_id) || null : null
  })) as Medicao[]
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
    densid_obs: avg(m => m.densid_obs < 10 ? m.densid_obs * 1000 : m.densid_obs),
    temp_ct: avg(m => m.temp_ct),
    n: list.length
  }
})

const produtoItems = computed(() =>
  (produtos.value ?? []).filter(p => p.ativo || p.id === form.produto_id).map(p => ({ label: p.nome, value: p.id }))
)
const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo || t.id === form.terminal_id).map(t => ({ label: t.nome, value: t.id }))
)
const movimentacaoItems = computed(() => (movimentacoes.value ?? [])
  .filter(m => !!form.movimentacao_id || !form.produto_id || m.produto_id === form.produto_id)
  .filter((m) => {
    if (form.movimentacao_id || !form.terminal_id) return true
    const terminal = terminalMovimento(m)
    return terminal === form.terminal_id
  })
  .map((m) => {
    const placa = m.placa?.filter(Boolean).join(' / ') || 'sem placa'
    const compartimentos = lerCompartimentos(m.compartimentos)
    const resumoCompartimentos = compartimentos.length
      ? ` · comp. ${compartimentos.map(item => item.numero).join(' + ')}`
      : (m.n_compartimento ? ` · comp. ${m.n_compartimento}` : '')
    return {
      label: `#${m.ordens?.n_controle ?? '—'} · ${placa} · ${nomeProduto(m.produto_id)} · ${m.tipo_op}${resumoCompartimentos}`,
      value: m.id
    }
  }))

const movimentoSelecionado = computed(() => form.escopo === 'veiculo'
  ? movimentacoes.value?.find(item => item.id === form.movimentacao_id)
  : undefined)
const etapaUnicaMovimento = computed(() => {
  const movimento = movimentoSelecionado.value
  return movimento
    ? Boolean(movimento.tipo_mov_orig === 'saida') !== Boolean(movimento.tipo_mov_dest === 'entrada')
    : false
})
const compartimentosSelecionados = computed(() => lerCompartimentos(movimentoSelecionado.value?.compartimentos))
const usarMediasCompartimentos = computed(() => compartimentosSelecionados.value.length > 1)
const apuracaoCompartimentos = computed(() => calcularMedicaoCompartimentos(medicoesCompartimentos.value))

watch(() => form.escopo, (escopo) => {
  form.etapa = escopo === 'horaria' ? 'origem' : 'destino'
  medicoesCompartimentos.value = []
  form.temp_amostra = ''
  form.densid_obs = ''
  form.temp_ct = ''
  if (escopo === 'horaria') {
    form.placa = ''
    form.ordem_id = undefined
    form.movimentacao_id = undefined
  }
})

watch(() => form.movimentacao_id, (id) => {
  const movimento = movimentacoes.value?.find(item => item.id === id)
  if (!movimento) return
  form.etapa = movimento.tipo_mov_dest === 'entrada' ? 'destino' : 'origem'
})

watch([() => form.movimentacao_id, () => form.etapa], ([id]) => {
  if (!id) {
    form.ordem_id = undefined
    medicoesCompartimentos.value = []
    return
  }
  const movimento = movimentacoes.value?.find(item => item.id === id)
  if (!movimento) return
  form.ordem_id = movimento.ordem_id || undefined
  form.produto_id = movimento.produto_id || undefined
  form.terminal_id = terminalMovimento(movimento) || undefined
  form.placa = movimento.placa?.[0] || ''
  form.temp_amostra = ''
  form.densid_obs = ''
  form.temp_ct = ''
  medicoesCompartimentos.value = lerCompartimentos(movimento.compartimentos).map(item => ({
    numero: item.numero,
    temp_amostra: '',
    densid_obs: '',
    temp_ct: ''
  }))
})

function terminalMovimento(movimento: MovimentoLab) {
  return form.etapa === 'destino'
    ? (movimento.terminal_dest_id || movimento.ordens?.terminal_id_dest || movimento.ordens?.terminal_id)
    : (movimento.terminal_orig_id || movimento.ordens?.terminal_id_orig || movimento.ordens?.terminal_id)
}

function lerCompartimentos(valor: Json | undefined): CompartimentoLab[] {
  if (!Array.isArray(valor)) return []
  return valor.flatMap((item) => {
    if (!item || typeof item !== 'object' || Array.isArray(item)) return []
    const numero = numeroLaboratorial(item.numero)
    const capacidade = numeroLaboratorial(item.capacidade_l)
    const quantidade = numeroLaboratorial(item.quantidade_amb)
    if (numero === null || !Number.isInteger(numero) || numero < 1 || capacidade === null || quantidade === null) return []
    return [{ numero, capacidade_l: capacidade, quantidade_amb: quantidade }]
  })
}

function detalhesCompartimentos(medicao: Medicao): MedicaoCompartimento[] {
  if (!Array.isArray(medicao.medicoes_compartimentos)) return []
  return medicao.medicoes_compartimentos.flatMap((item) => {
    if (!item || typeof item !== 'object' || Array.isArray(item)) return []
    const numero = numeroLaboratorial(item.numero)
    const dados = lerDadosLaboratoriais({
      temp_amostra: item.temp_amostra,
      densid_obs: item.densid_obs,
      temp_ct: item.temp_ct
    })
    return numero !== null && dados ? [{ numero, ...dados }] : []
  })
}

function volumeCompartimento(medicao: Medicao, numero: number) {
  return lerCompartimentos(medicao.movimentacoes?.compartimentos).find(item => item.numero === numero)?.quantidade_amb
}

function nomeProduto(id: string | null) {
  if (!id) return '—'
  return produtos.value?.find(p => p.id === id)?.nome || '—'
}

function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

async function novo() {
  await refreshMovimentacoes()
  medicoesCompartimentos.value = []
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
  const apuracao = usarMediasCompartimentos.value ? apuracaoCompartimentos.value : null
  const valores = usarMediasCompartimentos.value ? apuracao?.medias : lerDadosLaboratoriais(form)
  if (!form.produto_id || !form.terminal_id || !form.data_hora_medicao
    || !valores) {
    toast.add({
      title: usarMediasCompartimentos.value
        ? 'Preencha produto, terminal, horário e as três medições de cada compartimento.'
        : 'Preencha produto, terminal, horário e todos os valores laboratoriais.',
      color: 'warning'
    })
    return
  }
  const { temp_amostra: tempAmostra, densid_obs: densidade, temp_ct: tempCt } = valores
  if (form.escopo === 'veiculo' && !form.movimentacao_id && !form.placa.trim()) {
    toast.add({ title: 'Selecione a ordem/movimentação ou informe a placa do caminhão.', color: 'warning' })
    return
  }
  const dataHora = new Date(form.data_hora_medicao)
  if (!Number.isFinite(dataHora.getTime())) {
    toast.add({ title: 'Informe uma data e hora válidas.', color: 'warning' })
    return
  }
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
      medicoes_compartimentos: apuracao?.medicoes || [],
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
  return Number(n).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 4 })
}

function fmtDensidade(n: number | null | undefined) {
  if (n == null) return '—'
  return (n < 10 ? n : n / 1000).toLocaleString('pt-BR', { minimumFractionDigits: 4, maximumFractionDigits: 4 })
}

function fmtLitros(n: number | null | undefined) {
  return n == null ? '—' : n.toLocaleString('pt-BR', { maximumFractionDigits: 3 })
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
          Dens. obs média: {{ fmtDensidade(medias.densid_obs) }} g/mL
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
                Dens. obs (g/mL)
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
            <template
              v-for="m in filtradas"
              :key="m.id"
            >
              <tr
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
                  <div
                    v-if="detalhesCompartimentos(m).length > 1"
                    class="text-xs text-muted mt-1"
                  >
                    Média de {{ detalhesCompartimentos(m).length }} compartimentos
                  </div>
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
                  {{ fmtDensidade(m.densid_obs) }}
                </td>
                <td class="py-3 pr-3">
                  {{ fmt(m.temp_ct) }}
                </td>
                <td class="py-3 pr-3">
                  {{ nomeTerminal(m.terminal_id) }}
                </td>
                <td class="py-3 text-right">
                  <div class="flex items-center justify-end gap-1">
                    <UButton
                      v-if="detalhesCompartimentos(m).length"
                      size="sm"
                      variant="ghost"
                      color="neutral"
                      :icon="detalhesMedicaoId === m.id ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
                      :aria-expanded="detalhesMedicaoId === m.id"
                      title="Ver medições por compartimento"
                      @click="detalhesMedicaoId = detalhesMedicaoId === m.id ? null : m.id"
                    >
                      Amostras
                    </UButton>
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
              <tr v-if="detalhesMedicaoId === m.id">
                <td
                  colspan="9"
                  class="bg-elevated/40 p-4"
                >
                  <p class="text-sm font-medium mb-3">
                    Medições individuais utilizadas na média aritmética
                  </p>
                  <div class="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3">
                    <div
                      v-for="amostra in detalhesCompartimentos(m)"
                      :key="amostra.numero"
                      class="rounded-lg border border-default p-3"
                    >
                      <p class="font-medium">
                        Compartimento {{ amostra.numero }}
                        <span class="text-muted font-normal">· {{ fmtLitros(volumeCompartimento(m, amostra.numero)) }} L</span>
                      </p>
                      <dl class="grid grid-cols-2 gap-x-3 gap-y-1 mt-2 text-sm">
                        <dt class="text-muted">
                          Temp. amostra
                        </dt>
                        <dd>{{ fmt(amostra.temp_amostra) }} °C</dd>
                        <dt class="text-muted">
                          Densidade observada
                        </dt>
                        <dd>{{ fmtDensidade(amostra.densid_obs) }} g/mL</dd>
                        <dt class="text-muted">
                          Temp. CT
                        </dt>
                        <dd>{{ fmt(amostra.temp_ct) }} °C</dd>
                      </dl>
                    </div>
                  </div>
                </td>
              </tr>
            </template>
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
      :ui="{ content: 'sm:max-w-3xl' }"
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
                { label: 'Por caminhão — compartimentos, carga ou descarga', value: 'veiculo' }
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
              :disabled="etapaUnicaMovimento"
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
              :readonly="!!movimentoSelecionado"
              class="w-full uppercase"
            />
          </UFormField>
          <template v-if="usarMediasCompartimentos">
            <div class="rounded-xl border border-default divide-y divide-default">
              <div
                v-for="(amostra, indice) in medicoesCompartimentos"
                :key="amostra.numero"
                class="p-4"
              >
                <div class="flex flex-wrap items-center justify-between gap-2 mb-3">
                  <h2 class="font-medium">
                    Compartimento {{ amostra.numero }}
                  </h2>
                  <span class="text-sm text-muted">
                    {{ fmtLitros(compartimentosSelecionados[indice]?.quantidade_amb) }} L · {{ nomeProduto(form.produto_id || null) }}
                  </span>
                </div>
                <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <UFormField
                    label="Temp. amostra (°C)"
                    required
                  >
                    <UInput
                      v-model="amostra.temp_amostra"
                      inputmode="decimal"
                      placeholder="Ex.: 25,5"
                      class="w-full"
                    />
                  </UFormField>
                  <UFormField
                    label="Dens. observada"
                    required
                  >
                    <UInput
                      v-model="amostra.densid_obs"
                      inputmode="decimal"
                      placeholder="Ex.: 0,8320 ou 832"
                      class="w-full"
                    />
                  </UFormField>
                  <UFormField
                    label="Temp. CT (°C)"
                    required
                  >
                    <UInput
                      v-model="amostra.temp_ct"
                      inputmode="decimal"
                      placeholder="Ex.: 26,0"
                      class="w-full"
                    />
                  </UFormField>
                </div>
              </div>
            </div>
            <div class="rounded-xl border border-primary/20 bg-primary/5 p-4">
              <h2 class="font-medium mb-1">
                Média dos {{ medicoesCompartimentos.length }} compartimentos · uma análise
              </h2>
              <p class="text-sm text-muted mb-3">
                Soma das medições dividida por {{ medicoesCompartimentos.length }}. Estas médias serão usadas para calcular a densidade a 20 °C e o fator de conversão.
              </p>
              <div class="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <UFormField label="Temp. amostra (°C)">
                  <UInput
                    :model-value="fmt(apuracaoCompartimentos?.medias.temp_amostra)"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Dens. observada (g/mL)">
                  <UInput
                    :model-value="fmtDensidade(apuracaoCompartimentos?.medias.densid_obs)"
                    readonly
                    class="w-full"
                  />
                </UFormField>
                <UFormField label="Temp. CT (°C)">
                  <UInput
                    :model-value="fmt(apuracaoCompartimentos?.medias.temp_ct)"
                    readonly
                    class="w-full"
                  />
                </UFormField>
              </div>
            </div>
          </template>
          <div
            v-else
            class="grid grid-cols-1 sm:grid-cols-3 gap-4"
          >
            <UFormField
              label="Temp. amostra (°C)"
              required
            >
              <UInput
                v-model="form.temp_amostra"
                inputmode="decimal"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Dens. observada"
              required
            >
              <UInput
                v-model="form.densid_obs"
                inputmode="decimal"
                placeholder="Ex.: 0,8320 ou 832"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Temp. CT (°C)"
              required
            >
              <UInput
                v-model="form.temp_ct"
                inputmode="decimal"
                class="w-full"
              />
            </UFormField>
          </div>
          <p class="text-xs text-muted">
            Densidade aceita em g/mL (0,8320) ou kg/m³ (832). A unidade é normalizada antes do cálculo.
          </p>
          <UFormField label="Produto">
            <USelect
              v-model="form.produto_id"
              :items="produtoItems"
              :disabled="!!movimentoSelecionado"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              :disabled="!!movimentoSelecionado"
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
