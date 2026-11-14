<script setup lang="ts">
import { dataHojeSaoPaulo, primeiroDiaMesSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database, Json } from '~/types/database.types'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { gerarPdfSobrasPerdas, type FiltrosPdfSobrasPerdas, type ModoPdfSobrasPerdas } from '~/utils/sobrasPerdasPdf'
import {
  eventosOperacionais,
  documentoSobraPerda,
  nomeTipoResultado,
  resumirSobrasPerdas,
  TIPOS_RESULTADO,
  type DimensaoResultado,
  type EventoSobraPerda,
  type ResumoSobraPerda,
  type TipoResultado
} from '~/utils/sobrasPerdas'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const dataIni = ref(primeiroDiaMesSaoPaulo())
const dataFim = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const produtoId = ref<string | undefined>()
const tanqueId = ref<string | undefined>()
const tipos = ref<TipoResultado[]>(TIPOS_RESULTADO.map(item => item.value))
const dimensao = ref<DimensaoResultado>('tipo')
const carregando = ref(false)
const baixandoPdf = ref(false)
const modoPdf = ref<ModoPdfSobrasPerdas>('resumido')
const consultaPdf = shallowRef<{ chave: string, filtros: FiltrosPdfSobrasPerdas } | null>(null)
const chaveFiltros = computed(() => JSON.stringify([
  dataIni.value, dataFim.value, terminalId.value, produtoId.value, tanqueId.value,
  [...tipos.value].sort(), auth.usuario?.terminalId
]))
const podeExportarPdf = computed(() => !!consultaPdf.value
  && consultaPdf.value.chave === chaveFiltros.value && !carregando.value && !baixandoPdf.value)
// Os detalhes são JSON arbitrário; shallowRef evita que o Vue tente tipar/desembrulhar
// recursivamente toda a árvore ao consolidar os eventos.
const eventos = shallowRef<EventoSobraPerda[]>([])

const { data: terminais } = await useAsyncData('sp-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').eq('ativo', true).order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('sp-produtos', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').eq('ativo', true).order('nome')
  if (error) throw error
  return data
})

const { data: tanques } = await useAsyncData('sp-tanques', async () => {
  const { data, error } = await client.from('tanques').select('id, referencia, terminal_id, produto_id, status').order('referencia')
  if (error) throw error
  return data
})

const terminalItems = computed(() => [
  { label: 'Todas as bases autorizadas', value: undefined },
  ...(terminais.value || []).map(item => ({ label: item.nome, value: item.id }))
])
const produtoItems = computed(() => [
  { label: 'Todos os produtos', value: undefined },
  ...(produtos.value || []).map(item => ({ label: item.nome_dois || item.nome, value: item.id }))
])
const tanqueItems = computed(() => [
  { label: 'Todos os tanques', value: undefined },
  ...(tanques.value || [])
    .filter(item => !terminalId.value || item.terminal_id === terminalId.value)
    .map(item => ({ label: item.referencia, value: item.id }))
])
const dimensaoItems = [
  { label: 'Tipo de resultado', value: 'tipo' },
  { label: 'Mês', value: 'mes' },
  { label: 'Base', value: 'base' },
  { label: 'Produto', value: 'produto' },
  { label: 'Tanque', value: 'tanque' }
]

const resumoTipos = computed<ResumoSobraPerda[]>(() => resumirSobrasPerdas(eventos.value, 'tipo'))
const resumoAgrupado = computed<ResumoSobraPerda[]>(() => resumirSobrasPerdas(eventos.value, dimensao.value))
const serieMensal = computed(() => resumirSobrasPerdas(eventos.value, 'mes').map(item => ({
  mes: item.grupo,
  tipo: item.tipo,
  liquido: item.liquido
})))
const pendencias = computed(() => eventos.value.filter(item => item.resultado_litros == null).length)

function litros(valor: number | null | undefined) {
  if (valor == null) return '—'
  return Number(valor).toLocaleString('pt-BR', { minimumFractionDigits: 0, maximumFractionDigits: 3 })
}

function percentual(valor: number | null | undefined) {
  if (valor == null) return '—'
  return `${Number(valor).toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 })}%`
}

function dataBr(data: string) {
  const [ano, mes, dia] = data.split('-')
  return `${dia}/${mes}/${ano}`
}

function statusInfo(status: string) {
  const mapa: Record<string, { label: string, color: 'success' | 'warning' | 'error' | 'neutral' }> = {
    consolidado: { label: 'Consolidado', color: 'success' },
    provisorio: { label: 'Provisório', color: 'warning' },
    pendente_fiscal: { label: 'Fiscal pendente', color: 'warning' },
    pendente_certificado: { label: 'Certificado pendente', color: 'warning' },
    historico_sem_certificado: { label: 'Físico registrado; certificado digital ausente', color: 'warning' },
    pendente_saida: { label: 'Saída pendente', color: 'warning' },
    pendente_fechamento: { label: 'Fechamento pendente', color: 'warning' },
    cancelado: { label: 'Cancelado', color: 'error' }
  }
  return mapa[status] || { label: status, color: 'neutral' as const }
}

function detalhe(evento: EventoSobraPerda) {
  return (evento.detalhes || {}) as Record<string, Json | undefined>
}

function rotaEvento(evento: EventoSobraPerda) {
  if (evento.tipo_resultado === 'tanque' && evento.cacl_id) return `/operacao/cacl/${evento.cacl_id}`
  if (evento.ordem_id) return `/circuito/ordem/${evento.ordem_id}`
  return null
}

function alternarTipo(tipo: TipoResultado, ativo: boolean | 'indeterminate') {
  if (ativo === true) {
    if (!tipos.value.includes(tipo)) tipos.value.push(tipo)
  } else {
    tipos.value = tipos.value.filter(item => item !== tipo)
  }
}

async function consultar() {
  if (carregando.value) return
  if (!dataIni.value || !dataFim.value || dataIni.value > dataFim.value) {
    toast.add({ title: 'Informe um período válido.', color: 'warning' })
    return
  }
  if (!tipos.value.length) {
    toast.add({ title: 'Selecione ao menos um tipo de resultado.', color: 'warning' })
    return
  }

  const chave = chaveFiltros.value
  const filtros: FiltrosPdfSobrasPerdas = {
    inicio: dataIni.value, fim: dataFim.value,
    base: terminalItems.value.find(i => i.value === terminalId.value)?.label || 'Base selecionada',
    produto: produtoItems.value.find(i => i.value === produtoId.value)?.label || 'Produto selecionado',
    tanque: tanqueItems.value.find(i => i.value === tanqueId.value)?.label || 'Tanque selecionado',
    tipos: [...tipos.value]
  }
  const parametros = {
    p_data_inicial: dataIni.value,
    p_data_final: dataFim.value,
    p_terminal_ids: terminalId.value ? [terminalId.value] : null,
    p_produto_ids: produtoId.value ? [produtoId.value] : null,
    p_tanque_ids: tanqueId.value ? [tanqueId.value] : null,
    p_tipos: [...tipos.value],
    p_status: null
  }
  carregando.value = true
  consultaPdf.value = null
  try {
    const todos: EventoSobraPerda[] = []
    // Evita truncar o relatório mensal no limite de linhas do PostgREST.
    for (let offset = 0; ; offset += 500) {
      const { data, error } = await client.rpc('consultar_sobras_perdas', parametros)
        .order('data_operacional', { ascending: false }).order('tipo_resultado').order('evento_id')
        .range(offset, offset + 499)
      if (error) throw error
      todos.push(...(data || []))
      if (!data || data.length < 500) break
    }
    eventos.value = eventosOperacionais(todos)
    consultaPdf.value = { chave, filtros }
  } catch (error) {
    eventos.value = []
    toast.add({ title: error instanceof Error ? error.message : 'Não foi possível consultar as apurações.', color: 'error' })
  } finally {
    carregando.value = false
  }
}

async function exportarPdf() {
  if (!import.meta.client || !podeExportarPdf.value || !consultaPdf.value) return
  const { filtros } = consultaPdf.value
  const modo = modoPdf.value
  const dados = [...eventos.value]
  baixandoPdf.value = true
  try {
    const logoResposta = await fetch('/images/petroserra-logo.png')
    if (!logoResposta.ok) throw new Error('Não foi possível carregar a logo do relatório.')
    const logo = new Uint8Array(await logoResposta.arrayBuffer())
    const bytes = await gerarPdfSobrasPerdas(dados, filtros, modo, new Date(), logo)
    const url = URL.createObjectURL(new Blob([new Uint8Array(bytes)], { type: 'application/pdf' }))
    const link = document.createElement('a')
    link.href = url
    link.download = `sobras-perdas-${filtros.inicio}-${filtros.fim}-${modo}.pdf`
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (error) {
    console.error('Falha ao exportar sobras e perdas', error)
    toast.add({ title: 'Não foi possível gerar o PDF. Tente novamente.', color: 'error' })
  } finally {
    baixandoPdf.value = false
  }
}

function exportarDetalhado() {
  downloadCsv(
    stampFilename('sobras_perdas_detalhado'),
    ['Data', 'Tipo', 'Base', 'Produto', 'Tanque', 'Referência', 'NF / CACL', 'Movimentação-base', 'Resultado', 'Percentual', 'Status'],
    eventos.value.map(item => [
      item.data_operacional,
      nomeTipoResultado(item.tipo_resultado),
      item.terminal_nome,
      item.produto_nome,
      item.tanque_referencia,
      item.referencia,
      documentoSobraPerda(item),
      item.movimentacao_base_litros,
      item.resultado_litros,
      item.percentual,
      item.status
    ])
  )
}

function exportarConsolidado() {
  downloadCsv(
    stampFilename('sobras_perdas_consolidado'),
    ['Tipo', 'Agrupamento', 'Movimentação-base', 'Sobras', 'Perdas', 'Líquido', 'Percentual', 'Eventos', 'Pendências'],
    resumoAgrupado.value.map(item => [
      nomeTipoResultado(item.tipo), item.grupo, item.movimentacaoBase, item.sobra,
      item.perda, item.liquido, item.percentual, item.eventos, item.pendentes
    ])
  )
}

watch(terminalId, () => {
  if (tanqueId.value && !tanqueItems.value.some(item => item.value === tanqueId.value)) tanqueId.value = undefined
})

onMounted(consultar)
</script>

<template>
  <div class="space-y-6">
    <div class="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
      <div>
        <h1 class="text-2xl font-bold">
          Sobras e perdas
        </h1>
        <p class="mt-1 max-w-3xl text-sm text-muted">
          Descargas, devolução de armazenagem e resultado físico dos tanques permanecem separados. Cada percentual é a soma algébrica dos resultados dividida pela soma da movimentação-base do mesmo tipo.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <USelect
          v-model="modoPdf"
          aria-label="Formato do relatório PDF"
          :items="[{ label: 'PDF resumido', value: 'resumido' }, { label: 'PDF detalhado', value: 'detalhado' }]"
          :disabled="baixandoPdf"
          class="w-44"
        />
        <UButton
          icon="i-lucide-file-down"
          :disabled="!podeExportarPdf"
          :loading="baixandoPdf"
          @click="exportarPdf"
        >
          Exportar PDF
        </UButton>
        <UButton
          icon="i-lucide-file-down"
          color="neutral"
          variant="outline"
          :disabled="!eventos.length"
          @click="exportarConsolidado"
        >
          CSV consolidado
        </UButton>
        <UButton
          icon="i-lucide-list-down"
          color="neutral"
          variant="outline"
          :disabled="!eventos.length"
          @click="exportarDetalhado"
        >
          CSV detalhado
        </UButton>
      </div>
    </div>

    <UAlert
      v-if="consultaPdf && consultaPdf.chave !== chaveFiltros"
      title="Filtros alterados"
      description="Clique em Consultar para atualizar os dados e liberar a exportação em PDF."
      color="warning"
      variant="subtle"
    />

    <UAlert
      title="Bombeio ainda não entra neste consolidado"
      description="O cadastro e o rateio continuam na Gestão de bombeios. O indicador gerencial será incluído somente depois de homologar sua movimentação-base e eliminar sobreposição com descarga e CACL."
      icon="i-lucide-info"
      color="info"
      variant="subtle"
    />

    <UCard>
      <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-5">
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
        <UFormField label="Base">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            class="w-full"
            :disabled="(auth.usuario?.basesAutorizadas.length ?? 0) <= 1"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="produtoId"
            :items="produtoItems"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Tanque">
          <USelect
            v-model="tanqueId"
            :items="tanqueItems"
            class="w-full"
          />
        </UFormField>
      </div>

      <div class="mt-4 flex flex-col gap-4 border-t border-default pt-4 lg:flex-row lg:items-end lg:justify-between">
        <div>
          <p class="mb-2 text-sm font-medium">
            Tipos de resultado
          </p>
          <div class="flex flex-wrap gap-4">
            <UCheckbox
              v-for="item in TIPOS_RESULTADO"
              :key="item.value"
              :model-value="tipos.includes(item.value)"
              :label="item.label"
              @update:model-value="alternarTipo(item.value, $event)"
            />
          </div>
        </div>
        <UButton
          icon="i-lucide-search"
          :loading="carregando"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div class="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
      <UCard
        v-for="item in resumoTipos"
        :key="item.chave"
      >
        <div class="flex items-start justify-between gap-3">
          <div>
            <p class="text-sm text-muted">
              {{ nomeTipoResultado(item.tipo) }}
            </p>
            <p
              class="mt-1 text-2xl font-bold"
              :class="item.liquido < 0 ? 'text-error' : item.liquido > 0 ? 'text-success' : ''"
            >
              {{ litros(item.liquido) }} L
            </p>
          </div>
          <UBadge
            :color="item.pendentes ? 'warning' : 'success'"
            variant="subtle"
          >
            {{ item.pendentes ? `${item.pendentes} pendente(s)` : 'Consolidado' }}
          </UBadge>
        </div>
        <dl class="mt-4 grid grid-cols-2 gap-3 text-sm">
          <div>
            <dt class="text-muted">
              Movimentação-base
            </dt><dd>{{ litros(item.movimentacaoBase) }} L</dd>
          </div>
          <div>
            <dt class="text-muted">
              Percentual
            </dt><dd>{{ percentual(item.percentual) }}</dd>
          </div>
          <div>
            <dt class="text-muted">
              Sobras
            </dt><dd class="text-success">
              {{ litros(item.sobra) }} L
            </dd>
          </div>
          <div>
            <dt class="text-muted">
              Perdas
            </dt><dd class="text-error">
              {{ litros(item.perda) }} L
            </dd>
          </div>
        </dl>
      </UCard>
    </div>

    <UAlert
      v-if="pendencias"
      :title="`${pendencias} evento(s) não entram nos totais`"
      description="Eventos sem certificado, volume fiscal, saída consolidada ou fechamento permanecem visíveis como pendentes e não são tratados como resultado zero."
      icon="i-lucide-circle-alert"
      color="warning"
      variant="subtle"
    />

    <UCard>
      <template #header>
        <div>
          <h2 class="font-semibold">
            Evolução do resultado líquido
          </h2>
          <p class="text-sm text-muted">
            Cada linha representa um tipo de apuração; os tipos não são somados entre si.
          </p>
        </div>
      </template>
      <SobrasPerdasTrendChart :series="serieMensal" />
    </UCard>

    <UCard>
      <template #header>
        <div class="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
          <div>
            <h2 class="font-semibold">
              Consolidado
            </h2>
            <p class="text-sm text-muted">
              O tipo permanece na chave para impedir a mistura de denominadores.
            </p>
          </div>
          <UFormField label="Agrupar por">
            <USelect
              v-model="dimensao"
              :items="dimensaoItems"
              class="w-52"
            />
          </UFormField>
        </div>
      </template>

      <div class="overflow-x-auto">
        <table class="w-full min-w-[940px] text-sm">
          <thead class="border-b border-default text-left text-muted">
            <tr>
              <th class="px-3 py-2">
                Tipo
              </th><th class="px-3 py-2">
                Agrupamento
              </th>
              <th class="px-3 py-2 text-right">
                Movimentação-base
              </th><th class="px-3 py-2 text-right">
                Sobras
              </th>
              <th class="px-3 py-2 text-right">
                Perdas
              </th><th class="px-3 py-2 text-right">
                Líquido
              </th>
              <th class="px-3 py-2 text-right">
                Percentual
              </th><th class="px-3 py-2 text-right">
                Eventos
              </th>
              <th class="px-3 py-2 text-right">
                Pendências
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in resumoAgrupado"
              :key="item.chave"
              class="border-b border-default/60"
            >
              <td class="px-3 py-2">
                {{ nomeTipoResultado(item.tipo) }}
              </td><td class="px-3 py-2 font-medium">
                {{ item.grupo }}
              </td>
              <td class="px-3 py-2 text-right">
                {{ litros(item.movimentacaoBase) }}
              </td>
              <td class="px-3 py-2 text-right text-success">
                {{ litros(item.sobra) }}
              </td>
              <td class="px-3 py-2 text-right text-error">
                {{ litros(item.perda) }}
              </td>
              <td
                class="px-3 py-2 text-right font-semibold"
                :class="item.liquido < 0 ? 'text-error' : item.liquido > 0 ? 'text-success' : ''"
              >
                {{ litros(item.liquido) }}
              </td>
              <td class="px-3 py-2 text-right">
                {{ percentual(item.percentual) }}
              </td>
              <td class="px-3 py-2 text-right">
                {{ item.eventos }}
              </td><td class="px-3 py-2 text-right">
                {{ item.pendentes }}
              </td>
            </tr>
            <tr v-if="!resumoAgrupado.length">
              <td
                colspan="9"
                class="px-3 py-10 text-center text-muted"
              >
                Nenhum resultado no período.
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UCard>
      <template #header>
        <div>
          <h2 class="font-semibold">
            Eventos e origem dos dados
          </h2>
          <p class="text-sm text-muted">
            Use o detalhe para chegar à ordem, certificado ou CACL que originou o resultado.
          </p>
        </div>
      </template>

      <div class="overflow-x-auto">
        <table class="w-full min-w-[1080px] text-sm">
          <thead class="border-b border-default text-left text-muted">
            <tr>
              <th class="px-3 py-2">
                Data
              </th><th class="px-3 py-2">
                Tipo
              </th><th class="px-3 py-2">
                Base
              </th>
              <th class="px-3 py-2">
                Produto
              </th><th class="px-3 py-2">
                Tanque
              </th><th class="px-3 py-2">
                Referência
              </th><th class="px-3 py-2">
                NF / CACL
              </th>
              <th class="px-3 py-2 text-right">
                Base
              </th><th class="px-3 py-2 text-right">
                Resultado
              </th>
              <th class="px-3 py-2 text-right">
                %
              </th><th class="px-3 py-2">
                Status
              </th><th class="px-3 py-2" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in eventos"
              :key="`${item.tipo_resultado}-${item.evento_id}`"
              class="border-b border-default/60"
            >
              <td class="px-3 py-2">
                {{ dataBr(item.data_operacional) }}
              </td>
              <td class="px-3 py-2">
                {{ nomeTipoResultado(item.tipo_resultado) }}
              </td>
              <td class="px-3 py-2">
                {{ item.terminal_nome || '—' }}
              </td><td class="px-3 py-2">
                {{ item.produto_nome || '—' }}
              </td>
              <td class="px-3 py-2">
                {{ item.tanque_referencia || '—' }}
              </td><td class="px-3 py-2">
                {{ item.referencia }}
              </td>
              <td class="max-w-64 break-words px-3 py-2">
                {{ documentoSobraPerda(item) }}
              </td>
              <td class="px-3 py-2 text-right">
                {{ litros(item.movimentacao_base_litros) }}
              </td>
              <td
                class="px-3 py-2 text-right font-semibold"
                :class="(item.resultado_litros || 0) < 0 ? 'text-error' : (item.resultado_litros || 0) > 0 ? 'text-success' : ''"
              >
                {{ litros(item.resultado_litros) }}
              </td>
              <td class="px-3 py-2 text-right">
                {{ percentual(item.percentual) }}
              </td>
              <td class="px-3 py-2">
                <UBadge
                  :color="statusInfo(item.status).color"
                  variant="subtle"
                >
                  {{ statusInfo(item.status).label }}
                </UBadge>
              </td>
              <td class="px-3 py-2 text-right">
                <UButton
                  v-if="rotaEvento(item)"
                  :to="rotaEvento(item)!"
                  icon="i-lucide-external-link"
                  color="neutral"
                  variant="ghost"
                  size="xs"
                >
                  Abrir
                </UButton>
                <span
                  v-else
                  class="text-xs text-muted"
                >{{ Object.keys(detalhe(item)).length ? 'Sem rota' : '—' }}</span>
              </td>
            </tr>
            <tr v-if="!eventos.length">
              <td
                colspan="12"
                class="px-3 py-10 text-center text-muted"
              >
                Nenhum evento encontrado.
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>
  </div>
</template>
