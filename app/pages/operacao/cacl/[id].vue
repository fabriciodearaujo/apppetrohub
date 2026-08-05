<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { colorStatusCacl, labelStatusCacl } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()

const id = computed(() => String(route.params.id))

const { data, pending } = await useAsyncData(
  () => `cacl-view-${id.value}`,
  async () => {
    const { data: cacl, error } = await client.from('cacl').select('*').eq('id', id.value).single()
    if (error) throw error

    const [{ data: tanques }, { data: produtos }, { data: terminais }] = await Promise.all([
      client.from('tanques').select('id, referencia'),
      client.from('produtos').select('id, nome, nome_dois, ativo'),
      client.from('terminais').select('id, nome, ativo')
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
          Visualização para impressão / PDF do navegador.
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
          <span class="text-muted">Data:</span>
          {{ data.cacl.data.split('-').reverse().join('/') }}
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
            Medição inicial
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
            Medição final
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
            Δ ambiente
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(data.cacl.entrada_saida_ambiente) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Δ 20°C
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(data.cacl.entrada_saida_20) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Dif. faturado
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(data.cacl.diferenca_faturado) }}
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
