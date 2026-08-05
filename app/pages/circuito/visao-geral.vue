<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { STATUS_CIRCUITO, labelStatusCircuito } from '~/utils/circuito'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type MovJoin = {
  id: string
  placa: string[] | null
  cliente: string | null
  qtd_faturada: number | null
  saida_amb: number | null
  entrada_amb: number | null
  tipo_op: string
  status_circuito_orig: string | null
  produtos: { nome: string; nome_dois: string | null } | null
}

type OrdemRow = {
  id: string
  n_controle: number | null
  tipo: string
  data_ordem: string
  status_term_orig: string
  status_term_dest: string
  posicao_fila: string | null
  terminal_id: string | null
  terminal_id_orig: string | null
  terminal_id_dest: string | null
  empresa_id: string | null
  movimentacoes: MovJoin[] | null
}

const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const dataFiltro = ref(new Date().toISOString().slice(0, 10))
const busca = ref('')
const avancando = ref<string | null>(null)

const { data: terminais } = await useAsyncData('circ-vg-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'circuito-visao-geral',
  async () => {
    let q = client
      .from('ordens')
      .select(`
        id, n_controle, tipo, data_ordem, status_term_orig, status_term_dest,
        posicao_fila, terminal_id, terminal_id_orig, terminal_id_dest, empresa_id,
        movimentacoes (
          id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op,
          status_circuito_orig, produtos ( nome, nome_dois )
        )
      `)
      .eq('data_ordem', dataFiltro.value)
      .neq('status_term_orig', '4')
      .order('posicao_fila', { ascending: true, nullsFirst: false })
      .order('created_at', { ascending: true })

    if (terminalId.value) {
      q = q.or(
        `terminal_id.eq.${terminalId.value},terminal_id_orig.eq.${terminalId.value},terminal_id_dest.eq.${terminalId.value}`
      )
    }

    const { data, error } = await q
    if (error) throw error

    // também incluir liberados do dia (coluna 4)
    let qLib = client
      .from('ordens')
      .select(`
        id, n_controle, tipo, data_ordem, status_term_orig, status_term_dest,
        posicao_fila, terminal_id, terminal_id_orig, terminal_id_dest, empresa_id,
        movimentacoes (
          id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op,
          status_circuito_orig, produtos ( nome, nome_dois )
        )
      `)
      .eq('data_ordem', dataFiltro.value)
      .eq('status_term_orig', '4')
      .order('created_at', { ascending: false })
      .limit(40)

    if (terminalId.value) {
      qLib = qLib.or(
        `terminal_id.eq.${terminalId.value},terminal_id_orig.eq.${terminalId.value},terminal_id_dest.eq.${terminalId.value}`
      )
    }

    const lib = await qLib
    if (lib.error) throw lib.error

    const map = new Map<string, OrdemRow>()
    for (const o of [...(data || []), ...(lib.data || [])]) {
      map.set(o.id, o as unknown as OrdemRow)
    }
    return [...map.values()]
  },
  { watch: [terminalId, dataFiltro] }
)

const terminalItems = computed(() =>
  (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id }))
)

function textoOrdem(o: OrdemRow) {
  const movs = o.movimentacoes || []
  const placas = [...new Set(movs.flatMap(m => m.placa || []))].join(' / ')
  const prod = movs[0]?.produtos?.nome_dois || movs[0]?.produtos?.nome || o.tipo
  const cli = movs[0]?.cliente || ''
  return { placas: placas || '—', prod, cli }
}

function volumeOrdem(o: OrdemRow) {
  return (o.movimentacoes || []).reduce(
    (acc, m) => acc + Number(m.qtd_faturada ?? m.saida_amb ?? m.entrada_amb ?? 0),
    0
  )
}

const filtradas = computed(() => {
  const t = busca.value.trim().toLowerCase()
  const list = data.value ?? []
  if (!t) return list
  return list.filter((o) => {
    const info = textoOrdem(o)
    return (
      String(o.n_controle ?? '').includes(t)
      || info.placas.toLowerCase().includes(t)
      || info.prod.toLowerCase().includes(t)
      || info.cli.toLowerCase().includes(t)
    )
  })
})

const colunas = computed(() =>
  STATUS_CIRCUITO.map(s => ({
    ...s,
    ordens: filtradas.value.filter(o => String(o.status_term_orig) === s.value)
  }))
)

async function avancar(o: OrdemRow) {
  const atual = Number(o.status_term_orig || '1')
  if (atual >= 4) return
  const proximo = String(atual + 1)
  avancando.value = o.id
  try {
    const patch: Database['public']['Tables']['ordens']['Update'] = {
      status_term_orig: proximo
    }
    if (proximo === '2') {
      patch.posicao_fila = new Date().toISOString()
    } else if (proximo === '3' || proximo === '4') {
      patch.posicao_fila = null
    }

    const { error } = await client.from('ordens').update(patch).eq('id', o.id)
    if (error) throw error

    const { error: movError } = await client
      .from('movimentacoes')
      .update({ status_circuito_orig: proximo })
      .eq('ordem_id', o.id)
    if (movError) throw movError

    toast.add({
      title: `#${o.n_controle ?? ''} → ${labelStatusCircuito(proximo)}`,
      color: 'success'
    })
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao avançar', color: 'error' })
  } finally {
    avancando.value = null
  }
}

async function voltarFila(o: OrdemRow) {
  if (o.status_term_orig !== '2' && o.status_term_orig !== '3') return
  avancando.value = o.id
  try {
    const { error } = await client
      .from('ordens')
      .update({ status_term_orig: '1', posicao_fila: null })
      .eq('id', o.id)
    if (error) throw error
    await client
      .from('movimentacoes')
      .update({ status_circuito_orig: '1' })
      .eq('ordem_id', o.id)
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    avancando.value = null
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Visão geral
        </h1>
        <p class="text-sm text-muted mt-1">
          Circuito do terminal — programado até liberado.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/circuito"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          to="/circuito/criar-ordem"
          icon="i-lucide-plus"
        >
          Criar ordem
        </UButton>
      </div>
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
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Busca">
          <UInput
            v-model="busca"
            placeholder="Placa, produto, nº…"
            icon="i-lucide-search"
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
      class="grid gap-3 lg:grid-cols-4"
    >
      <div
        v-for="col in colunas"
        :key="col.value"
        class="flex flex-col gap-2 min-h-48 rounded-xl border border-default bg-default/40 p-3"
      >
        <div class="flex items-center justify-between gap-2 mb-1">
          <h2 class="text-sm font-semibold">
            {{ col.label }}
          </h2>
          <UBadge
            :color="col.color"
            variant="subtle"
          >
            {{ col.ordens.length }}
          </UBadge>
        </div>

        <div
          v-if="!col.ordens.length"
          class="text-xs text-muted py-6 text-center"
        >
          Vazio
        </div>

        <div
          v-for="o in col.ordens"
          :key="o.id"
          class="rounded-lg border border-default bg-default p-3 flex flex-col gap-2"
        >
          <div class="flex items-start justify-between gap-2">
            <NuxtLink
              :to="`/circuito/ordem/${o.id}`"
              class="text-sm font-semibold hover:text-primary"
            >
              #{{ o.n_controle ?? '—' }}
            </NuxtLink>
            <span class="text-[11px] text-muted uppercase">
              {{ o.tipo }}
            </span>
          </div>
          <div class="text-sm font-medium">
            {{ textoOrdem(o).placas }}
          </div>
          <div class="text-xs text-muted">
            {{ textoOrdem(o).prod }}
            <span v-if="textoOrdem(o).cli"> · {{ textoOrdem(o).cli }}</span>
          </div>
          <div class="text-xs tabular-nums">
            {{ litros(volumeOrdem(o)) }} L
          </div>
          <div class="flex flex-wrap gap-1.5 mt-1">
            <UButton
              size="xs"
              variant="soft"
              color="neutral"
              :to="`/circuito/ordem/${o.id}`"
            >
              Detalhe
            </UButton>
            <UButton
              v-if="Number(o.status_term_orig) < 4"
              size="xs"
              :loading="avancando === o.id"
              @click="avancar(o)"
            >
              {{ Number(o.status_term_orig) === 3 ? 'Liberar' : 'Avançar' }}
            </UButton>
            <UButton
              v-if="o.status_term_orig === '2' || o.status_term_orig === '3'"
              size="xs"
              variant="ghost"
              color="neutral"
              :disabled="avancando === o.id"
              @click="voltarFila(o)"
            >
              Voltar
            </UButton>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>
