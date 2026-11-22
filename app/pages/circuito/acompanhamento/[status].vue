<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { useDataCircuito } from '~/composables/useDataCircuito'
import {
  colorStatusCircuito,
  labelStatusCircuito,
  ordemDisponivelNoCircuito,
  statusOrdemCircuito,
  STATUS_CIRCUITO
} from '~/utils/circuito'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const baseId: string = auth.usuario?.terminalId ?? ''
if (!baseId) throw createError({ statusCode: 403, statusMessage: 'Selecione uma base para acessar o circuito.' })

const status = computed(() => {
  const s = String(route.params.status || '1')
  return STATUS_CIRCUITO.some(x => x.value === s) ? s : '1'
})

const { hoje, dataFiltro } = useDataCircuito(typeof route.query.data === 'string' ? route.query.data : null)
const busca = ref('')

type OrdemRow = {
  id: string
  n_controle: number | null
  tipo: string
  data_ordem: string
  status_term_orig: string
  status_term_dest: string
  terminal_id_orig: string | null
  terminal_id_dest: string | null
  posicao_fila: string | null
  movimentacoes: {
    placa: string[] | null
    cliente: string | null
    qtd_faturada: number | null
    saida_amb: number | null
    entrada_amb: number | null
    produtos: { nome: string, nome_dois: string | null } | null
  }[] | null
}

const { data: terminais } = await useAsyncData('acomp-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').eq('id', baseId).order('nome')
  if (error) throw error
  return data
})

const { data, pending, error: erroConsulta, refresh } = await useAsyncData(
  () => `acomp-${baseId}-${status.value}-${dataFiltro.value}`,
  async () => {
    let q = client
      .from('ordens')
      .select(`
        id, n_controle, tipo, data_ordem, status_term_orig, status_term_dest,
        terminal_id_orig, terminal_id_dest, posicao_fila,
        movimentacoes (
          placa, cliente, qtd_faturada, saida_amb, entrada_amb,
          produtos ( nome, nome_dois )
        )
      `)
      .eq('data_ordem', dataFiltro.value)
      .order('posicao_fila', { ascending: true, nullsFirst: false })
      .order('created_at', { ascending: true })

    q = q.or(
      `terminal_id.eq.${baseId},terminal_id_orig.eq.${baseId},terminal_id_dest.eq.${baseId}`
    )

    const { data, error } = await q
    if (error) throw error
    return ((data || []) as unknown as OrdemRow[])
      .filter(ordem => ordemDisponivelNoCircuito(ordem, hoje.value, dataFiltro.value))
      .filter(ordem => String(statusOrdemCircuito(ordem) || '1') === status.value)
  },
  { watch: [status, dataFiltro, hoje] }
)

const terminalNome = computed(() => (terminais.value ?? []).find(t => t.id === baseId)?.nome ?? 'Base ativa')
const titulo = computed(() => labelStatusCircuito(status.value))

const filtradas = computed(() => {
  const t = busca.value.trim().toLowerCase()
  if (!t) return data.value ?? []
  return (data.value ?? []).filter((o) => {
    const movs = o.movimentacoes || []
    const placa = movs.flatMap(m => m.placa || []).join(' ').toLowerCase()
    const prod = (movs[0]?.produtos?.nome_dois || movs[0]?.produtos?.nome || '').toLowerCase()
    return String(o.n_controle).includes(t) || placa.includes(t) || prod.includes(t)
  })
})

function volume(o: OrdemRow) {
  return (o.movimentacoes || []).reduce(
    (s, m) => s + Number(m.qtd_faturada ?? m.saida_amb ?? m.entrada_amb ?? 0),
    0
  )
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          {{ titulo }}
        </h1>
        <p class="text-sm text-muted mt-1">
          Acompanhamento do estágio no circuito.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/circuito/radar"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Radar
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-refresh-cw"
          :loading="pending"
          @click="refresh()"
        >
          Atualizar
        </UButton>
      </div>
    </div>

    <div class="flex flex-wrap gap-2">
      <UButton
        v-for="s in STATUS_CIRCUITO"
        :key="s.value"
        size="sm"
        :variant="status === s.value ? 'solid' : 'soft'"
        :color="status === s.value ? s.color : 'neutral'"
        :to="`/circuito/acompanhamento/${s.value}?data=${dataFiltro}`"
      >
        {{ s.label }}
      </UButton>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-3">
        <UFormField label="Data">
          <UInput
            v-model="dataFiltro"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Base ativa">
          <UInput
            :model-value="terminalNome"
            disabled
            class="w-full"
          />
        </UFormField>
        <UFormField label="Busca">
          <UInput
            v-model="busca"
            placeholder="Placa, nº, produto…"
            icon="i-lucide-search"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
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
        v-else-if="!filtradas.length"
        class="text-sm text-muted"
      >
        Nenhuma ordem neste estágio.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Nº
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Volume
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="o in filtradas"
              :key="o.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ o.n_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ o.tipo }}
              </td>
              <td class="py-2.5 pr-3">
                {{ [...new Set((o.movimentacoes || []).flatMap(m => m.placa || []))].join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ o.movimentacoes?.[0]?.produtos?.nome_dois || o.movimentacoes?.[0]?.produtos?.nome || '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(volume(o)) }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  :color="colorStatusCircuito(statusOrdemCircuito(o))"
                  variant="subtle"
                >
                  {{ labelStatusCircuito(statusOrdemCircuito(o)) }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  :to="`/circuito/ordem/${o.id}`"
                >
                  Abrir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>
  </div>
</template>
