<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { useDataCircuito } from '~/composables/useDataCircuito'
import { STATUS_CIRCUITO, statusOrdemCircuito, ordemDisponivelNoCircuito } from '~/utils/circuito'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()

const { hoje, dataFiltro } = useDataCircuito()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const { data: terminais } = await useAsyncData('radar-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, error: erroConsulta, refresh } = await useAsyncData(
  'circuito-radar',
  async () => {
    let q = client
      .from('ordens')
      .select('id, tipo, data_ordem, terminal_id_orig, terminal_id_dest, status_term_orig, status_term_dest')
      .eq('data_ordem', dataFiltro.value)

    if (terminalId.value) {
      q = q.or(
        `terminal_id.eq.${terminalId.value},terminal_id_orig.eq.${terminalId.value},terminal_id_dest.eq.${terminalId.value}`
      )
    }

    const { data, error } = await q
    if (error) throw error
    const counts: Record<string, number> = { 1: 0, 2: 0, 3: 0, 4: 0 }
    for (const o of data || []) {
      if (!ordemDisponivelNoCircuito(o, hoje.value, dataFiltro.value)) continue
      const s = String(statusOrdemCircuito(o) || '1')
      counts[s] = (counts[s] || 0) + 1
    }
    return counts
  },
  { watch: [dataFiltro, terminalId, hoje] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))

const cards = computed(() =>
  STATUS_CIRCUITO.map(s => ({
    ...s,
    count: data.value?.[s.value] ?? 0,
    to: `/circuito/acompanhamento/${s.value}?data=${dataFiltro.value}${terminalId.value ? `&terminal=${terminalId.value}` : ''}`
  }))
)
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Radar do circuito
        </h1>
        <p class="text-sm text-muted mt-1">
          Atalhos por estágio — programados, fila, operação e liberados.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/circuito/visao-geral"
          variant="soft"
          icon="i-lucide-layout-grid"
        >
          Kanban
        </UButton>
        <UButton
          to="/sessoes/circuito"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
        <UFormField label="Data">
          <UInput
            v-model="dataFiltro"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>
    <div
      v-else-if="erroConsulta"
      role="alert"
      class="space-y-3 rounded-lg border border-error/40 p-3"
    >
      <p class="text-sm text-error">
        Não foi possível carregar os dados do Circuito. Confira sua conexão e tente novamente.
      </p>
      <UButton
        color="neutral"
        variant="outline"
        :loading="pending"
        @click="refresh()"
      >
        Tentar novamente
      </UButton>
    </div>
    <div
      v-else
      class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4"
    >
      <NuxtLink
        v-for="c in cards"
        :key="c.value"
        :to="c.to"
        class="rounded-xl border border-default bg-default p-5 hover:border-primary/40 transition"
      >
        <div class="flex items-center justify-between mb-3">
          <UBadge
            :color="c.color"
            variant="subtle"
          >
            {{ c.label }}
          </UBadge>
          <span class="text-2xl font-semibold tabular-nums">
            {{ c.count }}
          </span>
        </div>
        <p class="text-xs text-muted">
          Abrir acompanhamento →
        </p>
      </NuxtLink>
    </div>
  </div>
</template>
