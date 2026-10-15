<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { colorStatusCacl, dataBr, labelStatusCacl } from '~/utils/operacao'
import { litros } from '~/utils/estoque'
import { gerarPdfCacl } from '~/utils/caclPdf'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const baseId: string = auth.usuario?.terminalId ?? ''
if (!baseId) throw createError({ statusCode: 403, statusMessage: 'Selecione uma base para consultar o CACL.' })

const id = computed(() => String(route.params.id))
const exportandoPdf = ref(false)
const toast = useToast()

const { data, pending } = await useAsyncData(
  () => `cacl-view-${baseId}-${id.value}`,
  async () => {
    const { data: cacl, error } = await client.from('cacl').select('*').eq('id', id.value).eq('terminal_id', baseId).single()
    if (error) throw error

    const [{ data: tanques }, { data: produtos }, { data: terminais }] = await Promise.all([
      client.from('tanques').select('id, referencia').eq('terminal_id', baseId),
      client.from('produtos').select('id, nome, nome_dois, ativo'),
      client.from('terminais').select('id, nome, ativo').eq('id', baseId)
    ])

    return { cacl, tanques: tanques || [], produtos: produtos || [], terminais: terminais || [] }
  },
  { watch: [id] }
)

function nomeTanque(tid: string | null) {
  return data.value?.tanques.find(t => t.id === tid)?.referencia || '—'
}
function nomeProduto(pid: string | null) {
  const p = data.value?.produtos.find(x => x.id === pid)
  return p?.nome_dois || p?.nome || '—'
}
function nomeTerminal(tid: string | null) {
  return data.value?.terminais.find(t => t.id === tid)?.nome || '—'
}

function imprimir() {
  if (import.meta.client) window.print()
}

async function baixarPdf() {
  if (!import.meta.client || !data.value?.cacl || exportandoPdf.value) return
  exportandoPdf.value = true
  try {
    const cacl = data.value.cacl
    const bytes = await gerarPdfCacl({
      cacl,
      terminal: nomeTerminal(cacl.terminal_id),
      tanque: nomeTanque(cacl.tanque_id),
      produto: nomeProduto(cacl.produto_id)
    })
    const blob = new Blob([new Uint8Array(bytes)], { type: 'application/pdf' })
    const url = URL.createObjectURL(blob)
    const link = document.createElement('a')
    link.href = url
    link.download = `cacl-${cacl.numero_controle ?? cacl.id}-${cacl.data}.pdf`
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (error) {
    console.error('Falha ao gerar PDF do CACL', error)
    toast.add({ title: 'Não foi possível gerar o PDF do CACL.', color: 'error' })
  } finally {
    exportandoPdf.value = false
  }
}

function n(v: number | null | undefined) {
  return v == null ? '—' : Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 4 })
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-3xl">
    <div class="flex flex-wrap items-center justify-between gap-3 print:hidden">
      <div>
        <h1 class="text-2xl font-semibold">
          CACL #{{ data?.cacl.numero_controle ?? '…' }}
        </h1>
        <p class="text-sm text-muted mt-1">
          Consulte, imprima ou baixe o PDF deste CACL.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/operacao/cacl"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-printer"
          @click="imprimir"
        >
          Imprimir
        </UButton>
        <UButton
          icon="i-lucide-file-down"
          color="neutral"
          variant="outline"
          :loading="exportandoPdf"
          :disabled="!data?.cacl"
          @click="baixarPdf"
        >
          Baixar PDF
        </UButton>
      </div>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>

    <UCard
      v-else-if="data?.cacl"
      class="print:shadow-none print:border"
    >
      <div class="flex flex-wrap justify-between gap-3 mb-6 border-b border-default pb-4">
        <div>
          <p class="text-xs text-muted uppercase tracking-wide">
            Controle de estoque — CACL
          </p>
          <p class="text-xl font-semibold">
            Nº {{ data.cacl.numero_controle }}
          </p>
        </div>
        <UBadge
          :color="colorStatusCacl(data.cacl.status)"
          variant="subtle"
        >
          {{ labelStatusCacl(data.cacl.status) }}
        </UBadge>
      </div>

      <div class="grid gap-3 sm:grid-cols-2 text-sm mb-6">
        <div>
          <span class="text-muted">Fechamento:</span>
          {{ dataBr(data.cacl.data) }}
        </div>
        <div>
          <span class="text-muted">Abertura seguinte:</span>
          {{ dataBr(data.cacl.data_abertura) }}
        </div>
        <div>
          <span class="text-muted">Tipo:</span>
          {{ data.cacl.tipo }}
        </div>
        <div>
          <span class="text-muted">Terminal:</span>
          {{ nomeTerminal(data.cacl.terminal_id) }}
        </div>
        <div>
          <span class="text-muted">Tanque:</span>
          {{ nomeTanque(data.cacl.tanque_id) }}
        </div>
        <div class="sm:col-span-2">
          <span class="text-muted">Produto:</span>
          {{ nomeProduto(data.cacl.produto_id) }}
        </div>
      </div>

      <div class="grid gap-4 sm:grid-cols-2 mb-6">
        <div class="rounded-lg border border-default p-4">
          <h2 class="font-semibold text-sm mb-3">
            {{ data.cacl.data_abertura ? `Abertura de ${dataBr(data.cacl.data)}` : 'Medição inicial (legado)' }}
          </h2>
          <dl class="text-sm space-y-1.5">
            <div class="flex justify-between">
              <dt class="text-muted">
                Horário
              </dt>
              <dd>{{ data.cacl.horario_inicial?.slice(0, 5) || '—' }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Altura (cm)
              </dt>
              <dd>{{ n(data.cacl.altura_total_cm_inicial) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Vol. amb.
              </dt>
              <dd>{{ litros(data.cacl.volume_ambiente_inicial) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Vol. 20°C
              </dt>
              <dd>{{ litros(data.cacl.volume_20_inicial) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Dens. obs.
              </dt>
              <dd>{{ n(data.cacl.densidade_observada_inicial) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Dens. 20
              </dt>
              <dd>{{ n(data.cacl.densidade_20_inicial) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                FCV
              </dt>
              <dd>{{ n(data.cacl.fator_correcao_inicial) }}</dd>
            </div>
          </dl>
        </div>
        <div class="rounded-lg border border-default p-4">
          <h2 class="font-semibold text-sm mb-3">
            {{ data.cacl.data_abertura ? `Fechamento de ${dataBr(data.cacl.data)} · referência para ${dataBr(data.cacl.data_abertura)}` : 'Medição final (legado)' }}
          </h2>
          <dl class="text-sm space-y-1.5">
            <div class="flex justify-between">
              <dt class="text-muted">
                Horário
              </dt>
              <dd>{{ data.cacl.horario_final?.slice(0, 5) || '—' }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Altura (cm)
              </dt>
              <dd>{{ n(data.cacl.altura_total_cm_final) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Vol. amb.
              </dt>
              <dd>{{ litros(data.cacl.volume_ambiente_final) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Vol. 20°C
              </dt>
              <dd>{{ litros(data.cacl.volume_20_final) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Dens. obs.
              </dt>
              <dd>{{ n(data.cacl.densidade_observada_final) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                Dens. 20
              </dt>
              <dd>{{ n(data.cacl.densidade_20_final) }}</dd>
            </div>
            <div class="flex justify-between">
              <dt class="text-muted">
                FCV
              </dt>
              <dd>{{ n(data.cacl.fator_correcao_final) }}</dd>
            </div>
          </dl>
        </div>
      </div>

      <div class="rounded-lg border border-default p-4 grid gap-2 sm:grid-cols-3 text-sm">
        <div>
          <p class="text-xs text-muted">
            {{ data.cacl.data_abertura ? 'Sobra/perda do dia a 20°C' : 'Sobra/perda (cálculo legado)' }}
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(data.cacl.sobra_perda) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Resultado do dia a 20°C
          </p>
          <p class="font-semibold tabular-nums">
            {{ !data.cacl.data_abertura ? '—' : data.cacl.resultado_dia_20 == null ? 'Sem abertura anterior' : litros(data.cacl.resultado_dia_20) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Movimentações do dia (entrada / saída)
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(data.cacl.total_entradas) }} / {{ litros(data.cacl.total_saidas) }} L
          </p>
        </div>
      </div>

      <p
        v-if="data.cacl.observacoes"
        class="text-sm mt-4 text-muted"
      >
        Obs.: {{ data.cacl.observacoes }}
      </p>
    </UCard>
  </div>
</template>
