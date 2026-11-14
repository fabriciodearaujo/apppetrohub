<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { colorStatusCacl, labelStatusCacl } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()

type Cacl = Database['public']['Tables']['cacl']['Row']

const dataFiltro = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)

const { data: terminais } = await useAsyncData('aloc-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: tanques } = await useAsyncData('aloc-tanques', async () => {
  const { data, error } = await client
    .from('tanques')
    .select('id, referencia, produto_id, terminal_id, capacidade')
    .eq('status', 'Em operação')
    .order('referencia')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('aloc-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo')
  if (error) throw error
  return data
})

const { data: cacls, pending } = await useAsyncData(
  'alocacao-cacl',
  async () => {
    let q = client
      .from('cacl')
      .select('*')
      .eq('data', dataFiltro.value)
      .neq('status', 'cancelado')
      .order('numero_controle', { ascending: false })
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Cacl[]
  },
  { watch: [dataFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))

const cards = computed(() => {
  const list = (tanques.value ?? []).filter(t => !terminalId.value || t.terminal_id === terminalId.value)
  return list.map((t) => {
    const cacl = (cacls.value ?? []).find(c => c.tanque_id === t.id)
    const prod = produtos.value?.find(p => p.id === t.produto_id)
    return {
      tanque: t,
      produto: prod?.nome_dois || prod?.nome || '—',
      cacl
    }
  })
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Alocação
        </h1>
        <p class="text-sm text-muted mt-1">
          Tanques do dia e CACL associado.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/operacao/cacl"
          variant="soft"
          icon="i-lucide-history"
        >
          CACLs
        </UButton>
        <UButton
          to="/sessoes/operacao"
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
      v-else
      class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3"
    >
      <UCard
        v-for="c in cards"
        :key="c.tanque.id"
      >
        <div class="flex items-start justify-between gap-2 mb-2">
          <div>
            <p class="font-semibold">
              {{ c.tanque.referencia }}
            </p>
            <p class="text-xs text-muted">
              {{ c.produto }}
            </p>
          </div>
          <UBadge
            v-if="c.cacl"
            :color="colorStatusCacl(c.cacl.status)"
            variant="subtle"
          >
            {{ labelStatusCacl(c.cacl.status) }}
          </UBadge>
          <UBadge
            v-else
            color="neutral"
            variant="subtle"
          >
            Sem CACL
          </UBadge>
        </div>
        <p class="text-xs text-muted mb-1">
          Capacidade: {{ litros(c.tanque.capacidade) }} L
        </p>
        <template v-if="c.cacl">
          <p class="text-sm tabular-nums">
            Sobra/perda {{ c.cacl.data_abertura ? 'da virada' : '(legado)' }} a 20°C:
            <span class="font-medium">{{ c.cacl.status === 'emitido' ? litros(c.cacl.sobra_perda) : '—' }}</span>
          </p>
          <p class="text-xs text-muted">
            CACL #{{ c.cacl.numero_controle }} · {{ c.cacl.tipo }}
          </p>
        </template>
      </UCard>
    </div>
  </div>
</template>
