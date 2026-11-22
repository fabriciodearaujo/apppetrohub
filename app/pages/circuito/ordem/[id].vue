<script setup lang="ts">
import type { Database } from '~/types/database.types'
import {
  STATUS_CIRCUITO,
  colorStatusCircuito,
  labelStatusCircuito,
  ordemEhEntrada,
  proximoStatus,
  statusMovimentacaoCircuito,
  statusOrdemCircuito
} from '~/utils/circuito'
import { litros } from '~/utils/estoque'
import { numerosCompartimentos } from '~/utils/movimentacaoCompartimentos'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const { retorno, notificar, limparRetorno } = useRetornoAcao()

const id = computed(() => String(route.params.id))

type Ordem = Database['public']['Tables']['ordens']['Row']
type Mov = Database['public']['Tables']['movimentacoes']['Row'] & {
  produtos?: { nome: string, nome_dois: string | null } | null
}
type Nf = Database['public']['Tables']['notas_fiscais']['Row']
type Analise = Database['public']['Tables']['ordens_analises']['Row']

const avancando = ref(false)

const { data, pending, error: erroConsulta, refresh } = await useAsyncData(
  () => `circuito-ordem-${id.value}`,
  async () => {
    const { data: ordem, error } = await client.from('ordens').select('*').eq('id', id.value).single()
    if (error) throw error

    const { data: movs } = await client
      .from('movimentacoes')
      .select('*, produtos ( nome, nome_dois )')
      .eq('ordem_id', id.value)
      .order('n_compartimento', { nullsFirst: false })
      .order('created_at')

    const { data: nfs } = await client.from('notas_fiscais').select('*').eq('ordem_id', id.value)
    const { data: analises } = await client
      .from('ordens_analises')
      .select('*')
      .eq('ordem_id', id.value)
      .order('data_criacao', { ascending: false })

    const { data: terminais } = await client.from('terminais').select('id, nome, ativo')
    const { data: empresas } = await client.from('empresas').select('id, nome, nome_dois, ativo')

    return {
      ordem: ordem as Ordem,
      movs: (movs || []) as unknown as Mov[],
      nfs: (nfs || []) as Nf[],
      analises: (analises || []) as Analise[],
      terminais: terminais || [],
      empresas: empresas || []
    }
  },
  { watch: [id] }
)

function nomeTerminal(tid: string | null) {
  return data.value?.terminais.find(t => t.id === tid)?.nome || '—'
}
function nomeEmpresa(eid: string | null) {
  const e = data.value?.empresas.find(x => x.id === eid)
  return e?.nome_dois || e?.nome || '—'
}

const movimentacaoParaCertificado = computed(() => {
  const movs = data.value?.movs ?? []
  const analisadas = new Set((data.value?.analises ?? []).map(analise => analise.movimentacao_id))
  const produtosAnalisados = new Set(
    (data.value?.analises ?? []).map(analise => analise.produto_id).filter(Boolean)
  )
  return movs.find(movimentacao =>
    !analisadas.has(movimentacao.id)
    && (!movimentacao.produto_id || !produtosAnalisados.has(movimentacao.produto_id))
  )
})

const movimentacaoParaRegularizacao = computed(() => {
  const analise = (data.value?.analises ?? []).find(item =>
    item.status !== 'cancelada'
    && !item.tanque_id
  )
  if (!analise) return undefined
  return (data.value?.movs ?? []).find(movimento =>
    movimento.id === analise.movimentacao_id
    || (analise.produto_id != null && movimento.produto_id === analise.produto_id)
  )
})

const linkEmitirCertificado = computed(() => {
  const movimentacaoId = movimentacaoParaRegularizacao.value?.id
    || movimentacaoParaCertificado.value?.id
  const query = movimentacaoId ? `?movimentacao=${movimentacaoId}` : ''
  return `/operacao/certificados/ordem/${id.value}${query}`
})

const statusAtual = computed(() => data.value?.ordem
  ? statusOrdemCircuito(data.value.ordem)
  : '1'
)

async function avancar() {
  if (avancando.value || pending.value || erroConsulta.value) return
  limparRetorno()
  const o = data.value?.ordem
  if (!o) return
  const prox = proximoStatus(statusOrdemCircuito(o))
  if (!prox) return
  if (prox === '4') {
    const entrada = ordemEhEntrada(o)
    const movimentos = (data.value?.movs ?? []).filter(movimento => entrada
      ? (movimento.tipo_mov === 'entrada' || movimento.tipo_mov_dest === 'entrada')
      : (movimento.tipo_mov === 'saida' || movimento.tipo_mov_orig === 'saida')
    )
    const analises = (data.value?.analises ?? []).filter(analise =>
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
  avancando.value = true
  try {
    const { error } = await client.rpc('atualizar_status_ordem_circuito', {
      p_ordem_id: o.id,
      p_novo_status: prox
    })
    if (error) throw error
    notificar({ title: `Status → ${labelStatusCircuito(prox)}`, color: 'success' })
    await refresh()
  } catch (e) {
    notificar({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    avancando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-4xl">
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
          Ordem #{{ data?.ordem.n_controle ?? '…' }}
        </h1>
        <p class="text-sm text-muted mt-1">
          Detalhe e acompanhamento do circuito.
        </p>
      </div>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto">
        <UButton
          to="/circuito/visao-geral"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"

          class="max-sm:min-h-11 max-sm:justify-center"
        >
          Visão geral
        </UButton>
        <UButton
          v-if="data?.ordem && proximoStatus(statusAtual)"
          :loading="avancando"
          :disabled="avancando || pending || !!erroConsulta"
          icon="i-lucide-arrow-right"
          class="max-sm:min-h-11 max-sm:justify-center"

          @click="avancar"
        >
          {{ avancando ? 'Atualizando…' : 'Avançar' }}
        </UButton>
      </div>
    </div>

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

    <template v-else-if="data?.ordem">
      <PedidoConferenciaOrdem :ordem-id="data.ordem.id" />
      <div class="flex flex-wrap gap-2">
        <UBadge
          v-for="s in STATUS_CIRCUITO"
          :key="s.value"
          :color="String(statusAtual) === s.value ? s.color : 'neutral'"
          :variant="String(statusAtual) === s.value ? 'solid' : 'subtle'"
        >
          {{ s.label }}
        </UBadge>
      </div>

      <UCard>
        <div class="grid gap-3 sm:grid-cols-2 text-sm">
          <div>
            <p class="text-xs text-muted">
              Tipo
            </p>
            <p class="font-medium">
              {{ data.ordem.tipo }}
            </p>
          </div>
          <div>
            <p class="text-xs text-muted">
              Data
            </p>
            <p class="font-medium">
              {{ data.ordem.data_ordem.split('-').reverse().join('/') }}
            </p>
          </div>
          <div>
            <p class="text-xs text-muted">
              Empresa
            </p>
            <p class="font-medium">
              {{ nomeEmpresa(data.ordem.empresa_id) }}
            </p>
          </div>
          <div>
            <p class="text-xs text-muted">
              Status terminal
            </p>
            <UBadge
              :color="colorStatusCircuito(statusAtual)"
              variant="subtle"
            >
              {{ labelStatusCircuito(statusAtual) }}
            </UBadge>
          </div>
          <div>
            <p class="text-xs text-muted">
              Origem
            </p>
            <p class="font-medium">
              {{ nomeTerminal(data.ordem.terminal_id_orig) }}
            </p>
          </div>
          <div>
            <p class="text-xs text-muted">
              Destino
            </p>
            <p class="font-medium">
              {{ nomeTerminal(data.ordem.terminal_id_dest) }}
            </p>
          </div>
        </div>
      </UCard>

      <UCard>
        <h2 class="font-medium mb-3">
          Movimentações
        </h2>
        <div
          v-if="!data.movs.length"
          class="text-sm text-muted"
        >
          Nenhuma movimentação.
        </div>
        <div
          v-else
          class="overflow-x-auto"
        >
          <table class="w-full text-sm min-w-[40rem]">
            <thead>
              <tr class="border-b border-default text-left text-muted">
                <th class="py-2 pr-3 font-medium">
                  Comp.
                </th>
                <th class="py-2 pr-3 font-medium">
                  Produto
                </th>
                <th class="py-2 pr-3 font-medium">
                  Placa
                </th>
                <th class="py-2 pr-3 font-medium">
                  Cliente
                </th>
                <th class="py-2 pr-3 font-medium text-right">
                  Amb
                </th>
                <th class="py-2 pr-3 font-medium text-right">
                  20 °C
                </th>
                <th class="py-2 pr-3 font-medium">
                  Temp / dens
                </th>
                <th class="py-2 font-medium">
                  Status
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="m in data.movs"
                :key="m.id"
                class="border-b border-default/60"
              >
                <td class="py-2.5 pr-3 tabular-nums">
                  {{ numerosCompartimentos(m).join(' e ') || '—' }}
                </td>
                <td class="py-2.5 pr-3">
                  {{ m.produtos?.nome_dois || m.produtos?.nome || m.tipo_op }}
                  <UBadge
                    v-if="m.aditivado"
                    color="success"
                    variant="subtle"
                    size="xs"
                  >
                    Aditivado
                  </UBadge>
                </td>
                <td class="py-2.5 pr-3">
                  {{ (m.placa || []).join(' / ') || '—' }}
                </td>
                <td class="py-2.5 pr-3">
                  {{ m.cliente || '—' }}
                </td>
                <td class="py-2.5 pr-3 text-right tabular-nums">
                  {{ litros(m.saida_amb || m.entrada_amb || m.qtd_faturada || 0) }}
                </td>
                <td class="py-2.5 pr-3 text-right tabular-nums">
                  {{ litros(m.saida_vinte || m.entrada_vinte || 0) }}
                </td>
                <td class="py-2.5 pr-3 text-xs text-muted">
                  <template v-if="m.temperatura_declarada != null || m.densidade_observada_declarada != null">
                    {{ m.temperatura_declarada ?? '—' }} °C
                    · dens {{ m.densidade_observada_declarada ?? '—' }}
                    <span v-if="m.densidade_20_declarada != null">
                      · 20°C {{ m.densidade_20_declarada }}
                    </span>
                  </template>
                  <template v-else>
                    —
                  </template>
                </td>
                <td class="py-2.5">
                  <UBadge
                    variant="subtle"
                    :color="colorStatusCircuito(statusMovimentacaoCircuito(m, data.ordem))"
                  >
                    {{ labelStatusCircuito(statusMovimentacaoCircuito(m, data.ordem)) }}
                  </UBadge>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </UCard>

      <UCard>
        <h2 class="font-medium mb-3">
          Notas fiscais
        </h2>
        <div
          v-if="!data.nfs.length"
          class="text-sm text-muted"
        >
          Sem NF vinculada.
        </div>
        <ul
          v-else
          class="text-sm space-y-2"
        >
          <li
            v-for="n in data.nfs"
            :key="n.id"
          >
            NF {{ n.nota_fiscal || '—' }}
            · {{ n.data_emissao?.split('-').reverse().join('/') || '—' }}
            · {{ litros(n.quantidade_amb) }} L
          </li>
        </ul>
      </UCard>

      <UCard>
        <div class="mb-3 flex items-center justify-between gap-3">
          <h2 class="font-medium">
            Certificados / análises
          </h2>
          <UButton
            v-if="movimentacaoParaRegularizacao || (statusAtual === '3' && movimentacaoParaCertificado)"
            :to="linkEmitirCertificado"
            size="xs"
            icon="i-lucide-file-check"

            class="max-sm:min-h-11 max-sm:justify-center"
          >
            {{ movimentacaoParaRegularizacao ? 'Regularizar estoque' : data.ordem.tipo === 'outro' ? 'Emitir análise' : 'Emitir certificado' }}
          </UButton>
        </div>
        <div
          v-if="!data.analises.length"
          class="text-sm text-muted"
        >
          {{ data.ordem.tipo === 'outro' && statusAtual !== '3'
            ? 'A análise poderá ser emitida quando a ordem estiver Em operação.'
            : 'Nenhum certificado.' }}
        </div>
        <ul
          v-else
          class="text-sm space-y-2"
        >
          <li
            v-for="a in data.analises"
            :key="a.id"
          >
            #{{ a.numero_controle }} · {{ a.tipo_analise }} · {{ a.produto_nome || '—' }}
            · dens 20°C {{ a.densidade_20c ?? '—' }}
          </li>
        </ul>
      </UCard>
    </template>
  </div>
</template>
