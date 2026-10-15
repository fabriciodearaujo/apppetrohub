<script setup lang="ts">
import type { Database } from '~/types/database.types'
import type { BaseCompacto, LinhaCompacto, RelatorioCompacto } from '~/utils/compactoFinal'
import { totaisPorProduto } from '~/utils/compactoFinal'
import { gerarPdfCompacto } from '~/utils/compactoPdf'
import { downloadCsv } from '~/utils/exportCsv'
import { hojeISO, litros, ontemISO } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const dataRef = ref(hojeISO())
const filtroBase = ref('todas')
const carregando = ref(false)
const baixandoPdf = ref(false)
const relatorio = ref<RelatorioCompacto | null>(null)

const basesPermitidas = computed(() => auth.usuario?.basesAutorizadas ?? [])
const opcoesBase = computed(() => [
  { label: 'Todas as bases permitidas', value: 'todas' },
  ...basesPermitidas.value.map(base => ({ label: base.nome, value: base.id }))
])
const relatorioAtual = computed(() => relatorio.value?.data === dataRef.value && relatorio.value?.filtro === filtroBase.value ? relatorio.value : null)
const totais = computed(() => totaisPorProduto(relatorioAtual.value?.bases ?? []))
const dataFormatada = computed(() => dataRef.value.split('-').reverse().join('/'))

async function consultar() {
  const autorizadas = basesPermitidas.value
  if (!autorizadas.length) {
    toast.add({ title: 'Você não possui bases autorizadas para esta consulta.', color: 'warning' })
    return
  }
  const bases = filtroBase.value === 'todas' ? autorizadas : autorizadas.filter(base => base.id === filtroBase.value)
  if (!bases.length) {
    toast.add({ title: 'Selecione uma base autorizada.', color: 'warning' })
    return
  }
  const dataConsulta = dataRef.value
  const filtroConsulta = filtroBase.value
  carregando.value = true
  try {
    const blocos: BaseCompacto[] = await Promise.all(bases.map(async (base) => {
      const [{ data: saldos, error: saldoErro }, { data: transferencias, error: transfErro }] = await Promise.all([
        client.rpc('estoque_geral_periodo', {
          p_terminal_id: base.id,
          p_data_ini: dataConsulta,
          p_data_fim: dataConsulta
        }),
        client.from('movimentacoes')
          .select('produto_id, saida_vinte, entrada_vinte')
          .eq('tipo_op', 'transf')
          .eq('terminal_orig_id', base.id)
          .gte('data_mov', `${dataConsulta}T00:00:00`)
          .lte('data_mov', `${dataConsulta}T23:59:59.999`)
      ])
      if (saldoErro) throw saldoErro
      if (transfErro) throw transfErro

      const transitoPorProduto = new Map<string, number>()
      for (const item of transferencias ?? []) {
        if (!item.produto_id) continue
        const diferenca = Number(item.saida_vinte ?? 0) - Number(item.entrada_vinte ?? 0)
        if (diferenca > 0) transitoPorProduto.set(item.produto_id, (transitoPorProduto.get(item.produto_id) ?? 0) + diferenca)
      }

      const linhas: LinhaCompacto[] = (saldos ?? []).map((item) => {
        const tanque = Number(item.estoque_final ?? 0)
        const transito = transitoPorProduto.get(item.produto_id) ?? 0
        const finalDoDia = tanque + transito
        const capacidade = Number(item.capacidade ?? 0)
        return {
          produto_id: item.produto_id,
          produto_nome: item.produto_nome,
          estoque_inicial: Number(item.estoque_inicial ?? 0),
          entradas: Number(item.entradas ?? 0),
          saidas: Number(item.saidas ?? 0),
          estoque_final: tanque,
          capacidade,
          transito,
          finalDoDia,
          espaco: capacidade - finalDoDia
        }
      })
      return { id: base.id, nome: base.nome, linhas }
    }))
    relatorio.value = { data: dataConsulta, filtro: filtroConsulta, bases: blocos }
  } catch (error) {
    relatorio.value = null
    toast.add({ title: error instanceof Error ? error.message : 'Falha ao consultar o estoque compacto.', color: 'error' })
  } finally {
    carregando.value = false
  }
}

function consultarData(data: string) {
  dataRef.value = data
  consultar()
}

function exportarCsv() {
  const atual = relatorioAtual.value
  if (!atual) return
  downloadCsv(
    `compacto-final-${atual.data}.csv`,
    ['Base', 'Produto', 'Inicial', 'Entradas', 'Saídas', 'Tanque', 'Trânsito', 'Total', 'Capacidade', 'Espaço'],
    atual.bases.flatMap(base => base.linhas.map(linha => [
      base.nome,
      linha.produto_nome,
      linha.estoque_inicial,
      linha.entradas,
      linha.saidas,
      linha.estoque_final,
      linha.transito,
      linha.finalDoDia,
      linha.capacidade,
      linha.espaco
    ]))
  )
}

async function baixarPdf() {
  const atual = relatorioAtual.value
  if (!import.meta.client || !atual || baixandoPdf.value) return
  baixandoPdf.value = true
  try {
    const bytes = await gerarPdfCompacto(atual)
    const url = URL.createObjectURL(new Blob([new Uint8Array(bytes)], { type: 'application/pdf' }))
    const link = document.createElement('a')
    link.href = url
    link.download = `compacto-final-${atual.data}.pdf`
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (error) {
    console.error('Falha ao gerar PDF do estoque compacto', error)
    toast.add({ title: 'Não foi possível gerar o PDF.', color: 'error' })
  } finally {
    baixandoPdf.value = false
  }
}

onMounted(() => {
  if (basesPermitidas.value.length) consultar()
})
</script>

<template>
  <div class="mx-auto flex max-w-5xl flex-col gap-5">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Relatório compacto - {{ dataFormatada }}
        </h1>
        <p class="mt-1 text-sm text-muted">
          Posição a 20 °C por base: tanque + volume em trânsito = total.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <UButton
          to="/sessoes/estoques"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-file-down"
          :loading="baixandoPdf"
          :disabled="!relatorioAtual"
          @click="baixarPdf"
        >
          Baixar PDF
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="flex flex-wrap items-end gap-3">
        <UFormField
          label="Base"
          class="min-w-56"
        >
          <USelect
            v-model="filtroBase"
            :items="opcoesBase"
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
          @click="consultarData(hojeISO())"
        >
          Hoje
        </UButton>
        <UButton
          variant="soft"
          @click="consultarData(ontemISO())"
        >
          Ontem
        </UButton>
        <UButton
          icon="i-lucide-search"
          :loading="carregando"
          @click="consultar"
        >
          Consultar
        </UButton>
        <UButton
          icon="i-lucide-download"
          color="neutral"
          variant="outline"
          :disabled="!relatorioAtual"
          @click="exportarCsv"
        >
          CSV
        </UButton>
      </div>
    </UCard>

    <p
      v-if="carregando"
      class="text-sm text-muted"
    >
      Carregando as bases…
    </p>
    <p
      v-else-if="!relatorioAtual"
      class="text-sm text-muted"
    >
      Consulte a data e as bases selecionadas para visualizar o relatório.
    </p>
    <template v-else>
      <p class="text-xs text-muted">
        Valores em litros a 20 °C. São exibidas apenas as bases autorizadas para sua conta.
      </p>
      <div
        v-for="base in relatorioAtual.bases"
        :key="base.id"
        class="rounded-lg border border-default bg-default p-4 shadow-sm"
      >
        <h2 class="mb-3 flex items-center gap-2 text-sm font-semibold text-primary">
          <UIcon
            name="i-lucide-map-pin"
            class="size-4"
          />
          {{ base.nome }}
        </h2>
        <div class="overflow-x-auto">
          <table class="w-full min-w-[520px] text-sm">
            <thead>
              <tr class="border-b border-default text-xs text-muted">
                <th class="pb-2 text-left font-medium">
                  Produto
                </th>
                <th class="pb-2 text-right font-medium">
                  Tanque
                </th>
                <th class="pb-2 text-center font-medium">
&nbsp;
                </th>
                <th class="pb-2 text-right font-medium">
                  Trânsito
                </th>
                <th class="pb-2 text-center font-medium">
&nbsp;
                </th>
                <th class="pb-2 text-right font-medium">
                  Total
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="linha in base.linhas"
                :key="linha.produto_id"
                class="border-b border-default/50 last:border-0"
              >
                <td class="py-2 pr-4 font-medium">
                  {{ linha.produto_nome }}
                </td>
                <td class="py-2 text-right tabular-nums">
                  {{ litros(linha.estoque_final) }}
                </td>
                <td class="px-3 text-center text-muted">
                  +
                </td>
                <td class="py-2 text-right tabular-nums">
                  {{ litros(linha.transito) }}
                </td>
                <td class="px-3 text-center text-muted">
                  =
                </td>
                <td class="py-2 text-right font-semibold tabular-nums text-primary">
                  {{ litros(linha.finalDoDia) }}
                </td>
              </tr>
              <tr v-if="!base.linhas.length">
                <td
                  colspan="6"
                  class="py-4 text-muted"
                >
                  Sem produtos em operação nesta data.
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <details
          v-if="base.linhas.length"
          class="mt-3 border-t border-default pt-3 text-xs"
        >
          <summary class="cursor-pointer font-medium text-muted">
            Ver movimentação detalhada
          </summary>
          <div class="mt-3 overflow-x-auto">
            <table class="w-full min-w-[650px]">
              <thead>
                <tr class="text-muted">
                  <th class="pb-2 text-left">
                    Produto
                  </th><th class="pb-2 text-right">
                    Inicial
                  </th><th class="pb-2 text-right">
                    Entradas
                  </th><th class="pb-2 text-right">
                    Saídas
                  </th><th class="pb-2 text-right">
                    Capacidade
                  </th><th class="pb-2 text-right">
                    Espaço
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="linha in base.linhas"
                  :key="linha.produto_id"
                  class="border-t border-default/50"
                >
                  <td class="py-1.5 pr-3">
                    {{ linha.produto_nome }}
                  </td>
                  <td class="text-right tabular-nums">
                    {{ litros(linha.estoque_inicial) }}
                  </td>
                  <td class="text-right tabular-nums">
                    {{ litros(linha.entradas) }}
                  </td>
                  <td class="text-right tabular-nums">
                    {{ litros(linha.saidas) }}
                  </td>
                  <td class="text-right tabular-nums">
                    {{ litros(linha.capacidade) }}
                  </td>
                  <td
                    class="text-right tabular-nums"
                    :class="linha.espaco < 0 ? 'text-error font-semibold' : ''"
                  >
                    {{ litros(linha.espaco) }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </details>
      </div>

      <div class="rounded-lg border border-primary bg-default p-4">
        <h2 class="mb-3 text-center text-sm font-semibold text-primary">
          TOTAL GERAL DAS BASES EXIBIDAS
        </h2>
        <div class="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
          <div
            v-for="total in totais"
            :key="total.id"
            class="rounded-md bg-muted/40 px-3 py-2 text-xs"
          >
            <span class="font-medium">{{ total.nome }}</span>
            <span class="mt-1 block tabular-nums">{{ litros(total.tanque) }} + {{ litros(total.transito) }} = <strong class="text-primary">{{ litros(total.total) }} L</strong></span>
          </div>
          <p
            v-if="!totais.length"
            class="text-sm text-muted"
          >
            Sem dados para esta data.
          </p>
        </div>
      </div>
    </template>
  </div>
</template>
