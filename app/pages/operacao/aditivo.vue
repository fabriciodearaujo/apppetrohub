<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import { intervaloDiaOperacional } from '~/utils/extratoTanque'
import type { Database } from '~/types/database.types'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const insumoId = ref<string | undefined>()
const dataIni = ref(dataHojeSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const entradaAberta = ref(false)
const salvando = ref(false)
const quantidadeEntrada = ref('')
const observacoes = ref('')

const { data: terminais } = await useAsyncData('aditivo-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: insumos } = await useAsyncData('aditivo-insumos', async () => {
  const { data, error } = await client.from('aditivo_insumos')
    .select('id, nome, codigo, frasco_ml, ativo')
    .eq('ativo', true)
    .order('nome')
  if (error) throw error
  return data
})

const insumoItems = computed(() => (insumos.value ?? [])
  .map(insumo => ({ label: insumo.nome, value: insumo.id })))
const insumoSelecionado = computed(() => insumos.value?.find(insumo => insumo.id === insumoId.value))

const terminalItems = computed(() => (terminais.value ?? [])
  .filter(terminal => terminal.ativo)
  .map(terminal => ({ label: terminal.nome, value: terminal.id })))

const { data: saldo, refresh: refreshSaldo } = await useAsyncData(
  'aditivo-saldo-terminal',
  async () => {
    if (!terminalId.value || !insumoId.value) return null
    const { data, error } = await client.rpc('saldo_aditivo', {
      p_terminal_id: terminalId.value,
      p_insumo_id: insumoId.value
    })
    if (error) throw error
    return Number(data)
  },
  { watch: [terminalId, insumoId] }
)

const { data: lancamentos, pending, refresh: refreshLancamentos } = await useAsyncData(
  'aditivo-lancamentos-terminal',
  async () => {
    if (!terminalId.value || !insumoId.value) return []
    const inicio = intervaloDiaOperacional(dataIni.value).inicio
    const fim = intervaloDiaOperacional(dataFim.value).fim
    return buscarTodasPaginas(async (primeiro, ultimo) => {
      const { data, error } = await client.from('aditivo_lancamentos')
        .select('id, tipo, quantidade_l, volume_carregado_l, dose_ml_por_1000_l, observacoes, created_at, analise_id, movimentacao_id')
        .eq('terminal_id', terminalId.value!)
        .eq('insumo_id', insumoId.value!)
        .gte('created_at', inicio)
        .lt('created_at', fim)
        .order('created_at', { ascending: false })
        .range(primeiro, ultimo)
      return { data, error }
    })
  },
  { watch: [terminalId, insumoId, dataIni, dataFim] }
)

const totalSaldoInicial = computed(() => (lancamentos.value ?? [])
  .filter(item => item.tipo === 'saldo_inicial')
  .reduce((total, item) => total + Number(item.quantidade_l), 0))
const totalEntradas = computed(() => (lancamentos.value ?? [])
  .filter(item => item.tipo === 'entrada' || item.tipo === 'estorno')
  .reduce((total, item) => total + Number(item.quantidade_l), 0))
const totalConsumo = computed(() => (lancamentos.value ?? [])
  .filter(item => item.quantidade_l < 0)
  .reduce((total, item) => total + Math.abs(Number(item.quantidade_l)), 0))

function formatarLitros(valor: number | null | undefined) {
  return Number(valor || 0).toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 })
}

function frascosEquivalentes(litros: number | null | undefined) {
  return (Number(litros || 0) * 1000 / Number(insumoSelecionado.value?.frasco_ml || 500))
    .toLocaleString('pt-BR', { maximumFractionDigits: 2 })
}

function rotuloTipo(tipo: string) {
  return tipo === 'saldo_inicial' ? 'Saldo inicial' : tipo
}

async function registrarEntrada() {
  const quantidade = Number(quantidadeEntrada.value.replace(',', '.'))
  if (!terminalId.value || !insumoId.value || !Number.isFinite(quantidade) || quantidade <= 0) {
    toast.add({ title: 'Selecione a base, o tipo de aditivo e uma quantidade positiva em litros.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.rpc('registrar_entrada_aditivo', {
      p_terminal_id: terminalId.value,
      p_insumo_id: insumoId.value,
      p_empresa_id: auth.usuario?.empresaId || null,
      p_quantidade_l: quantidade,
      p_observacoes: observacoes.value.trim() || null
    })
    if (error) throw error
    quantidadeEntrada.value = ''
    observacoes.value = ''
    entradaAberta.value = false
    await Promise.all([refreshSaldo(), refreshLancamentos()])
    toast.add({ title: 'Entrada de aditivo registrada.', color: 'success' })
  } catch (error) {
    toast.add({ title: error instanceof Error ? error.message : 'Erro ao registrar entrada.', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function atualizar() {
  await Promise.all([refreshSaldo(), refreshLancamentos()])
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Controle de aditivo
        </h1>
        <p class="mt-1 text-sm text-muted">
          Estoques separados de aditivo para gasolina e diesel, em litros por base.
          O consumo é registrado ao emitir o certificado de origem da venda aditivada.
        </p>
      </div>
      <UButton
        to="/sessoes/operacao"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2 lg:grid-cols-4">
        <UFormField label="Base">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Selecione a base"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Tipo de aditivo">
          <USelect
            v-model="insumoId"
            :items="insumoItems"
            placeholder="Gasolina ou diesel"
            class="w-full"
          />
        </UFormField>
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
      </div>
    </UCard>

    <UAlert
      v-if="terminalId && !insumoId"
      color="neutral"
      variant="soft"
      title="Selecione o aditivo para consultar o saldo de gasolina ou diesel."
    />

    <UCard v-if="terminalId && insumoId">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div>
          <p class="text-sm text-muted">
            Saldo atual de {{ insumoSelecionado?.nome }} nesta base, independentemente do filtro de datas
          </p>
          <p class="text-2xl font-semibold tabular-nums">
            {{ formatarLitros(saldo) }} L
          </p>
          <p class="text-xs text-muted">
            Equivalente a {{ frascosEquivalentes(saldo) }} frascos de {{ insumoSelecionado?.frasco_ml }} mL; inclui frascos abertos.
          </p>
        </div>
        <UButton
          icon="i-lucide-plus"
          @click="entradaAberta = true"
        >
          Registrar entrada
        </UButton>
      </div>
    </UCard>

    <UCard v-if="terminalId && insumoId">
      <div class="mb-3 flex flex-wrap items-center justify-between gap-2 text-sm">
        <span class="text-muted">{{ lancamentos?.length || 0 }} lançamentos no período</span>
        <span class="tabular-nums">Saldo inicial: {{ formatarLitros(totalSaldoInicial) }} L · Entradas/estornos: {{ formatarLitros(totalEntradas) }} L · Consumo: {{ formatarLitros(totalConsumo) }} L</span>
      </div>
      <p
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </p>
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
                Referência
              </th>
              <th class="py-2 pr-3 font-medium">
                Observação
              </th>
              <th class="py-2 text-right font-medium">
                Litros
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in lancamentos"
              :key="item.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 whitespace-nowrap">
                {{ new Date(item.created_at).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
              </td>
              <td class="py-2.5 pr-3 capitalize">
                {{ rotuloTipo(item.tipo) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ item.analise_id ? 'Certificado' : item.tipo === 'saldo_inicial' ? 'Implantação' : 'Entrada manual' }}
                <span
                  v-if="item.tipo === 'consumo' && item.volume_carregado_l != null"
                  class="block text-xs text-muted"
                >
                  {{ formatarLitros(item.volume_carregado_l) }} L × {{ item.dose_ml_por_1000_l }} mL/1.000 L
                </span>
              </td>
              <td class="py-2.5 pr-3">
                {{ item.observacoes || '—' }}
              </td>
              <td
                class="py-2.5 text-right tabular-nums"
                :class="item.quantidade_l < 0 ? 'text-error' : 'text-success'"
              >
                {{ item.quantidade_l > 0 ? '+' : '' }}{{ formatarLitros(item.quantidade_l) }}
              </td>
            </tr>
            <tr v-if="!lancamentos?.length">
              <td
                colspan="5"
                class="py-5 text-center text-muted"
              >
                Nenhum lançamento no período.
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="mt-3 flex justify-end">
        <UButton
          size="sm"
          variant="ghost"
          color="neutral"
          icon="i-lucide-refresh-cw"
          @click="atualizar"
        >
          Atualizar
        </UButton>
      </div>
    </UCard>

    <UModal
      v-model:open="entradaAberta"
      :title="`Registrar entrada — ${insumoSelecionado?.nome || 'aditivo'}`"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField
            label="Quantidade (L)"
            required
            :help="`Cada frasco de ${insumoSelecionado?.frasco_ml || 500} mL equivale a ${(insumoSelecionado?.frasco_ml || 500) / 1000} L.`"
          >
            <UInput
              v-model="quantidadeEntrada"
              type="number"
              min="0.001"
              step="0.001"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Observação / documento">
            <UInput
              v-model="observacoes"
              class="w-full"
            />
          </UFormField>
          <div class="flex justify-end gap-2">
            <UButton
              variant="ghost"
              color="neutral"
              @click="entradaAberta = false"
            >
              Cancelar
            </UButton>
            <UButton
              :loading="salvando"
              @click="registrarEntrada"
            >
              Salvar entrada
            </UButton>
          </div>
        </div>
      </template>
    </UModal>
  </div>
</template>
