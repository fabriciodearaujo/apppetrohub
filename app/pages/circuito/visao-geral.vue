<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { useDataCircuito } from '~/composables/useDataCircuito'
import {
  STATUS_CIRCUITO,
  labelStatusCircuito,
  ordemEhEntrada,
  ordemDisponivelNoCircuito,
  statusOrdemCircuito
} from '~/utils/circuito'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const { retorno, notificar, limparRetorno } = useRetornoAcao()
const route = useRoute()

type MovJoin = {
  id: string
  placa: string[] | null
  cliente: string | null
  qtd_faturada: number | null
  saida_amb: number | null
  entrada_amb: number | null
  tipo_op: string
  aditivado: boolean
  produto_id: string | null
  tipo_mov: string | null
  tipo_mov_orig: string | null
  tipo_mov_dest: string | null
  status_circuito_orig: string | null
  status_circuito_dest: string | null
  produtos: { nome: string, nome_dois: string | null } | null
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
  ordens_analises: Array<{
    movimentacao_id: string | null
    produto_id: string | null
    tipo_analise: string
    status: string
    tanque_id: string | null
  }> | null
}

const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const dataRetorno = typeof route.query.data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(route.query.data)
  ? route.query.data
  : null
const { hoje, dataFiltro } = useDataCircuito(dataRetorno)
const busca = ref('')
const avancando = ref<string | null>(null)
const selecionadas = ref<string[]>([])
const processandoLote = ref(false)

const { data: terminais } = await useAsyncData('circ-vg-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, error: erroConsulta, refresh } = await useAsyncData(
  'circuito-visao-geral',
  async () => {
    let q = client
      .from('ordens')
      .select(`
        id, n_controle, tipo, data_ordem, status_term_orig, status_term_dest,
        posicao_fila, terminal_id, terminal_id_orig, terminal_id_dest, empresa_id,
        movimentacoes (
          id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op, produto_id, aditivado,
          tipo_mov, tipo_mov_orig, tipo_mov_dest, status_circuito_orig, status_circuito_dest,
          produtos ( nome, nome_dois )
        ),
        ordens_analises ( movimentacao_id, produto_id, tipo_analise, status, tanque_id )
      `)
      .eq('data_ordem', dataFiltro.value)
      .order('posicao_fila', { ascending: true, nullsFirst: false })
      .order('created_at', { ascending: true })

    if (terminalId.value) {
      q = q.or(
        `terminal_id.eq.${terminalId.value},terminal_id_orig.eq.${terminalId.value},terminal_id_dest.eq.${terminalId.value}`
      )
    }

    const { data, error } = await q
    if (error) throw error
    return ((data || []) as unknown as OrdemRow[]).filter(ordem => ordemDisponivelNoCircuito(ordem, hoje.value, dataFiltro.value))
  },
  { watch: [terminalId, dataFiltro, hoje] }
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
    ordens: filtradas.value.filter(o => String(statusOrdemCircuito(o) || '1') === s.value)
  }))
)

const ordensSelecionadas = computed(() => {
  const ids = new Set(selecionadas.value)
  return (data.value ?? []).filter(ordem => ids.has(ordem.id))
})

const vendasSelecionadas = computed(() =>
  ordensSelecionadas.value.filter(ordem => ordem.tipo === 'venda' && statusOrdemCircuito(ordem) === '3')
)

function conferirCertificadosVendas() {
  if (!vendasSelecionadas.value.length) return
  if (vendasSelecionadas.value.length > 50) {
    notificar({ title: 'Selecione até 50 vendas por vez para emitir certificados.', color: 'warning' })
    return
  }
  return navigateTo({
    path: '/operacao/certificados/em-lote',
    query: {
      ordens: vendasSelecionadas.value.map(ordem => ordem.id).join(','),
      data: dataFiltro.value,
      terminal: terminalId.value
    }
  })
}

const selecionaveisVisiveis = computed(() =>
  filtradas.value.filter(ordem => Number(statusOrdemCircuito(ordem) || '1') < 4)
)

const todasVisiveisSelecionadas = computed(() =>
  Boolean(selecionaveisVisiveis.value.length)
  && selecionaveisVisiveis.value.every(ordem => selecionadas.value.includes(ordem.id))
)

const podeVoltarSelecionadas = computed(() =>
  Boolean(ordensSelecionadas.value.length)
  && ordensSelecionadas.value.every((ordem) => {
    const status = statusOrdemCircuito(ordem)
    return status === '2' || status === '3'
  })
)

function alterarSelecao(id: string, selecionada: unknown) {
  const ids = new Set(selecionadas.value)
  if (selecionada === true) ids.add(id)
  else ids.delete(id)
  selecionadas.value = [...ids]
}

function alternarTodasVisiveis() {
  const ids = new Set(selecionadas.value)
  if (todasVisiveisSelecionadas.value) {
    for (const ordem of selecionaveisVisiveis.value) ids.delete(ordem.id)
  } else {
    for (const ordem of selecionaveisVisiveis.value) ids.add(ordem.id)
  }
  selecionadas.value = [...ids]
}

async function atualizarSelecionadas(acao: 'avancar' | 'programado') {
  if (processandoLote.value || avancando.value || pending.value || erroConsulta.value) return
  limparRetorno()
  if (!selecionadas.value.length) return
  processandoLote.value = true
  try {
    const ids = [...selecionadas.value]
    const { data: total, error } = await client.rpc('atualizar_status_ordens_circuito', {
      p_ordem_ids: ids,
      p_acao: acao
    })
    if (error) throw error
    notificar({
      title: acao === 'avancar'
        ? `${total ?? ids.length} ordens avançadas`
        : `${total ?? ids.length} ordens voltaram para Programado`,
      color: 'success'
    })
    selecionadas.value = []
    await refresh()
  } catch (e) {
    notificar({
      title: e instanceof Error ? e.message : 'Não foi possível atualizar as ordens selecionadas.',
      color: 'error'
    })
  } finally {
    processandoLote.value = false
  }
}

async function avancar(o: OrdemRow) {
  if (processandoLote.value || avancando.value || pending.value || erroConsulta.value) return
  limparRetorno()
  const atual = Number(statusOrdemCircuito(o) || '1')
  if (atual >= 4) return
  const proximo = String(atual + 1)
  if (proximo === '4') {
    const entrada = ordemEhEntrada(o)
    const movimentos = (o.movimentacoes ?? []).filter(movimento => entrada
      ? (movimento.tipo_mov === 'entrada' || movimento.tipo_mov_dest === 'entrada')
      : (movimento.tipo_mov === 'saida' || movimento.tipo_mov_orig === 'saida')
    )
    const analises = (o.ordens_analises ?? []).filter(analise =>
      analise.tipo_analise === (entrada ? 'destino' : 'origem')
      && analise.status !== 'cancelada'
      && analise.tanque_id
    )
    const pendentes = movimentos.filter(movimento => !analises.some(analise =>
      analise.movimentacao_id === movimento.id
      || (movimento.produto_id != null && analise.produto_id === movimento.produto_id)
    ))
    if (pendentes.length) {
      notificar({
        title: o.tipo === 'outro'
          ? 'Emita a análise da transferência e registre o tanque antes de liberar a ordem.'
          : `Emita o certificado e registre o tanque de ${entrada ? 'destino' : 'origem'} antes de liberar a ${entrada ? 'compra' : 'venda'}.`,
        color: 'warning'
      })
      return
    }
  }
  avancando.value = o.id
  try {
    const { error } = await client.rpc('atualizar_status_ordem_circuito', {
      p_ordem_id: o.id,
      p_novo_status: proximo
    })
    if (error) throw error

    notificar({
      title: `#${o.n_controle ?? ''} → ${labelStatusCircuito(proximo)}`,
      color: 'success'
    })
    await refresh()
  } catch (e) {
    notificar({ title: e instanceof Error ? e.message : 'Erro ao avançar', color: 'error' })
  } finally {
    avancando.value = null
  }
}

async function voltarFila(o: OrdemRow) {
  if (processandoLote.value || avancando.value || pending.value || erroConsulta.value) return
  limparRetorno()
  const status = statusOrdemCircuito(o)
  if (status !== '2' && status !== '3') return
  avancando.value = o.id
  try {
    const { error } = await client.rpc('atualizar_status_ordem_circuito', {
      p_ordem_id: o.id,
      p_novo_status: '1'
    })
    if (error) throw error
    notificar({ title: `Ordem #${o.n_controle ?? ''} voltou para Programado.`, color: 'success' })
    await refresh()
  } catch (e) {
    notificar({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    avancando.value = null
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div
      v-if="retorno"
      :role="retorno.erro ? 'alert' : 'status'"
      class="rounded-lg border p-3 text-sm"
      :class="retorno.erro ? 'border-error/40 bg-error/5' : 'border-success/40 bg-success/5'"
    >
      <p class="font-medium">
        {{ retorno.titulo }}
      </p>
      <p
        v-if="retorno.descricao"
        class="mt-1"
      >
        {{ retorno.descricao }}
      </p>
      <p
        v-if="retorno.erro"
        class="mt-1 text-muted"
      >
        Confira a pendência indicada. Se houve falha de conexão, atualize os dados antes de repetir a ação.
      </p>
    </div>
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Visão geral
        </h1>
        <p class="text-sm text-muted mt-1">
          Ordens por etapa, data e terminal.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/circuito"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"

          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Voltar
        </UButton>
        <UButton
          :to="{ path: '/operacao/certificados/em-lote', query: { data: dataFiltro, terminal: terminalId } }"
          variant="soft"
          icon="i-lucide-files"

          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Emitir certificados em lote
        </UButton>
        <UButton
          to="/circuito/criar-ordem"
          icon="i-lucide-plus"

          class="max-sm:min-h-11 max-sm:justify-center"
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
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
          />
        </UFormField>
        <UFormField label="Busca">
          <UInput
            v-model="busca"
            placeholder="Placa, produto, nº…"
            icon="i-lucide-search"
            class="w-full"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex flex-wrap items-center gap-2">
          <UButton
            size="sm"
            variant="soft"
            color="neutral"
            icon="i-lucide-list-checks"
            :disabled="!selecionaveisVisiveis.length || processandoLote"
            class="max-sm:min-h-11 max-sm:justify-center"

            @click="alternarTodasVisiveis"
          >
            {{ todasVisiveisSelecionadas ? 'Desmarcar visíveis' : 'Selecionar visíveis' }}
          </UButton>
          <UBadge
            color="primary"
            variant="subtle"
          >
            {{ selecionadas.length }} selecionada{{ selecionadas.length === 1 ? '' : 's' }}
          </UBadge>
          <UButton
            v-if="selecionadas.length"
            size="sm"
            variant="ghost"
            color="neutral"
            :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
            class="max-sm:min-h-11 max-sm:justify-center"

            @click="selecionadas = []"
          >
            Limpar
          </UButton>
        </div>
        <div class="flex w-full flex-col gap-2 sm:w-auto sm:flex-row sm:flex-wrap">
          <UButton
            v-if="vendasSelecionadas.length"
            size="sm"
            variant="soft"
            icon="i-lucide-files"
            :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
            class="max-sm:min-h-11 max-sm:justify-center"

            @click="conferirCertificadosVendas"
          >
            Emitir certificados selecionados ({{ vendasSelecionadas.length }})
          </UButton>
          <UButton
            v-if="podeVoltarSelecionadas"
            size="sm"
            variant="soft"
            color="neutral"
            icon="i-lucide-undo-2"
            :loading="processandoLote"
            :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
            class="max-sm:min-h-11 max-sm:justify-center"

            @click="atualizarSelecionadas('programado')"
          >
            Voltar para Programado
          </UButton>
          <UButton
            size="sm"
            icon="i-lucide-chevrons-right"
            :disabled="!selecionadas.length || processandoLote || !!avancando || pending || !!erroConsulta"
            :loading="processandoLote"
            class="max-sm:min-h-11 max-sm:justify-center"

            @click="atualizarSelecionadas('avancar')"
          >
            Avançar selecionadas
          </UButton>
        </div>
      </div>
    </UCard>

    <p
      v-if="processandoLote || avancando"
      role="status"
      aria-live="polite"
      class="text-sm text-muted"
    >
      {{ processandoLote ? 'Atualizando as ordens selecionadas…' : 'Atualizando a ordem…' }} Aguarde a confirmação.
    </p>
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
        class="max-sm:min-h-11 max-sm:justify-center"

        @click="refresh()"
      >
        Tentar novamente
      </UButton>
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
            <div class="flex items-center gap-2">
              <UCheckbox
                v-if="Number(statusOrdemCircuito(o) || '1') < 4"
                :model-value="selecionadas.includes(o.id)"
                :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
                :aria-label="`Selecionar ordem #${o.n_controle ?? ''}`"
                @update:model-value="alterarSelecao(o.id, $event)"
              />
              <NuxtLink
                :to="`/circuito/ordem/${o.id}`"
                class="text-sm font-semibold hover:text-primary"
              >
                #{{ o.n_controle ?? '—' }}
              </NuxtLink>
            </div>
            <span class="text-[11px] text-muted uppercase">
              {{ o.tipo }}
            </span>
          </div>
          <div class="break-words text-sm font-medium">
            {{ textoOrdem(o).placas }}
          </div>
          <div class="text-xs text-muted">
            {{ textoOrdem(o).prod }}
            <span v-if="textoOrdem(o).cli"> · {{ textoOrdem(o).cli }}</span>
            <span v-if="o.movimentacoes?.some(m => m.aditivado)"> · Aditivado</span>
          </div>
          <div class="text-xs tabular-nums">
            {{ litros(volumeOrdem(o)) }} L
          </div>
          <div class="mt-1 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
            <UButton
              size="xs"
              variant="soft"
              color="neutral"
              :to="`/circuito/ordem/${o.id}`"

              class="max-sm:min-h-11 max-sm:justify-center"
            >
              Detalhe
            </UButton>
            <UButton
              v-if="Number(statusOrdemCircuito(o) || '1') < 4"
              size="xs"
              :loading="avancando === o.id"
              :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
              class="max-sm:min-h-11 max-sm:justify-center"

              @click="avancar(o)"
            >
              {{ Number(statusOrdemCircuito(o) || '1') === 3 ? 'Liberar' : 'Avançar' }}
            </UButton>
            <UButton
              v-if="statusOrdemCircuito(o) === '2' || statusOrdemCircuito(o) === '3'"
              size="xs"
              variant="ghost"
              color="neutral"
              :disabled="processandoLote || !!avancando || pending || !!erroConsulta"
              class="max-sm:min-h-11 max-sm:justify-center"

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
