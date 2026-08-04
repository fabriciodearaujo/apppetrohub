<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()

type Row = {
  id: string
  data_mov: string
  cliente: string | null
  saida_amb: number | null
  entrada_amb: number | null
  produto_id: string | null
  terminal_orig_id: string | null
  empresa_id: string | null
  produtos: { nome: string; nome_dois: string | null } | null
}

const dataIni = ref(new Date().toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const fator = 0.0001 // 1 L aditivo por 10.000 L (legado)

const { data: terminais } = await useAsyncData('adit-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome').order('nome')
  if (error) throw error
  return data
})

const { data: aditivos } = await useAsyncData('adit-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois')
    .eq('aditivo', true)
    .eq('ativo', true)
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'operacao-aditivo',
  async () => {
    const ids = (aditivos.value ?? []).map(p => p.id)
    if (!ids.length) return [] as Row[]

    let q = client
      .from('movimentacoes')
      .select('id, data_mov, cliente, saida_amb, entrada_amb, produto_id, terminal_orig_id, empresa_id, produtos ( nome, nome_dois )')
      .in('produto_id', ids)
      .gte('data_mov', `${dataIni.value}T00:00:00`)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: false })
      .limit(300)

    if (terminalId.value) q = q.eq('terminal_orig_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return (data || []) as unknown as Row[]
  },
  { watch: [dataIni, dataFim, terminalId, aditivos] }
)

const terminalItems = computed(() => (terminais.value ?? []).map(t => ({ label: t.nome, value: t.id })))

const enriquecidas = computed(() =>
  (data.value ?? []).map((r) => {
    const base = Number(r.saida_amb || r.entrada_amb || 0)
    return { ...r, aditivoCalc: base * fator }
  })
)

const totalAditivo = computed(() =>
  enriquecidas.value.reduce((s, r) => s + r.aditivoCalc, 0)
)

</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Controle de aditivo
        </h1>
        <p class="text-sm text-muted mt-1">
          Movimentações de produtos marcados como aditivo (fator {{ fator }}).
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

    <UCard v-if="!aditivos?.length">
      <p class="text-sm text-muted mb-3">
        Nenhum produto com flag <code>aditivo</code>. No SQL:
      </p>
      <pre class="text-xs bg-elevated p-3 rounded-lg overflow-x-auto">update public.produtos set aditivo = true where codigo = 'ADT';</pre>
    </UCard>

    <template v-else>
      <UCard>
        <div class="grid gap-3 md:grid-cols-3">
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
          <UFormField label="Terminal origem">
            <USelect
              v-model="terminalId"
              :items="terminalItems"
              placeholder="Todos"
              class="w-full"
            />
          </UFormField>
        </div>
      </UCard>

      <UCard>
        <div class="flex justify-between text-sm mb-3">
          <span class="text-muted">{{ enriquecidas.length }} registros</span>
          <span class="font-medium tabular-nums">Total aditivo: {{ litros(totalAditivo) }} L</span>
        </div>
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
                  Data
                </th>
                <th class="py-2 pr-3 font-medium">
                  Produto
                </th>
                <th class="py-2 pr-3 font-medium">
                  Cliente
                </th>
                <th class="py-2 pr-3 font-medium text-right">
                  Volume base
                </th>
                <th class="py-2 font-medium text-right">
                  Aditivo
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="r in enriquecidas"
                :key="r.id"
                class="border-b border-default/60"
              >
                <td class="py-2.5 pr-3">
                  {{ new Date(r.data_mov).toLocaleString('pt-BR') }}
                </td>
                <td class="py-2.5 pr-3">
                  {{ r.produtos?.nome_dois || r.produtos?.nome || '—' }}
                </td>
                <td class="py-2.5 pr-3">
                  {{ r.cliente || '—' }}
                </td>
                <td class="py-2.5 pr-3 text-right tabular-nums">
                  {{ litros(r.saida_amb ?? r.entrada_amb ?? 0) }}
                </td>
                <td class="py-2.5 text-right tabular-nums font-medium">
                  {{ r.aditivoCalc.toLocaleString('pt-BR', { maximumFractionDigits: 4 }) }}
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
            @click="refresh()"
          >
            Atualizar
          </UButton>
        </div>
      </UCard>
    </template>
  </div>
</template>
