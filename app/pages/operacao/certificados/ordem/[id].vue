<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { isAlcoolProduto, volume20FromAmb } from '~/utils/conversao'
import { litros } from '~/utils/estoque'
import { numOrNull } from '~/utils/operacao'

definePageMeta({ middleware: ['auth'] })

type Analise = Database['public']['Tables']['ordens_analises']['Row']
type Movimento = Database['public']['Tables']['movimentacoes']['Row'] & {
  produtos?: {
    nome: string
    nome_dois: string | null
    tabela_alcool: boolean
  } | null
}

type Apuracao = {
  movimento: Movimento
  movimentos: Movimento[]
  analise: Analise | null
  temperatura_amostra: string
  densidade_observada: string
  temperatura_ct: string
  densidade_20c: string
  fator_correcao: string
  valor_seta: string
  buscandoFcv: boolean
  salvando: boolean
}

function normalizarPlacas(valor: string[] | string | null | undefined) {
  if (Array.isArray(valor)) return valor.filter(Boolean)
  if (typeof valor !== 'string') return []
  return valor
    .split(/\s*[/,;]\s*/)
    .map(item => item.trim())
    .filter(Boolean)
}

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { lookupAlcool, lookupPetroleo } = useConversao()

const ordemId = computed(() => String(route.params.id))
const movimentacaoId = computed(() => {
  const valor = Array.isArray(route.query.movimentacao)
    ? route.query.movimentacao[0]
    : route.query.movimentacao
  return typeof valor === 'string' ? valor : null
})
const apuracoes = ref<Apuracao[]>([])

const { data, pending, refresh } = await useAsyncData(
  () => `certificados-ordem-${ordemId.value}`,
  async () => {
    const { data: ordem, error: ordemError } = await client
      .from('ordens')
      .select('*')
      .eq('id', ordemId.value)
      .single()
    if (ordemError) throw ordemError

    const { data: movimentos, error: movimentosError } = await client
      .from('movimentacoes')
      .select('*, produtos(nome,nome_dois,tabela_alcool)')
      .eq('ordem_id', ordemId.value)
      .order('n_compartimento', { nullsFirst: false })
      .order('created_at')
    if (movimentosError) throw movimentosError

    const { data: analises, error: analisesError } = await client
      .from('ordens_analises')
      .select('*')
      .eq('ordem_id', ordemId.value)
      .neq('status', 'cancelada')
      .order('data_criacao', { ascending: false })
    if (analisesError) throw analisesError

    const placas = [...new Set(
      (movimentos ?? []).flatMap(movimento => normalizarPlacas(movimento.placa))
    )]
    const { data: veiculos, error: veiculosError } = placas.length
      ? await client
          .from('veiculos')
          .select('id, placa, transportadora_id')
          .in('placa', placas)
      : { data: [], error: null }
    if (veiculosError) throw veiculosError

    const veiculoIds = (veiculos ?? []).map(veiculo => veiculo.id)
    const { data: conjuntos, error: conjuntosError } = veiculoIds.length
      ? await client
          .from('conjuntos')
          .select('cavalo_id, motorista_id')
          .in('cavalo_id', veiculoIds)
          .order('updated_at', { ascending: false })
      : { data: [], error: null }
    if (conjuntosError) throw conjuntosError

    const motoristaIds = [...new Set([
      ...(movimentos ?? []).map(movimento => movimento.motorista_id),
      ...(conjuntos ?? []).map(conjunto => conjunto.motorista_id)
    ].filter((id): id is string => Boolean(id)))]
    const { data: motoristas, error: motoristasError } = motoristaIds.length
      ? await client
          .from('motoristas')
          .select('id, nome, nome_dois, transportadora_id')
          .in('id', motoristaIds)
      : { data: [], error: null }
    if (motoristasError) throw motoristasError

    const transportadoraIds = [...new Set([
      ...(movimentos ?? []).map(movimento => movimento.transportadora_id),
      ...(veiculos ?? []).map(veiculo => veiculo.transportadora_id),
      ...(motoristas ?? []).map(motorista => motorista.transportadora_id)
    ].filter((id): id is string => Boolean(id)))]
    const { data: transportadoras, error: transportadorasError } = transportadoraIds.length
      ? await client
          .from('transportadoras')
          .select('id, nome, nome_dois')
          .in('id', transportadoraIds)
      : { data: [], error: null }
    if (transportadorasError) throw transportadorasError

    return {
      ordem,
      movimentos: (movimentos ?? []) as unknown as Movimento[],
      analises: (analises ?? []) as Analise[],
      veiculos: veiculos ?? [],
      conjuntos: conjuntos ?? [],
      motoristas: motoristas ?? [],
      transportadoras: transportadoras ?? []
    }
  },
  { watch: [ordemId] }
)

function densidadeExibicao(valor: number | null | undefined) {
  if (valor == null) return ''
  const densidade = Number(valor) >= 10 ? Number(valor) / 1000 : Number(valor)
  return String(Number(densidade.toFixed(4)))
}

function criarApuracoes() {
  const grupos = new Map<string, Movimento[]>()
  for (const movimento of data.value?.movimentos ?? []) {
    const chave = movimento.produto_id || movimento.id
    grupos.set(chave, [...(grupos.get(chave) ?? []), movimento])
  }

  apuracoes.value = [...grupos.values()].map((movimentos) => {
    const movimento = movimentos[0]!
    const ids = new Set(movimentos.map(item => item.id))
    const analise = data.value?.analises.find(item => ids.has(item.movimentacao_id || ''))
      ?? (movimento.produto_id
        ? data.value?.analises.find(item => item.produto_id === movimento.produto_id)
        : null)
      ?? null
    return {
      movimento,
      movimentos,
      analise,
      temperatura_amostra: analise?.temperatura_amostra != null ? String(analise.temperatura_amostra) : '',
      densidade_observada: analise?.densidade_observada != null ? String(analise.densidade_observada) : '',
      temperatura_ct: analise?.temperatura_ct != null ? String(analise.temperatura_ct) : '',
      densidade_20c: densidadeExibicao(analise?.densidade_20c),
      fator_correcao: analise?.fator_correcao != null ? String(analise.fator_correcao) : '',
      valor_seta: analise?.valor_seta != null ? String(analise.valor_seta) : '',
      buscandoFcv: false,
      salvando: false
    }
  }).sort((a, b) => {
    const aSelecionada = a.movimentos.some(item => item.id === movimentacaoId.value)
    const bSelecionada = b.movimentos.some(item => item.id === movimentacaoId.value)
    return Number(bSelecionada) - Number(aSelecionada)
  })
}

watch(data, criarApuracoes, { immediate: true })

function destino(apuracao: Apuracao) {
  const movimento = apuracao.movimento
  return movimento.tipo_mov === 'entrada'
    || (movimento.tipo_mov_dest === 'entrada' && movimento.tipo_mov_orig !== 'saida')
}

function produtoNome(apuracao: Apuracao) {
  return apuracao.movimento.produtos?.nome_dois
    || apuracao.movimento.produtos?.nome
    || 'Produto'
}

function compartimentos(apuracao: Apuracao) {
  return apuracao.movimentos
    .map(item => item.n_compartimento)
    .filter((numero): numero is number => numero != null)
    .join(' e ')
}

function movimentacaoLabel(apuracao: Apuracao) {
  const sentido = destino(apuracao) ? 'Entrada / descarga' : 'Saída / carga'
  const labelCompartimentos = apuracao.movimentos.length > 1 ? 'Compartimentos' : 'Compartimento'
  return `${sentido} · ${labelCompartimentos} ${compartimentos(apuracao) || '—'}`
}

function placas(apuracao: Apuracao) {
  const placasMovimento = normalizarPlacas(apuracao.movimento.placa)
  if (placasMovimento.length) return placasMovimento
  return [
    apuracao.analise?.placa_cavalo,
    apuracao.analise?.carreta1,
    apuracao.analise?.carreta2
  ].filter((placa): placa is string => Boolean(placa))
}

function placa(apuracao: Apuracao, indice: number) {
  return placas(apuracao)[indice] || ''
}

function motorista(apuracao: Apuracao) {
  if (apuracao.analise?.motorista) return apuracao.analise.motorista
  const cavalo = data.value?.veiculos.find(item => item.placa === placa(apuracao, 0))
  const conjunto = data.value?.conjuntos.find(item => item.cavalo_id === cavalo?.id)
  const motoristaId = apuracao.movimento.motorista_id || conjunto?.motorista_id
  const cadastro = data.value?.motoristas.find(item => item.id === motoristaId)
  return cadastro?.nome_dois || cadastro?.nome || ''
}

function transportadora(apuracao: Apuracao) {
  if (apuracao.analise?.transportadora) return apuracao.analise.transportadora
  const cavalo = data.value?.veiculos.find(item => item.placa === placa(apuracao, 0))
  const conjunto = data.value?.conjuntos.find(item => item.cavalo_id === cavalo?.id)
  const motoristaId = apuracao.movimento.motorista_id || conjunto?.motorista_id
  const cadastroMotorista = data.value?.motoristas.find(item => item.id === motoristaId)
  const transportadoraId = apuracao.movimento.transportadora_id
    || cavalo?.transportadora_id
    || cadastroMotorista?.transportadora_id
  const cadastro = data.value?.transportadoras.find(item => item.id === transportadoraId)
  return cadastro?.nome_dois || cadastro?.nome || ''
}

function volumeOrigem(apuracao: Apuracao) {
  return apuracao.movimentos.reduce((total, movimento) => total + Number(
    movimento.qtd_faturada
    ?? movimento.saida_amb
    ?? movimento.entrada_amb
    ?? 0
  ), 0)
}

function volumeDestinoAmbiente(apuracao: Apuracao) {
  const seta = numOrNull(apuracao.valor_seta)
  if (seta == null) return null
  return Number((volumeOrigem(apuracao) + seta).toFixed(3))
}

function volumeApurado20(apuracao: Apuracao) {
  const fcv = numOrNull(apuracao.fator_correcao)
  const ambiente = destino(apuracao) ? volumeDestinoAmbiente(apuracao) : volumeOrigem(apuracao)
  if (fcv == null || ambiente == null) return null
  return Math.round(volume20FromAmb(ambiente, fcv))
}

function volumesPorMovimento(apuracao: Apuracao) {
  const totalOrigem = volumeOrigem(apuracao)
  const totalAmbiente = destino(apuracao)
    ? (volumeDestinoAmbiente(apuracao) ?? totalOrigem)
    : totalOrigem
  const total20 = volumeApurado20(apuracao) ?? 0
  let ambienteDistribuido = 0
  let volume20Distribuido = 0

  return apuracao.movimentos.map((movimento, indice) => {
    const origem = Number(
      movimento.qtd_faturada
      ?? movimento.saida_amb
      ?? movimento.entrada_amb
      ?? 0
    )
    const ultimo = indice === apuracao.movimentos.length - 1
    const proporcao = totalOrigem > 0 ? origem / totalOrigem : 0
    const ambiente = ultimo
      ? Number((totalAmbiente - ambienteDistribuido).toFixed(3))
      : Number((totalAmbiente * proporcao).toFixed(3))
    const vinte = ultimo
      ? total20 - volume20Distribuido
      : Math.round(total20 * proporcao)
    ambienteDistribuido += ambiente
    volume20Distribuido += vinte
    return { movimento, origem, ambiente, vinte }
  })
}

function acaoSeta(apuracao: Apuracao): 'retirar' | 'completar' | 'na_seta' | null {
  const seta = numOrNull(apuracao.valor_seta)
  if (seta == null) return null
  if (seta > 0) return 'retirar'
  if (seta < 0) return 'completar'
  return 'na_seta'
}

async function buscarFcv(apuracao: Apuracao) {
  const temperaturaAmostra = numOrNull(apuracao.temperatura_amostra)
    ?? numOrNull(apuracao.temperatura_ct)
  const densidade = numOrNull(apuracao.densidade_observada)
  if (temperaturaAmostra == null || densidade == null) {
    toast.add({ title: 'Informe temperatura da amostra e densidade observada.', color: 'warning' })
    return
  }
  const temperaturaFcv = numOrNull(apuracao.temperatura_ct) ?? temperaturaAmostra
  apuracao.buscandoFcv = true
  try {
    const resultado = isAlcoolProduto(apuracao.movimento.produtos)
      ? await lookupAlcool(temperaturaAmostra, densidade, temperaturaFcv)
      : await lookupPetroleo(temperaturaAmostra, densidade, temperaturaFcv)
    apuracao.densidade_20c = densidadeExibicao(resultado.dens20)
    apuracao.fator_correcao = String(resultado.fcv)
  } catch (error) {
    toast.add({ title: error instanceof Error ? error.message : 'Erro ao buscar FCV', color: 'error' })
  } finally {
    apuracao.buscandoFcv = false
  }
}

async function emitir(apuracao: Apuracao) {
  if (apuracao.analise) return
  const movimento = apuracao.movimento
  const fcv = numOrNull(apuracao.fator_correcao)
  const densidade20 = numOrNull(apuracao.densidade_20c)
  const volume20 = volumeApurado20(apuracao)
  if (fcv == null || densidade20 == null || volume20 == null) {
    toast.add({ title: 'Busque o FCV antes de emitir.', color: 'warning' })
    return
  }
  if (destino(apuracao) && numOrNull(apuracao.valor_seta) == null) {
    toast.add({ title: 'Informe a seta. Use zero quando estiver na seta.', color: 'warning' })
    return
  }

  apuracao.salvando = true
  try {
    let existenteQuery = client
      .from('ordens_analises')
      .select('id')
      .eq('ordem_id', ordemId.value)
      .neq('status', 'cancelada')
      .limit(1)
    existenteQuery = movimento.produto_id
      ? existenteQuery.eq('produto_id', movimento.produto_id)
      : existenteQuery.in('movimentacao_id', apuracao.movimentos.map(item => item.id))
    const { data: existentes, error: existenteError } = await existenteQuery
    if (existenteError) throw existenteError
    if (existentes?.length) {
      toast.add({ title: 'Este produto já possui certificado nesta ordem.', color: 'warning' })
      await refresh()
      criarApuracoes()
      return
    }

    const agora = new Date()
    const origem = volumeOrigem(apuracao)
    const destinoAmbiente = destino(apuracao) ? volumeDestinoAmbiente(apuracao) : null
    const placasCertificado = placas(apuracao)
    const terminal = destino(apuracao) ? movimento.terminal_dest_id : movimento.terminal_orig_id
    const { data: certificado, error } = await client
      .from('ordens_analises')
      .insert({
        tipo_analise: destino(apuracao) ? 'destino' : 'origem',
        status: 'concluida',
        terminal_id: terminal || data.value?.ordem.terminal_id || auth.usuario?.terminalId || null,
        movimentacao_id: movimento.id,
        ordem_id: ordemId.value,
        n_compartimento: apuracao.movimentos.length === 1 ? movimento.n_compartimento : null,
        usuario_id: auth.usuario?.id || null,
        produto_id: movimento.produto_id,
        produto_nome: produtoNome(apuracao),
        transportadora: transportadora(apuracao) || null,
        motorista: motorista(apuracao) || null,
        notas_fiscais: [...new Set(apuracao.movimentos.map(item => item.nota_fiscal).filter(Boolean))].join(' / ') || null,
        placa_cavalo: placasCertificado[0] || null,
        carreta1: placasCertificado[1] || null,
        carreta2: placasCertificado[2] || null,
        temperatura_amostra: numOrNull(apuracao.temperatura_amostra),
        densidade_observada: numOrNull(apuracao.densidade_observada),
        temperatura_ct: numOrNull(apuracao.temperatura_ct),
        densidade_20c: densidade20,
        fator_correcao: fcv,
        origem_ambiente: origem,
        origem_20c: destino(apuracao) ? null : volume20,
        destino_ambiente: destinoAmbiente,
        destino_20c: destino(apuracao) ? volume20 : null,
        capacidade_aferida: null,
        valor_seta: destino(apuracao) ? numOrNull(apuracao.valor_seta) : null,
        acao_seta: destino(apuracao) ? acaoSeta(apuracao) : null,
        analise_concluida: true,
        data_analise: agora.toISOString().slice(0, 10),
        hora_analise: agora.toTimeString().slice(0, 8),
        tipo_operacao: movimento.tipo_op
      })
      .select('*')
      .single()
    if (error) throw error

    for (const volume of volumesPorMovimento(apuracao)) {
      const patch: Database['public']['Tables']['movimentacoes']['Update'] = destino(apuracao)
        ? {
            status_circuito_dest: '5',
            entrada_amb: volume.ambiente,
            entrada_vinte: volume.vinte,
            data_descarga: agora.toISOString()
          }
        : {
            status_circuito_orig: '5',
            saida_amb: volume.origem,
            saida_vinte: volume.vinte,
            qtd_faturada: volume.origem,
            data_carga: agora.toISOString()
          }
      const { error: movimentoError } = await client
        .from('movimentacoes')
        .update(patch)
        .eq('id', volume.movimento.id)
      if (movimentoError) throw movimentoError
    }

    apuracao.analise = certificado as Analise
    toast.add({ title: `Certificado #${certificado.numero_controle ?? ''} emitido`, color: 'success' })
  } catch (error) {
    toast.add({ title: error instanceof Error ? error.message : 'Erro ao emitir certificado', color: 'error' })
  } finally {
    apuracao.salvando = false
  }
}
</script>

<template>
  <div class="flex max-w-5xl flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Certificados da ordem #{{ data?.ordem.n_controle ?? '—' }}
        </h1>
        <p class="mt-1 text-sm text-muted">
          Uma apuração por produto, somando os compartimentos com o mesmo conteúdo.
        </p>
      </div>
      <UButton
        :to="`/circuito/ordem/${ordemId}`"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar à ordem
      </UButton>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>

    <UCard
      v-for="apuracao in apuracoes"
      v-else
      :key="apuracao.movimento.produto_id || apuracao.movimento.id"
    >
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div class="flex items-center gap-2">
            <h2 class="font-semibold">
              {{ apuracao.movimentos.length > 1 ? 'Compartimentos' : 'Compartimento' }}
              {{ compartimentos(apuracao) || '—' }}
            </h2>
            <UBadge
              :color="apuracao.analise ? 'success' : 'warning'"
              variant="subtle"
            >
              {{ apuracao.analise ? 'Certificado emitido' : 'Pendente' }}
            </UBadge>
          </div>
          <p class="mt-1 text-sm text-muted">
            {{ produtoNome(apuracao) }}
          </p>
        </div>
        <p
          v-if="apuracao.analise"
          class="text-sm font-medium"
        >
          Certificado #{{ apuracao.analise.numero_controle ?? '—' }}
        </p>
      </div>

      <div class="mt-5 grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-2 lg:grid-cols-5">
        <div class="sm:col-span-2 lg:col-span-5">
          <p class="text-xs text-muted">
            Movimentação carregada automaticamente
          </p>
          <p class="font-medium">
            {{ movimentacaoLabel(apuracao) }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Placa cavalo
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 0) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Reboque 1
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 1) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Reboque 2
          </p>
          <p class="font-medium">
            {{ placa(apuracao, 2) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Transportadora
          </p>
          <p class="font-medium">
            {{ transportadora(apuracao) || '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Motorista
          </p>
          <p class="font-medium">
            {{ motorista(apuracao) || '—' }}
          </p>
        </div>
      </div>

      <div class="mt-5 grid gap-4 md:grid-cols-3">
        <UFormField label="Temp. amostra">
          <UInput
            v-model="apuracao.temperatura_amostra"
            type="number"
            step="0.1"
            :readonly="Boolean(apuracao.analise)"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Temp. CT">
          <UInput
            v-model="apuracao.temperatura_ct"
            type="number"
            step="0.1"
            :readonly="Boolean(apuracao.analise)"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Dens. observada">
          <UInput
            v-model="apuracao.densidade_observada"
            type="number"
            step="0.0001"
            :readonly="Boolean(apuracao.analise)"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Dens. 20 °C">
          <UInput
            v-model="apuracao.densidade_20c"
            readonly
            class="w-full"
          />
        </UFormField>
        <UFormField label="FCV">
          <div class="flex gap-2">
            <UInput
              v-model="apuracao.fator_correcao"
              readonly
              class="w-full"
            />
            <UButton
              v-if="!apuracao.analise"
              :loading="apuracao.buscandoFcv"
              variant="soft"
              @click="buscarFcv(apuracao)"
            >
              Buscar
            </UButton>
          </div>
        </UFormField>
        <UFormField
          v-if="destino(apuracao)"
          label="Seta (L)"
          required
        >
          <UInput
            v-model="apuracao.valor_seta"
            type="number"
            step="0.001"
            :readonly="Boolean(apuracao.analise)"
            class="w-full"
          />
        </UFormField>
      </div>

      <div class="mt-5 grid gap-3 rounded-lg border border-default bg-elevated/40 p-3 sm:grid-cols-3">
        <div>
          <p class="text-xs text-muted">
            Origem ambiente
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(volumeOrigem(apuracao)) }} L
          </p>
        </div>
        <div v-if="destino(apuracao)">
          <p class="text-xs text-muted">
            Destino ambiente
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(apuracao.analise?.destino_ambiente ?? volumeDestinoAmbiente(apuracao)) }} L
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            {{ destino(apuracao) ? 'Destino a 20 °C' : 'Origem a 20 °C' }}
          </p>
          <p class="font-medium tabular-nums">
            {{ litros(destino(apuracao) ? (apuracao.analise?.destino_20c ?? volumeApurado20(apuracao)) : (apuracao.analise?.origem_20c ?? volumeApurado20(apuracao))) }} L
          </p>
        </div>
      </div>

      <div
        v-if="!apuracao.analise"
        class="mt-5 flex justify-end"
      >
        <UButton
          :loading="apuracao.salvando"
          icon="i-lucide-file-check"
          @click="emitir(apuracao)"
        >
          Emitir certificado
        </UButton>
      </div>
    </UCard>

    <UCard v-if="!pending && !apuracoes.length">
      <p class="text-sm text-muted">
        Esta ordem não possui compartimentos para apuração.
      </p>
    </UCard>
  </div>
</template>
