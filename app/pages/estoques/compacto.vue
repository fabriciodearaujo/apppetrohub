<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { hojeISO, litros, ontemISO } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Linha = {
  produto_id: string
  produto_nome: string
  estoque_inicial: number
  entradas: number
  saidas: number
  estoque_final: number
  capacidade: number
  transito: number
  finalDoDia: number
  espaco: number
}

const dataRef = ref(hojeISO())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const carregando = ref(false)
const linhas = ref<Linha[]>([])

const { data: terminais } = await useAsyncData('comp-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const terminalNome = computed(() => terminais.value?.find(t => t.id === terminalId.value)?.nome || '—')

const totais = computed(() => {
  const list = linhas.value
  return {
    tanque: list.reduce((s, l) => s + Number(l.estoque_final), 0),
    transito: list.reduce((s, l) => s + Number(l.transito), 0),
    final: list.reduce((s, l) => s + Number(l.finalDoDia), 0),
    capacidade: list.reduce((s, l) => s + Number(l.capacidade), 0),
    espaco: list.reduce((s, l) => s + Number(l.espaco), 0),
    entradas: list.reduce((s, l) => s + Number(l.entradas), 0),
    saidas: list.reduce((s, l) => s + Number(l.saidas), 0)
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
      p_data_ini: dataRef.value,
      p_data_fim: dataRef.value
    })
    if (error) throw error

    const base = (data || []) as Omit<Linha, 'transito' | 'finalDoDia' | 'espaco'>[]

    // Trânsito: transferências do dia ainda em movimento (saída sem entrada no mesmo terminal)
    const { data: transf, error: tErr } = await client
      .from('movimentacoes')
      .select('produto_id, saida_vinte, entrada_vinte, terminal_orig_id, terminal_dest_id')
      .eq('tipo_op', 'transf')
      .gte('data_mov', `${dataRef.value}T00:00:00`)
      .lte('data_mov', `${dataRef.value}T23:59:59.999`)
    if (tErr) throw tErr

    const transitoPorProduto = new Map<string, number>()
    for (const m of transf || []) {
      if (!m.produto_id) continue
      // volume em trânsito saindo deste terminal
      if (m.terminal_orig_id === terminalId.value) {
        const v = Number(m.saida_vinte || 0) - Number(m.entrada_vinte || 0)
        if (v > 0) {
          transitoPorProduto.set(m.produto_id, (transitoPorProduto.get(m.produto_id) || 0) + v)
        }
      }
    }

    linhas.value = base.map((l) => {
      const transito = transitoPorProduto.get(l.produto_id) || 0
      const finalDoDia = Number(l.estoque_final) + transito
      const espaco = Number(l.capacidade) - finalDoDia
      return { ...l, transito, finalDoDia, espaco }
    })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    linhas.value = []
  } finally {
    carregando.value = false
  }
}

function imprimir() {
  if (import.meta.client) window.print()
}

function exportar() {
  downloadCsv(
    stampFilename('compacto'),
    ['Produto', 'Inicial', 'Entradas', 'Saidas', 'Tanque', 'Transito', 'Final', 'Capacidade', 'Espaco'],
    linhas.value.map(l => [
      l.produto_nome,
      l.estoque_inicial,
      l.entradas,
      l.saidas,
      l.estoque_final,
      l.transito,
      l.finalDoDia,
      l.capacidade,
      l.espaco
    ])
  )
}

onMounted(() => {
  if (!terminalId.value && terminais.value?.[0]) terminalId.value = terminais.value[0].id
  if (terminalId.value) consultar()
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Compacto final
        </h1>
        <p class="text-sm text-muted mt-1">
          Fechamento do dia — tanque + trânsito = posição final.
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
      <div class="flex flex-wrap gap-3 items-end">
        <UFormField
          label="Terminal"
          class="min-w-52"
        >
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Data">
          <UInput
            v-model="dataRef"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UButton
          variant="soft"
          @click="dataRef = hojeISO(); consultar()"
        >
          Hoje
        </UButton>
        <UButton
          variant="soft"
          @click="dataRef = ontemISO(); consultar()"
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
    </UCard>

    <UCard>
      <div class="flex flex-wrap justify-between gap-2 mb-4 print:mb-2">
        <div>
          <p class="text-xs text-muted uppercase tracking-wide">
            Compacto diário
          </p>
          <p class="font-semibold">
            {{ terminalNome }} · {{ dataRef.split('-').reverse().join('/') }}
          </p>
        </div>
        <div class="flex gap-2 print:hidden">
          <UButton
            variant="soft"
            color="neutral"
            icon="i-lucide-download"
            :disabled="!linhas.length"
            @click="exportar"
          >
            CSV
          </UButton>
          <UButton
            variant="outline"
            color="neutral"
            icon="i-lucide-printer"
            @click="imprimir"
          >
            Imprimir
          </UButton>
        </div>
      </div>

      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!linhas.length"
        class="text-sm text-muted"
      >
        Sem dados para o terminal nesta data.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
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
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Trânsito
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Final do dia
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Capacidade
              </th>
              <th class="py-2 font-medium text-right">
                Espaço
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="l in linhas"
              :key="l.produto_id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ l.produto_nome }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.estoque_inicial) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ litros(l.entradas) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ litros(l.saidas) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.estoque_final) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.transito) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums font-semibold">
                {{ litros(l.finalDoDia) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(l.capacidade) }}
              </td>
              <td
                class="py-2.5 text-right tabular-nums"
                :class="l.espaco < 0 ? 'text-error font-medium' : ''"
              >
                {{ litros(l.espaco) }}
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr class="border-t-2 border-default font-semibold">
              <td class="py-3 pr-3">
                Total
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.entradas) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.saidas) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.tanque) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.transito) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.final) }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(totais.capacidade) }}
              </td>
              <td class="py-3 text-right tabular-nums">
                {{ litros(totais.espaco) }}
              </td>
            </tr>
          </tfoot>
        </table>
      </div>
    </UCard>
  </div>
</template>
