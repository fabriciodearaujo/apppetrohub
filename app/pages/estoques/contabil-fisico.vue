<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { montarLinhasFiscais, normalizarMovFiscal, type LinhaFiscal, type MovFiscal } from '~/utils/estoqueFiscal'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const dataIni = ref(new Date().toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const empresaId = ref<string | undefined>(
  (route.query.empresa as string) || auth.usuario?.empresaId || undefined
)
const produtoId = ref<string | undefined>()
const carregando = ref(false)
const saldoIniAmb = ref(0)
const saldoIniVinte = ref(0)
const linhas = ref<LinhaFiscal[]>([])
const apuracoes = ref<ApuracaoOperacao[]>([])
const fiscalOpen = ref(false)
const salvandoFiscal = ref(false)
const fiscalEdit = reactive({ movimentacaoId: '', volume20: '' })

type MovConsulta = MovFiscal & {
  ordem_id: string | null
  qtd_faturada_20: number | null
  ordens?: { n_controle: number | null } | null
}

type ApuracaoOperacao = {
  movimentacao_id: string
  data: string
  ordem: number | null
  certificado: number | null
  produto: string
  placa: string
  nota: string
  contabil_20: number | null
  fisico_20: number | null
  diferenca: number | null
}

const { data: empresas } = await useAsyncData('cf-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('cf-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))

const totais = computed(() => {
  const list = linhas.value
  return {
    entAmb: list.reduce((s, l) => s + l.entrada_amb, 0),
    saiAmb: list.reduce((s, l) => s + l.saida_amb, 0),
    ent20: list.reduce((s, l) => s + l.entrada_vinte, 0),
    sai20: list.reduce((s, l) => s + l.saida_vinte, 0),
    fimAmb: list.length ? list[list.length - 1]!.saldo_amb : saldoIniAmb.value,
    fim20: list.length ? list[list.length - 1]!.saldo_vinte : saldoIniVinte.value
  }
})

const totaisApuracao = computed(() => {
  const diferencas = apuracoes.value
    .map(item => item.diferenca)
    .filter((valor): valor is number => valor != null)
  return {
    conciliadas: diferencas.length,
    pendentes: apuracoes.value.length - diferencas.length,
    sobras: diferencas.filter(valor => valor > 0).reduce((soma, valor) => soma + valor, 0),
    perdas: Math.abs(diferencas.filter(valor => valor < 0).reduce((soma, valor) => soma + valor, 0)),
    liquido: diferencas.reduce((soma, valor) => soma + valor, 0)
  }
})

function resultadoApuracao(item: ApuracaoOperacao) {
  if (item.contabil_20 == null) return { label: 'Volume fiscal pendente', color: 'warning' as const }
  if (item.fisico_20 == null) return { label: 'Certificado pendente', color: 'neutral' as const }
  if (item.diferenca == null || item.diferenca === 0) return { label: 'Conferido', color: 'success' as const }
  return item.diferenca > 0
    ? { label: 'Sobra', color: 'success' as const }
    : { label: 'Perda', color: 'error' as const }
}

async function consultar() {
  carregando.value = true
  try {
    let q = client
      .from('movimentacoes')
      .select(`
        id, ordem_id, tipo_op, tipo_mov_orig, tipo_mov_dest,
        qtd_faturada_20,
        entrada_amb, entrada_vinte, saida_amb, saida_vinte,
        data_mov, data_descarga, produto_id, cliente, nota_fiscal, placa,
        empresa_id, filial_id, filial_origem_id, filial_destino_id,
        terminal_orig_id, terminal_dest_id,
        produtos ( nome, nome_dois ),
        ordens ( n_controle )
      `)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: true })
      .limit(2000)

    if (empresaId.value) q = q.eq('empresa_id', empresaId.value)
    if (produtoId.value) q = q.eq('produto_id', produtoId.value)

    const { data, error } = await q
    if (error) throw error

    const movimentos = (data || []) as unknown as MovConsulta[]
    const result = montarLinhasFiscais(movimentos, dataIni.value, dataFim.value)
    saldoIniAmb.value = result.saldoInicialAmb
    saldoIniVinte.value = result.saldoInicialVinte
    linhas.value = result.linhas

    const movimentosPeriodo = movimentos.filter((movimento) => {
      const normalizado = normalizarMovFiscal(movimento)
      return normalizado && normalizado.data >= dataIni.value && normalizado.data <= dataFim.value
    })
    const descargasPeriodo = movimentosPeriodo.filter((movimento) => {
      const normalizado = normalizarMovFiscal(movimento)
      return movimento.tipo_op === 'compra' && normalizado?.sentido === 'entrada'
    })
    const ids = descargasPeriodo.map(item => item.id)
    const analises: Array<{
      movimentacao_id: string | null
      numero_controle: number | null
      origem_20c: number | null
      destino_20c: number | null
    }> = []
    if (ids.length) {
      for (let inicio = 0; inicio < ids.length; inicio += 100) {
        const { data: certificados, error: certificadosError } = await client
          .from('ordens_analises')
          .select('movimentacao_id, numero_controle, origem_20c, destino_20c')
          .in('movimentacao_id', ids.slice(inicio, inicio + 100))
          .eq('status', 'concluida')
        if (certificadosError) throw certificadosError
        analises.push(...(certificados || []))
      }
    }
    const analisePorMovimento = new Map(
      analises.filter(item => item.movimentacao_id).map(item => [item.movimentacao_id!, item])
    )
    apuracoes.value = descargasPeriodo.map((movimento) => {
      const normalizado = normalizarMovFiscal(movimento)!
      const analise = analisePorMovimento.get(movimento.id)
      const fisico = analise?.destino_20c ?? null
      const contabil = movimento.qtd_faturada_20 == null ? null : Number(movimento.qtd_faturada_20)
      const fisicoNumero = fisico == null ? null : Number(fisico)
      return {
        movimentacao_id: movimento.id,
        data: normalizado.data,
        ordem: movimento.ordens?.n_controle ?? null,
        certificado: analise?.numero_controle ?? null,
        produto: movimento.produtos?.nome_dois || movimento.produtos?.nome || '—',
        placa: (movimento.placa || []).join(' / ') || '—',
        nota: movimento.nota_fiscal || '—',
        contabil_20: contabil,
        fisico_20: fisicoNumero,
        diferenca: contabil == null || fisicoNumero == null
          ? null
          : Number((fisicoNumero - contabil).toFixed(3))
      }
    }).sort((a, b) => b.data.localeCompare(a.data))
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    linhas.value = []
    apuracoes.value = []
  } finally {
    carregando.value = false
  }
}

function abrirVolumeFiscal(item: ApuracaoOperacao) {
  fiscalEdit.movimentacaoId = item.movimentacao_id
  fiscalEdit.volume20 = item.contabil_20 == null ? '' : String(item.contabil_20)
  fiscalOpen.value = true
}

async function salvarVolumeFiscal() {
  const volume = Number(fiscalEdit.volume20)
  if (!Number.isFinite(volume) || volume <= 0) {
    toast.add({ title: 'Informe um volume fiscal a 20 °C maior que zero.', color: 'warning' })
    return
  }
  salvandoFiscal.value = true
  try {
    const { error } = await client.rpc('atualizar_volume_fiscal_20', {
      p_movimentacao_id: fiscalEdit.movimentacaoId,
      p_volume_20: volume
    })
    if (error) throw error
    toast.add({ title: 'Volume fiscal a 20 °C atualizado.', color: 'success' })
    fiscalOpen.value = false
    await consultar()
  } catch (error) {
    toast.add({
      title: error instanceof Error ? error.message : 'Não foi possível atualizar o volume fiscal.',
      color: 'error'
    })
  } finally {
    salvandoFiscal.value = false
  }
}

function exportar() {
  downloadCsv(
    stampFilename('contabil_fisico'),
    ['Data', 'Tipo', 'Produto', 'Cliente', 'NF', 'Entrada_20', 'Saida_20', 'Saldo_20'],
    [
      ['', 'saldo_anterior', '', '', '', '', '', saldoIniVinte.value],
      ...linhas.value.map(l => [
        l.data,
        l.tipo,
        l.produto,
        l.cliente,
        l.nota,
        l.entrada_vinte,
        l.saida_vinte,
        l.saldo_vinte
      ])
    ]
  )
}

onMounted(() => consultar())
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Contábil × físico
        </h1>
        <p class="text-sm text-muted mt-1">
          Razão de movimentações com saldo corrente (ambiente e 20 °C).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/estoques"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!linhas.length"
          @click="exportar"
        >
          CSV
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-5 items-end">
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
        <UFormField label="Empresa">
          <USelect
            v-model="empresaId"
            :items="empresaItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="produtoId"
            :items="produtoItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UButton
          :loading="carregando"
          icon="i-lucide-search"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      <UCard>
        <p class="text-xs text-muted">
          Saldo inicial 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(saldoIniVinte) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Entradas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.ent20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.sai20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saldo final 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.fim20) }}
        </p>
      </UCard>
    </div>

    <UCard>
      <div class="mb-4 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 class="font-semibold">
            Sobras e perdas de descargas
          </h2>
          <p class="mt-1 text-sm text-muted">
            Volume recebido a 20 °C menos o volume fiscal informado na nota da descarga.
          </p>
        </div>
        <UBadge
          color="neutral"
          variant="subtle"
        >
          {{ totaisApuracao.conciliadas }} conciliadas · {{ totaisApuracao.pendentes }} pendentes
        </UBadge>
      </div>

      <div class="mb-5 grid gap-3 sm:grid-cols-3">
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Sobras
          </p>
          <p class="text-lg font-semibold tabular-nums text-success">
            {{ litros(totaisApuracao.sobras) }} L
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Perdas
          </p>
          <p class="text-lg font-semibold tabular-nums text-error">
            {{ litros(totaisApuracao.perdas) }} L
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Resultado líquido
          </p>
          <p
            class="text-lg font-semibold tabular-nums"
            :class="totaisApuracao.liquido > 0 ? 'text-success' : totaisApuracao.liquido < 0 ? 'text-error' : ''"
          >
            {{ litros(totaisApuracao.liquido) }} L
          </p>
        </div>
      </div>

      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!apuracoes.length"
        class="text-sm text-muted"
      >
        Nenhuma descarga encontrada no período.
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
                Ordem / certificado
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa / NF
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Contábil 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Físico 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Diferença
              </th>
              <th class="py-2 font-medium">
                Resultado
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="item in apuracoes"
              :key="item.movimentacao_id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ item.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3 whitespace-nowrap">
                #{{ item.ordem ?? '—' }} / #{{ item.certificado ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ item.produto }}
              </td>
              <td class="py-2.5 pr-3">
                <p>{{ item.placa }}</p>
                <p class="text-xs text-muted">
                  NF {{ item.nota }}
                </p>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                <UButton
                  v-if="item.contabil_20 == null"
                  size="xs"
                  variant="soft"
                  color="warning"
                  @click="abrirVolumeFiscal(item)"
                >
                  Informar
                </UButton>
                <button
                  v-else
                  type="button"
                  class="cursor-pointer underline decoration-dotted underline-offset-4"
                  title="Editar volume fiscal"
                  @click="abrirVolumeFiscal(item)"
                >
                  {{ litros(item.contabil_20) }} L
                </button>
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ item.fisico_20 == null ? '—' : `${litros(item.fisico_20)} L` }}
              </td>
              <td
                class="py-2.5 pr-3 text-right font-semibold tabular-nums"
                :class="item.diferenca == null ? 'text-muted' : item.diferenca > 0 ? 'text-success' : item.diferenca < 0 ? 'text-error' : ''"
              >
                {{ item.diferenca == null ? '—' : `${litros(item.diferenca)} L` }}
              </td>
              <td class="py-2.5">
                <UBadge
                  :color="resultadoApuracao(item).color"
                  variant="subtle"
                >
                  {{ resultadoApuracao(item).label }}
                </UBadge>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UCard>
      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!linhas.length"
        class="text-sm text-muted"
      >
        Sem movimentações no período.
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
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Ent. 20
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Sai. 20
              </th>
              <th class="py-2 font-medium text-right">
                Saldo 20
              </th>
            </tr>
          </thead>
          <tbody>
            <tr class="border-b border-default/60 bg-elevated/40">
              <td
                colspan="5"
                class="py-2 pr-3 text-muted"
              >
                Saldo anterior
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 text-right tabular-nums font-medium">
                {{ litros(saldoIniVinte) }}
              </td>
            </tr>
            <tr
              v-for="l in linhas"
              :key="l.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ l.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="l.sentido === 'entrada' ? 'success' : l.sentido === 'saida' ? 'error' : 'neutral'"
                >
                  {{ l.tipo }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ l.produto }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.cliente }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.nota }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ l.entrada_vinte ? litros(l.entrada_vinte) : '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ l.saida_vinte ? litros(l.saida_vinte) : '—' }}
              </td>
              <td class="py-2.5 text-right tabular-nums font-medium">
                {{ litros(l.saldo_vinte) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="fiscalOpen"
      title="Volume fiscal a 20 °C"
      description="Informe o volume da descarga constante na nota fiscal. Esta alteração não modifica o certificado nem o estoque físico."
      :ui="{ content: 'sm:max-w-lg' }"
    >
      <template #body>
        <UFormField
          label="Volume fiscal da descarga a 20 °C (L)"
          required
        >
          <LitrosInput
            v-model="fiscalEdit.volume20"
            class="w-full"
          />
        </UFormField>
      </template>
      <template #footer>
        <div class="flex w-full justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="fiscalOpen = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvandoFiscal"
            @click="salvarVolumeFiscal"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
