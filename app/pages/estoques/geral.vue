<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { hojeISO, litros, ontemISO } from '~/utils/estoque'
import type { ConsultaRodas } from '~/utils/sobreRodas'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type LinhaEstoque = {
  produto_id: string
  produto_nome: string
  estoque_inicial: number
  entradas: number
  saidas: number
  estoque_final: number
  capacidade: number
}

const { data: terminais } = await useAsyncData('est-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const dataIni = ref(hojeISO())
const dataFim = ref(hojeISO())
const carregando = ref(false)
const linhas = ref<LinhaEstoque[]>([])
const rodas = ref<ConsultaRodas | null>(null)
watch([terminalId, dataIni, dataFim], () => {
  rodas.value = null
  linhas.value = []
})

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)

const totais = computed(() => {
  const list = linhas.value
  return {
    inicial: list.reduce((s, l) => s + Number(l.estoque_inicial), 0),
    entradas: list.reduce((s, l) => s + Number(l.entradas), 0),
    saidas: list.reduce((s, l) => s + Number(l.saidas), 0),
    final: list.reduce((s, l) => s + Number(l.estoque_final), 0),
    capacidade: list.reduce((s, l) => s + Number(l.capacidade), 0)
  }
})

async function consultar() {
  if (!terminalId.value) {
    toast.add({ title: 'Selecione um terminal.', color: 'warning' })
    return
  }
  carregando.value = true
  try {
    const { data, error } = await client.rpc('estoque_geral_periodo', {
      p_terminal_id: terminalId.value,
      p_data_ini: dataIni.value,
      p_data_fim: dataFim.value
    })
    if (error) throw error
    linhas.value = (data as LinhaEstoque[]) || []
    const { data: sobreRodas, error: erroRodas } = await client.rpc('consultar_sobre_rodas', {
      p_terminal: terminalId.value, p_ate: `${dataFim.value}T23:59:59.999-03:00`
    })
    if (erroRodas) throw erroRodas
    rodas.value = sobreRodas as unknown as ConsultaRodas
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    linhas.value = []
    rodas.value = null
  } finally {
    carregando.value = false
  }
}

function setHoje() {
  dataIni.value = hojeISO()
  dataFim.value = hojeISO()
}

function setOntem() {
  dataIni.value = ontemISO()
  dataFim.value = ontemISO()
}

onMounted(() => {
  if (!terminalId.value && terminais.value?.[0]) {
    terminalId.value = terminais.value[0].id
  }
  if (terminalId.value) consultar()
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Estoque geral
        </h1>
        <p class="text-sm text-muted mt-1">
          Saldos por produto no terminal (RPC estoque_geral_periodo). Valores a 20 °C.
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

    <UButton
      to="/estoques/medicao-automatica"
      variant="soft"
      icon="i-lucide-radio"
      class="self-start"
    >
      Medição automática (piloto)
    </UButton>

    <UCard>
      <div class="flex flex-wrap gap-3 items-end">
        <UFormField
          label="Terminal"
          class="min-w-52"
        >
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            value-key="value"
            label-key="label"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Data inicial">
          <UInput
            v-model="dataIni"
            type="date"
          />
        </UFormField>
        <UFormField label="Data final">
          <UInput
            v-model="dataFim"
            type="date"
          />
        </UFormField>
        <div class="flex gap-2">
          <UButton
            size="sm"
            variant="soft"
            color="neutral"
            @click="setHoje"
          >
            Hoje
          </UButton>
          <UButton
            size="sm"
            variant="soft"
            color="neutral"
            @click="setOntem"
          >
            Ontem
          </UButton>
          <UButton
            :loading="carregando"
            icon="i-lucide-search"
            @click="consultar"
          >
            Consultar
          </UButton>
        </div>
      </div>
    </UCard>

    <UCard v-if="rodas?.posicoes.length">
      <div class="flex flex-wrap justify-between gap-3 mb-3">
        <h2 class="font-semibold">
          Consolidado da base no fim do período · litros a 20 °C
        </h2>
        <UButton
          to="/estoques/sobre-rodas"
          variant="soft"
        >
          Gerenciar estoque sobre rodas
        </UButton>
      </div>
      <div
        v-for="p in rodas.posicoes"
        :key="p.produto_id"
        class="py-2 border-b border-default"
      >
        {{ p.produto_nome }}: tanques {{ litros(p.tanques_20) }} + sobre rodas {{ litros(p.sobre_rodas_20) }} =
        <strong>{{ litros(Number(p.tanques_20) + Number(p.sobre_rodas_20)) }} L</strong>
      </div>
      <p class="text-sm text-muted mt-3">
        Os indicadores abaixo são do estoque físico. Entradas nos tanques incluem descargas do saldo sobre rodas, que não são novas compras.
      </p>
    </UCard>
    <div class="grid grid-cols-2 lg:grid-cols-5 gap-3">
      <UCard>
        <p class="text-xs text-muted">
          Sd. inicial
        </p>
        <p class="text-lg font-semibold mt-1">
          {{ litros(totais.inicial) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Entradas
        </p>
        <p class="text-lg font-semibold mt-1">
          {{ litros(totais.entradas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas
        </p>
        <p class="text-lg font-semibold mt-1">
          {{ litros(totais.saidas) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Sd. final
        </p>
        <p class="text-lg font-semibold mt-1">
          {{ litros(totais.final) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Espaço
        </p>
        <p class="text-lg font-semibold mt-1">
          {{ litros(totais.capacidade - totais.final) }}
        </p>
      </UCard>
    </div>

    <UCard>
      <div class="overflow-x-auto">
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Inicial
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Entradas
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Saídas
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Final
              </th>
              <th class="py-2 font-medium text-right">
                Capacidade
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="l in linhas"
              :key="l.produto_id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ l.produto_nome }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(l.estoque_inicial) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(l.entradas) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(l.saidas) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums font-medium">
                {{ litros(l.estoque_final) }}
              </td>
              <td class="py-3 text-right tabular-nums text-muted">
                {{ litros(l.capacidade) }}
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!linhas.length && !carregando"
          class="text-sm text-muted py-4"
        >
          Sem dados. Cadastre terminais, tanques e movimentações_tanque, depois consulte.
        </p>
      </div>
    </UCard>
  </div>
</template>
