<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { isAlcoolProduto, volume20FromAmb } from '~/utils/conversao'
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const route = useRoute()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()
const { lookupAlcool, lookupPetroleo } = useConversao()
const buscandoFcv = ref(false)

type Analise = Database['public']['Tables']['ordens_analises']['Row']

const dataFiltro = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  tipo_analise: 'origem',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  movimentacao_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  produto_nome: '',
  placa_cavalo: '',
  carreta1: '',
  carreta2: '',
  transportadora: '',
  motorista: '',
  notas_fiscais: '',
  temperatura_amostra: '',
  densidade_observada: '',
  temperatura_ct: '',
  densidade_20c: '',
  fator_correcao: '',
  origem_ambiente: '',
  origem_20c: '',
  destino_ambiente: '',
  destino_20c: '',
  valor_seta: ''
})

type AcaoSeta = 'retirar' | 'completar' | 'na_seta'

const volumeOrigemReferencia = computed(() => numOrNull(form.origem_ambiente))
const valorSeta = computed(() => numOrNull(form.valor_seta))
const acaoSeta = computed<AcaoSeta | null>(() => {
  if (valorSeta.value == null) return null
  if (valorSeta.value > 0) return 'retirar'
  if (valorSeta.value < 0) return 'completar'
  return 'na_seta'
})
const volumeAmbienteDescarga = computed(() => {
  if (volumeOrigemReferencia.value == null || valorSeta.value == null) return null
  return Number((volumeOrigemReferencia.value + valorSeta.value).toFixed(3))
})

function recalcularVolumeDescarga() {
  if (form.tipo_analise !== 'destino') return
  const volumeAmbiente = volumeAmbienteDescarga.value
  form.destino_ambiente = volumeAmbiente == null ? '' : String(volumeAmbiente)
  const fcv = numOrNull(form.fator_correcao)
  form.destino_20c = volumeAmbiente != null && fcv != null
    ? String(Math.round(volume20FromAmb(volumeAmbiente, fcv)))
    : ''
}

const { data: terminais } = await useAsyncData('op-cert-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('op-cert-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, tabela_alcool, ativo')
    .order('nome')
  if (error) throw error
  return data
})

async function buscarFcv() {
  const temp = numOrNull(form.temperatura_amostra) ?? numOrNull(form.temperatura_ct)
  const dens = numOrNull(form.densidade_observada)
  if (temp == null || dens == null) {
    toast.add({ title: 'Informe temperatura (amostra ou CT) e densidade observada.', color: 'warning' })
    return
  }
  const tempFcv = numOrNull(form.temperatura_ct) ?? temp
  buscandoFcv.value = true
  try {
    const prod = produtos.value?.find(x => x.id === form.produto_id)
    const r = isAlcoolProduto(prod)
      ? await lookupAlcool(temp, dens, tempFcv)
      : await lookupPetroleo(temp, dens, tempFcv)
    const densidade20Exibicao = r.dens20 >= 10 ? r.dens20 / 1000 : r.dens20
    form.densidade_20c = String(Number(densidade20Exibicao.toFixed(4)))
    form.fator_correcao = String(r.fcv)
    if (form.tipo_analise === 'destino') {
      recalcularVolumeDescarga()
    } else {
      const origAmb = numOrNull(form.origem_ambiente)
      if (origAmb != null) form.origem_20c = String(Math.round(volume20FromAmb(origAmb, r.fcv)))
    }
    toast.add({ title: `FCV ${r.fcv} · dens20 ${form.densidade_20c} (${r.fonte})`, color: 'success' })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro no lookup', color: 'error' })
  } finally {
    buscandoFcv.value = false
  }
}

const { data: movsPendentes, refresh: refreshMovs } = await useAsyncData(
  'op-cert-movs',
  async () => {
    let q = client
      .from('movimentacoes')
      .select('id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op, tipo_mov, tipo_mov_orig, tipo_mov_dest, produto_id, ordem_id, terminal_orig_id, terminal_dest_id, status_circuito_orig, status_circuito_dest, nota_fiscal, n_compartimento, motorista_id, transportadora_id')
      .or('status_circuito_orig.in.(1,2,3,4),status_circuito_dest.in.(1,2,3,4)')
      .order('data_mov', { ascending: false })
      .limit(200)

    if (terminalId.value) {
      q = q.or(`terminal_orig_id.eq.${terminalId.value},terminal_dest_id.eq.${terminalId.value}`)
    }

    const { data, error } = await q
    if (error) throw error
    return data
  },
  { watch: [terminalId] }
)

const { data, pending, refresh } = await useAsyncData(
  'operacao-certificados',
  async () => {
    const ini = `${dataFiltro.value}T00:00:00`
    const fim = `${dataFiltro.value}T23:59:59.999`
    let q = client
      .from('ordens_analises')
      .select('*')
      .gte('data_criacao', ini)
      .lte('data_criacao', fim)
      .neq('status', 'cancelada')
      .order('data_criacao', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return data as Analise[]
  },
  { watch: [dataFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
function movimentoDestino(m: NonNullable<typeof movsPendentes.value>[number]) {
  return m.tipo_mov === 'entrada'
    || (m.tipo_mov_dest === 'entrada' && m.tipo_mov_orig !== 'saida')
}
function movimentoPendente(m: NonNullable<typeof movsPendentes.value>[number]) {
  const status = movimentoDestino(m) ? m.status_circuito_dest : m.status_circuito_orig
  return ['1', '2', '3', '4'].includes(String(status))
}
const movsDisponiveis = computed(() => (movsPendentes.value ?? []).filter(movimentoPendente))
function movimentosMesmoProduto(m: NonNullable<typeof movsPendentes.value>[number]) {
  return movsDisponiveis.value.filter(item =>
    item.ordem_id === m.ordem_id
    && item.produto_id === m.produto_id
  )
}
const movItems = computed(() =>
  [...new Map(movsDisponiveis.value.map((movimento) => {
    const chave = `${movimento.ordem_id || movimento.id}:${movimento.produto_id || movimento.id}`
    return [chave, movimento] as const
  })).values()].map((m) => {
    const movimentos = movimentosMesmoProduto(m)
    const placa = (m.placa || []).join('/') || 's/ placa'
    const vol = movimentos.reduce((total, movimento) => total + Number(
      movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0
    ), 0)
    const compartimentos = movimentos
      .map(movimento => movimento.n_compartimento)
      .filter(numero => numero != null)
      .join(' e ')
    return {
      label: `Comp. ${compartimentos || '—'} · ${placa} · ${m.tipo_op} · ${litros(vol)} L`,
      value: m.id
    }
  })
)

watch(() => form.movimentacao_id, async (id) => {
  const m = movsDisponiveis.value.find(x => x.id === id)
  if (!m) {
    form.origem_ambiente = ''
    form.valor_seta = ''
    form.placa_cavalo = ''
    form.carreta1 = ''
    form.carreta2 = ''
    form.transportadora = ''
    form.motorista = ''
    return
  }
  const destino = movimentoDestino(m)
  form.tipo_analise = destino ? 'destino' : 'origem'
  form.terminal_id = (destino ? m.terminal_dest_id : m.terminal_orig_id)
    || auth.usuario?.terminalId
    || terminalId.value
    || undefined
  form.valor_seta = ''
  form.produto_id = m.produto_id || undefined
  const p = produtos.value?.find(x => x.id === m.produto_id)
  form.produto_nome = p?.nome_dois || p?.nome || ''
  form.placa_cavalo = m.placa?.[0] || ''
  form.carreta1 = m.placa?.[1] || ''
  form.carreta2 = m.placa?.[2] || ''
  form.transportadora = ''
  form.motorista = ''
  const movimentos = movimentosMesmoProduto(m)
  form.notas_fiscais = [...new Set(movimentos.map(item => item.nota_fiscal).filter(Boolean))].join(' / ')
  const vol = movimentos.reduce((total, movimento) => total + Number(
    movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0
  ), 0)
  form.origem_ambiente = String(vol)
  if (form.tipo_analise === 'origem') {
    form.origem_20c = ''
  } else {
    recalcularVolumeDescarga()
  }

  const placaCavalo = m.placa?.[0]
  const { data: cavalo } = placaCavalo
    ? await client
        .from('veiculos')
        .select('id, transportadora_id')
        .eq('placa', placaCavalo)
        .maybeSingle()
    : { data: null }
  const { data: conjunto } = cavalo?.id
    ? await client
        .from('conjuntos')
        .select('motorista_id')
        .eq('cavalo_id', cavalo.id)
        .order('updated_at', { ascending: false })
        .limit(1)
        .maybeSingle()
    : { data: null }
  const motoristaId = m.motorista_id || conjunto?.motorista_id
  const transportadoraId = m.transportadora_id || cavalo?.transportadora_id
  const [motoristaResult, transportadoraResult] = await Promise.all([
    motoristaId
      ? client.from('motoristas').select('nome, nome_dois').eq('id', motoristaId).maybeSingle()
      : Promise.resolve({ data: null }),
    transportadoraId
      ? client.from('transportadoras').select('nome, nome_dois').eq('id', transportadoraId).maybeSingle()
      : Promise.resolve({ data: null })
  ])
  if (form.movimentacao_id !== id) return
  form.motorista = motoristaResult.data?.nome_dois || motoristaResult.data?.nome || ''
  form.transportadora = transportadoraResult.data?.nome_dois || transportadoraResult.data?.nome || ''
})

watch(
  () => [form.tipo_analise, form.origem_ambiente, form.valor_seta, form.fator_correcao],
  recalcularVolumeDescarga
)

watch(() => form.produto_id, (id) => {
  const p = produtos.value?.find(x => x.id === id)
  if (p) form.produto_nome = p.nome_dois || p.nome
})

const movimentacaoSelecionada = computed(() =>
  movsDisponiveis.value.find(item => item.id === form.movimentacao_id)
)
const movimentacoesSelecionadas = computed(() => movimentacaoSelecionada.value
  ? movimentosMesmoProduto(movimentacaoSelecionada.value)
  : [])
const labelOrigemCompartimento = computed(() =>
  `${movimentacoesSelecionadas.value.length > 1 ? 'Origem dos compartimentos' : 'Origem do compartimento'} ${movimentacoesSelecionadas.value
    .map(item => item.n_compartimento)
    .filter(numero => numero != null)
    .join(' e ')} (L)`
)

const prePreenchimentoAplicado = ref(false)
watch(
  movsPendentes,
  (movimentacoes) => {
    if (prePreenchimentoAplicado.value || !movimentacoes?.length) return
    const movimentacaoQuery = Array.isArray(route.query.movimentacao)
      ? route.query.movimentacao[0]
      : route.query.movimentacao
    const ordemQuery = Array.isArray(route.query.ordem)
      ? route.query.ordem[0]
      : route.query.ordem
    if (!movimentacaoQuery && !ordemQuery) return

    const disponiveis = movimentacoes.filter(movimentoPendente)
    const movimentacao = disponiveis.find(item => item.id === movimentacaoQuery)
      ?? disponiveis.find(item => item.ordem_id === ordemQuery)
    if (!movimentacao) return

    prePreenchimentoAplicado.value = true
    form.movimentacao_id = movimentosMesmoProduto(movimentacao)[0]?.id || movimentacao.id
    open.value = true
  },
  { immediate: true }
)

function novo() {
  Object.assign(form, {
    tipo_analise: 'origem',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    movimentacao_id: undefined,
    produto_id: undefined,
    produto_nome: '',
    placa_cavalo: '',
    carreta1: '',
    carreta2: '',
    transportadora: '',
    motorista: '',
    notas_fiscais: '',
    temperatura_amostra: '',
    densidade_observada: '',
    temperatura_ct: '',
    densidade_20c: '',
    fator_correcao: '',
    origem_ambiente: '',
    origem_20c: '',
    destino_ambiente: '',
    destino_20c: '',
    valor_seta: ''
  })
  open.value = true
}

async function emitir() {
  if (!form.terminal_id || !form.produto_id) {
    toast.add({ title: 'Informe terminal e produto.', color: 'warning' })
    return
  }
  if (form.tipo_analise === 'destino') {
    if (volumeOrigemReferencia.value == null || volumeOrigemReferencia.value <= 0) {
      toast.add({ title: 'A movimentação não possui quantidade de origem para este compartimento.', color: 'warning' })
      return
    }
    if (valorSeta.value == null) {
      toast.add({ title: 'Informe o valor da seta. Use 0 quando estiver exatamente na seta.', color: 'warning' })
      return
    }
    if (volumeAmbienteDescarga.value == null || volumeAmbienteDescarga.value <= 0) {
      toast.add({ title: 'O volume ambiente calculado deve ser maior que zero.', color: 'warning' })
      return
    }
    if ((numOrNull(form.fator_correcao) ?? 0) <= 0 || numOrNull(form.destino_20c) == null) {
      toast.add({ title: 'Busque ou informe um FCV válido para calcular o volume a 20 °C.', color: 'warning' })
      return
    }
  }
  salvando.value = true
  try {
    const mov = movsDisponiveis.value.find(m => m.id === form.movimentacao_id)
    const movimentos = mov ? movimentosMesmoProduto(mov) : []
    if (mov) {
      let existenteQuery = client
        .from('ordens_analises')
        .select('id')
        .eq('ordem_id', mov.ordem_id || '')
        .neq('status', 'cancelada')
        .limit(1)
      existenteQuery = mov.produto_id
        ? existenteQuery.eq('produto_id', mov.produto_id)
        : existenteQuery.in('movimentacao_id', movimentos.map(item => item.id))
      const { data: certificadosExistentes, error: existenteError } = await existenteQuery
      if (existenteError) throw existenteError
      if (certificadosExistentes?.length) {
        toast.add({ title: 'Este produto já possui certificado emitido nesta ordem.', color: 'warning' })
        return
      }
    }
    const agora = new Date()
    const { data: row, error } = await client
      .from('ordens_analises')
      .insert({
        tipo_analise: form.tipo_analise,
        status: 'concluida',
        terminal_id: form.terminal_id,
        movimentacao_id: mov?.id || null,
        ordem_id: mov?.ordem_id || null,
        n_compartimento: movimentos.length === 1 ? (mov?.n_compartimento ?? null) : null,
        usuario_id: auth.usuario?.id || null,
        produto_id: form.produto_id,
        produto_nome: form.produto_nome || null,
        transportadora: form.transportadora.trim() || null,
        motorista: form.motorista.trim() || null,
        notas_fiscais: form.notas_fiscais.trim() || null,
        placa_cavalo: form.placa_cavalo.trim() || null,
        carreta1: form.carreta1.trim() || null,
        carreta2: form.carreta2.trim() || null,
        temperatura_amostra: numOrNull(form.temperatura_amostra),
        densidade_observada: numOrNull(form.densidade_observada),
        temperatura_ct: numOrNull(form.temperatura_ct),
        densidade_20c: numOrNull(form.densidade_20c),
        fator_correcao: numOrNull(form.fator_correcao),
        origem_ambiente: numOrNull(form.origem_ambiente),
        origem_20c: numOrNull(form.origem_20c),
        destino_ambiente: numOrNull(form.destino_ambiente),
        destino_20c: numOrNull(form.destino_20c),
        capacidade_aferida: null,
        valor_seta: form.tipo_analise === 'destino' ? valorSeta.value : null,
        acao_seta: form.tipo_analise === 'destino' ? acaoSeta.value : null,
        analise_concluida: true,
        data_analise: agora.toISOString().slice(0, 10),
        hora_analise: agora.toTimeString().slice(0, 8),
        tipo_operacao: mov?.tipo_op || null
      })
      .select('id, numero_controle')
      .single()

    if (error) throw error

    if (movimentos.length) {
      const origens = movimentos.map(movimento => Number(
        movimento.qtd_faturada ?? movimento.saida_amb ?? movimento.entrada_amb ?? 0
      ))
      const totalOrigem = origens.reduce((total, volume) => total + volume, 0)
      const totalAmbiente = numOrNull(
        form.tipo_analise === 'destino' ? form.destino_ambiente : form.origem_ambiente
      ) ?? totalOrigem
      const totalVinte = numOrNull(
        form.tipo_analise === 'destino' ? form.destino_20c : form.origem_20c
      ) ?? 0
      let ambienteDistribuido = 0
      let vinteDistribuido = 0

      for (const [indice, movimento] of movimentos.entries()) {
        const origem = origens[indice] ?? 0
        const ultimo = indice === movimentos.length - 1
        const proporcao = totalOrigem > 0 ? origem / totalOrigem : 0
        const ambiente = form.tipo_analise === 'origem'
          ? origem
          : ultimo
            ? Number((totalAmbiente - ambienteDistribuido).toFixed(3))
            : Number((totalAmbiente * proporcao).toFixed(3))
        const vinte = ultimo
          ? totalVinte - vinteDistribuido
          : Math.round(totalVinte * proporcao)
        ambienteDistribuido += ambiente
        vinteDistribuido += vinte

        const patch: Database['public']['Tables']['movimentacoes']['Update'] = form.tipo_analise === 'origem'
          ? {
              status_circuito_orig: '5',
              saida_amb: ambiente,
              saida_vinte: vinte,
              qtd_faturada: origem,
              data_carga: agora.toISOString()
            }
          : {
              status_circuito_dest: '5',
              entrada_amb: ambiente,
              entrada_vinte: vinte,
              data_descarga: agora.toISOString()
            }
        const { error: movError } = await client
          .from('movimentacoes')
          .update(patch)
          .eq('id', movimento.id)
        if (movError) throw movError
      }
    }

    toast.add({ title: `Certificado #${row.numero_controle ?? ''} emitido`, color: 'success' })
    open.value = false
    await Promise.all([refresh(), refreshMovs()])
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao emitir', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(a: Analise) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: `Excluir certificado #${a.numero_controle}?`,
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('ordens_analises').delete().eq('id', a.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Ordens / Análises
        </h1>
        <p class="text-sm text-muted mt-1">
          Certificados de apuração origem e destino.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/operacao"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-file-check"
          @click="novo"
        >
          Emitir certificado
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
            value-key="value"
            placeholder="Todos"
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
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum certificado neste dia.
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
                Comp.
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens. 20°C
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Vol. amb.
              </th>
              <th class="py-2 pr-3 font-medium">
                Seta
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="a in data"
              :key="a.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ a.numero_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="a.tipo_analise === 'origem' ? 'info' : 'success'"
                >
                  {{ a.tipo_analise }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.n_compartimento ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ [a.placa_cavalo, a.carreta1, a.carreta2].filter(Boolean).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ a.produto_nome || '—' }}
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.densidade_20c ?? '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(a.tipo_analise === 'destino' ? (a.destino_ambiente ?? 0) : (a.origem_ambiente ?? 0)) }}
              </td>
              <td class="py-2.5 pr-3">
                <div
                  v-if="a.tipo_analise === 'destino' && a.valor_seta != null"
                  class="flex items-center gap-2"
                >
                  <span class="tabular-nums">
                    {{ a.valor_seta > 0 ? '+' : '' }}{{ litros(a.valor_seta) }} L
                  </span>
                  <UBadge
                    size="xs"
                    variant="subtle"
                    :color="a.acao_seta === 'retirar' ? 'warning' : a.acao_seta === 'completar' ? 'info' : 'success'"
                  >
                    {{ a.acao_seta === 'retirar' ? 'Retirar' : a.acao_seta === 'completar' ? 'Completar' : 'Na seta' }}
                  </UBadge>
                </div>
                <span v-else>—</span>
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(a)"
                >
                  Excluir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <USlideover
      v-model:open="open"
      title="Emitir certificado"
      description="Vincula a uma movimentação do circuito e avança o status."
    >
      <template #body>
        <div class="flex flex-col gap-4 p-1">
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Tipo">
              <USelect
                v-model="form.tipo_analise"
                :items="[
                  { label: 'Origem (saída)', value: 'origem' },
                  { label: 'Destino (entrada)', value: 'destino' }
                ]"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Terminal"
              required
            >
              <USelect
                v-model="form.terminal_id"
                :items="terminalItems"
                value-key="value"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Movimentação"
              class="sm:col-span-2"
            >
              <UInputMenu
                v-model="form.movimentacao_id"
                :items="movItems"
                value-key="value"
                placeholder="Selecione uma ordem em operação"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Produto"
              required
            >
              <USelect
                v-model="form.produto_id"
                :items="produtoItems"
                value-key="value"
                class="w-full"
              />
            </UFormField>
            <UFormField label="NF">
              <UInput
                v-model="form.notas_fiscais"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Placa cavalo">
              <UInput
                v-model="form.placa_cavalo"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Carreta 1">
              <UInput
                v-model="form.carreta1"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Transportadora">
              <UInput
                v-model="form.transportadora"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Motorista">
              <UInput
                v-model="form.motorista"
                class="w-full"
              />
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Laboratório
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Temp. amostra">
              <UInput
                v-model="form.temperatura_amostra"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.densidade_observada"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. CT">
              <UInput
                v-model="form.temperatura_ct"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20°C">
              <UInput
                v-model="form.densidade_20c"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <div class="flex gap-2">
                <UInput
                  v-model="form.fator_correcao"
                  type="number"
                  step="0.0001"
                  class="w-full"
                />
                <UButton
                  :loading="buscandoFcv"
                  variant="soft"
                  @click="buscarFcv"
                >
                  Buscar FCV
                </UButton>
              </div>
            </UFormField>
          </div>

          <div
            v-if="form.tipo_analise === 'destino'"
            class="grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-2"
          >
            <UFormField
              :label="labelOrigemCompartimento"
              required
            >
              <UInput
                v-model="form.origem_ambiente"
                type="number"
                min="0"
                step="0.001"
                readonly
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Seta (L)"
              required
            >
              <UInput
                v-model="form.valor_seta"
                type="number"
                step="0.001"
                placeholder="0"
                class="w-full"
              />
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Volumes
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <template v-if="form.tipo_analise === 'origem'">
              <UFormField label="Origem amb. (L)">
                <UInput
                  v-model="form.origem_ambiente"
                  type="number"
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Origem 20°C (L)">
                <UInput
                  v-model="form.origem_20c"
                  type="number"
                  class="w-full"
                />
              </UFormField>
            </template>
            <template v-else>
              <UFormField label="Destino amb. (L)">
                <UInput
                  v-model="form.destino_ambiente"
                  type="number"
                  readonly
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Destino 20°C (L)">
                <UInput
                  v-model="form.destino_20c"
                  type="number"
                  readonly
                  class="w-full"
                />
              </UFormField>
            </template>
          </div>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            variant="ghost"
            color="neutral"
            @click="open = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvando"
            icon="i-lucide-check"
            @click="emitir"
          >
            Emitir
          </UButton>
        </div>
      </template>
    </USlideover>
  </div>
</template>
