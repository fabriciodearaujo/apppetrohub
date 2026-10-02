<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { isAlcoolProduto, volume20CaclFromAmb } from '~/utils/conversao'
import { litros } from '~/utils/estoque'
import { dataBr, numOrNull } from '~/utils/operacao'
import {
  calcularVariacaoNoturna,
  dataHoraSaoPaulo,
  deslocarDataISO,
  ocorreuNaNoite
} from '~/utils/variacaoNoturna'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { lookupCacl } = useConversao()

type Cacl = Database['public']['Tables']['cacl']['Row']
type Medicao = Database['public']['Tables']['medicoes']['Row']
type Movimento = Pick<Database['public']['Tables']['movimentacoes_tanque']['Row'],
  'tanque_id' | 'data_mov' | 'entrada_vinte' | 'saida_vinte'>

type Linha = {
  tanqueId: string
  tanque: string
  produto: string
  produtoId: string
  caclFechamentoId: string
  medicaoNoturnaId: string | null
  abertura20: number
  fechamento20: number | null
  entradas20: number
  saidas20: number
  esperado20: number | null
  variacao20: number | null
  horarioAbertura: string
  horarioFechamento: string | null
  densidadeObservada: number | null
  temperaturaAmostra: number | null
  alturaFinal: number | null
  temperaturaFinal: number | null
}

const dataNoite = ref(deslocarDataISO(dataHoraSaoPaulo(new Date().toISOString()).slice(0, 10), -1))
const dataLeituraFinal = computed(() => deslocarDataISO(dataNoite.value, 1))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const carregando = ref(false)
const salvando = ref(false)
const linhas = ref<Linha[]>([])
const consultado = ref(false)
const modalAberto = ref(false)
const linhaEdicao = ref<Linha | null>(null)
const form = reactive({ altura: '', temperatura: '', horario: '06:00' })

const { data: terminais } = await useAsyncData('variacao-noturna-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const terminalItems = computed(() => (terminais.value ?? [])
  .filter(terminal => terminal.ativo)
  .map(terminal => ({ label: terminal.nome, value: terminal.id })))

const { data: produtos } = await useAsyncData('variacao-noturna-produtos', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, tabela_alcool')
  if (error) throw error
  return data
})

const leiturasDisponiveis = computed(() => linhas.value.filter(linha => linha.variacao20 != null))
const variacaoTotal = computed(() => leiturasDisponiveis.value.reduce((total, linha) => total + (linha.variacao20 ?? 0), 0))

function numero(valor: number | null | undefined): number {
  return Number(valor ?? 0)
}

function sinalLitros(valor: number): string {
  return `${valor > 0 ? '+' : ''}${litros(valor)} L`
}

async function consultar() {
  if (!terminalId.value || !dataNoite.value) {
    toast.add({ title: 'Selecione o terminal e a data da noite.', color: 'warning' })
    return
  }

  carregando.value = true
  consultado.value = false
  try {
    const [anteriores, leituras] = await Promise.all([
      client.from('cacl').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('tipo', 'verificacao')
        .eq('data', dataNoite.value)
        .eq('status', 'emitido'),
      client.from('medicoes').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('finalidade', 'variacao_noturna')
        .eq('data_referencia', dataNoite.value)
    ])
    if (anteriores.error) throw anteriores.error
    if (leituras.error) throw leituras.error

    const fechamentos = (anteriores.data ?? []).filter(cacl => cacl.tanque_id && cacl.volume_20_final != null && cacl.horario_final) as Cacl[]
    const leiturasMap = new Map((leituras.data ?? []).filter(medicao => medicao.tanque_id).map(medicao => [medicao.tanque_id, medicao as Medicao]))
    const tanquesIds = [...new Set(fechamentos.map(cacl => cacl.tanque_id).filter((id): id is string => !!id))]

    if (!tanquesIds.length) {
      linhas.value = []
      consultado.value = true
      return
    }

    const tanquesResult = await client.from('tanques').select('id, referencia').in('id', tanquesIds)
    if (tanquesResult.error) throw tanquesResult.error

    const movimentos: Movimento[] = []
    const limiteFim = `${deslocarDataISO(dataLeituraFinal.value, 1)}T12:00:00Z`
    for (let pagina = 0; ; pagina++) {
      const { data, error } = await client.from('movimentacoes_tanque')
        .select('tanque_id, data_mov, entrada_vinte, saida_vinte')
        .eq('terminal_id', terminalId.value)
        .is('cacl_id', null)
        .in('tanque_id', tanquesIds)
        .gte('data_mov', `${dataNoite.value}T00:00:00Z`)
        .lt('data_mov', limiteFim)
        .order('data_mov')
        .range(pagina * 1000, pagina * 1000 + 999)
      if (error) throw error
      movimentos.push(...(data ?? []))
      if (!data || data.length < 1000) break
    }

    const tanqueMap = new Map((tanquesResult.data ?? []).map(tanque => [tanque.id, tanque.referencia]))
    const produtoMap = new Map((produtos.value ?? []).map(produto => [produto.id, produto.nome_dois || produto.nome]))

    linhas.value = fechamentos.map((fechamento) => {
      const leitura = leiturasMap.get(fechamento.tanque_id)
      const horarioAbertura = fechamento.horario_final!
      const horarioFechamento = leitura?.horario ?? null
      const fechamento20 = leitura?.volume_20 == null || !horarioFechamento
        ? null
        : numero(leitura.volume_20)
      const movimentosNoite = horarioFechamento
        ? movimentos.filter(movimento => movimento.tanque_id === fechamento.tanque_id && ocorreuNaNoite(
            movimento.data_mov,
            dataNoite.value,
            horarioAbertura,
            dataLeituraFinal.value,
            horarioFechamento
          ))
        : []
      const entradas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.entrada_vinte), 0)
      const saidas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.saida_vinte), 0)
      const abertura20 = numero(fechamento.volume_20_final)
      const esperado20 = fechamento20 == null ? null : abertura20 + entradas20 - saidas20

      return {
        tanqueId: fechamento.tanque_id!,
        tanque: tanqueMap.get(fechamento.tanque_id!) || '—',
        produto: produtoMap.get(fechamento.produto_id || '') || '—',
        produtoId: fechamento.produto_id || '',
        caclFechamentoId: fechamento.id,
        medicaoNoturnaId: leitura?.id ?? null,
        abertura20,
        fechamento20,
        entradas20,
        saidas20,
        esperado20,
        variacao20: fechamento20 == null ? null : calcularVariacaoNoturna(abertura20, fechamento20, entradas20, saidas20),
        horarioFechamento,
        horarioAbertura,
        densidadeObservada: fechamento.densidade_observada_final,
        temperaturaAmostra: fechamento.temperatura_amostra_final,
        alturaFinal: leitura?.altura_total_cm ?? null,
        temperaturaFinal: leitura?.temperatura_tanque ?? null
      }
    }).sort((a, b) => a.tanque.localeCompare(b.tanque))
    consultado.value = true
  } catch (erro) {
    linhas.value = []
    toast.add({ title: erro instanceof Error ? erro.message : 'Não foi possível consultar as leituras noturnas.', color: 'error' })
  } finally {
    carregando.value = false
  }
}

function abrirLeitura(linha: Linha) {
  linhaEdicao.value = linha
  form.altura = linha.alturaFinal == null ? '' : String(linha.alturaFinal)
  form.temperatura = linha.temperaturaFinal == null ? '' : String(linha.temperaturaFinal)
  form.horario = linha.horarioFechamento?.slice(0, 5) || '06:00'
  modalAberto.value = true
}

async function salvarLeitura() {
  const linha = linhaEdicao.value
  const altura = numOrNull(form.altura.replace(',', '.'))
  const temperatura = numOrNull(form.temperatura.replace(',', '.'))
  if (!linha || !terminalId.value || altura == null || altura < 0 || temperatura == null || !form.horario) {
    toast.add({ title: 'Informe altura, temperatura do tanque e horário válidos.', color: 'warning' })
    return
  }
  if (!linha.produtoId || linha.densidadeObservada == null || linha.temperaturaAmostra == null) {
    toast.add({ title: 'O fechamento do CACL precisa conter produto, densidade e temperatura da amostra.', color: 'warning' })
    return
  }
  const produto = produtos.value?.find(item => item.id === linha.produtoId)
  if (!produto) {
    toast.add({ title: 'Produto do tanque não encontrado.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const arqueacao = await client.rpc('consultar_volume_arqueacao', {
      p_tanque_id: linha.tanqueId,
      p_altura_mm: Number((altura * 10).toFixed(3))
    })
    if (arqueacao.error) throw arqueacao.error
    const ambiente = arqueacao.data?.[0]?.volume_l
    if (ambiente == null) throw new Error('A arqueação não retornou volume para a altura informada.')

    const correcao = await lookupCacl(
      linha.produtoId,
      linha.temperaturaAmostra,
      linha.densidadeObservada,
      temperatura,
      isAlcoolProduto(produto)
    )
    const payload = {
      data: dataLeituraFinal.value,
      data_referencia: dataNoite.value,
      finalidade: 'variacao_noturna',
      horario: form.horario,
      produto_id: linha.produtoId,
      tanque_id: linha.tanqueId,
      terminal_id: terminalId.value,
      usuario_id: auth.usuario?.id || null,
      bombeio_id: null,
      altura_total_cm: altura,
      temperatura_tanque: temperatura,
      densidade_observada: linha.densidadeObservada,
      temperatura_amostra: linha.temperaturaAmostra,
      densidade_20: correcao.dens20,
      fcv: correcao.fcv,
      volume_ambiente: Number(ambiente),
      volume_20: volume20CaclFromAmb(Number(ambiente), correcao.fcv),
      observacoes: `Leitura final da noite de ${dataBr(dataNoite.value)}. Densidade e temperatura da amostra reutilizadas do fechamento do CACL.`
    }
    const resultado = linha.medicaoNoturnaId
      ? await client.from('medicoes').update(payload).eq('id', linha.medicaoNoturnaId)
      : await client.from('medicoes').insert(payload)
    if (resultado.error) throw resultado.error
    modalAberto.value = false
    toast.add({ title: `Leitura noturna do ${linha.tanque} registrada.`, color: 'success' })
    await consultar()
  } catch (erro) {
    toast.add({ title: erro instanceof Error ? erro.message : 'Não foi possível registrar a leitura noturna.', color: 'error' })
  } finally {
    salvando.value = false
  }
}

onMounted(() => {
  if (!terminalId.value && terminais.value?.[0]) terminalId.value = terminais.value[0].id
  if (terminalId.value) consultar()
})
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Variação noturna dos tanques
        </h1>
        <p class="mt-1 text-sm text-muted">
          Fechamento do CACL como abertura da noite × leitura da manhã seguinte como fechamento da noite, a 20 °C.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <UButton
          to="/operacao/cacl"
          variant="soft"
          color="neutral"
          icon="i-lucide-clipboard-list"
        >
          Ver CACL
        </UButton>
        <UButton
          to="/operacao/resultados"
          variant="ghost"
          color="neutral"
          icon="i-lucide-chart-no-axes-combined"
        >
          Sobras e perdas do dia
        </UButton>
      </div>
    </div>

    <UAlert
      color="info"
      variant="soft"
      icon="i-lucide-moon"
      title="Indicador de comportamento noturno"
      description="A leitura final da noite é independente da abertura do próximo CACL. Sua variação não é somada ao resultado diário ou mensal de sobras e perdas."
    />

    <UCard>
      <div class="grid gap-3 sm:grid-cols-3 sm:items-end">
        <UFormField label="Data da noite">
          <UInput
            v-model="dataNoite"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Selecione"
            class="w-full"
          />
        </UFormField>
        <UButton
          icon="i-lucide-search"
          :loading="carregando"
          class="justify-center"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div
      v-if="consultado && linhas.length"
      class="grid gap-3 sm:grid-cols-3"
    >
      <UCard>
        <p class="text-sm text-muted">
          Tanques com CACL fechado
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Fechamentos noturnos registrados
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasDisponiveis.length }} / {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Variação líquida observada
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasDisponiveis.length ? sinalLitros(variacaoTotal) : '—' }}
        </p>
      </UCard>
    </div>

    <UCard v-if="consultado && linhas.length">
      <p class="mb-4 text-sm text-muted">
        Variação = fechamento medido da noite − (abertura da noite + entradas − saídas). Noite de {{ dataBr(dataNoite) }} para {{ dataBr(dataLeituraFinal) }}.
      </p>
      <div class="overflow-x-auto">
        <table class="w-full min-w-[850px] text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Abertura da noite 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Entradas noite
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Saídas noite
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Fechamento da noite 20 °C
              </th>
              <th class="py-2 pr-3 text-right font-medium">
                Variação
              </th>
              <th class="py-2 font-medium">
                Ações
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="linha in linhas"
              :key="linha.tanqueId"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ linha.tanque }}
              </td>
              <td class="py-3 pr-3">
                {{ linha.produto }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ litros(linha.abertura20) }} L
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? '—' : `${litros(linha.entradas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? '—' : `${litros(linha.saidas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? 'Pendente' : `${litros(linha.fechamento20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right font-semibold tabular-nums">
                {{ linha.variacao20 == null ? '—' : sinalLitros(linha.variacao20) }}
              </td>
              <td class="py-3">
                <div class="flex flex-col gap-1">
                  <NuxtLink
                    :to="`/operacao/cacl/${linha.caclFechamentoId}`"
                    class="text-primary hover:underline"
                  >CACL de origem</NuxtLink>
                  <UButton
                    size="xs"
                    variant="soft"
                    icon="i-lucide-ruler"
                    @click="abrirLeitura(linha)"
                  >
                    {{ linha.medicaoNoturnaId ? 'Editar leitura final' : 'Registrar leitura final' }}
                  </UButton>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UAlert
      v-else-if="consultado && !linhas.length"
      color="neutral"
      variant="soft"
      title="Sem CACL de origem"
      description="Não há CACL emitido para os tanques deste terminal na data da noite selecionada."
    />

    <UModal
      v-model:open="modalAberto"
      :title="`Leitura final da noite · ${linhaEdicao?.tanque || ''}`"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <p class="text-sm text-muted">
            Manhã de {{ dataBr(dataLeituraFinal) }}. A densidade observada e a temperatura da amostra são reutilizadas do fechamento do CACL de {{ dataBr(dataNoite) }}.
          </p>
          <div class="grid gap-3 sm:grid-cols-3">
            <UFormField
              label="Altura (cm)"
              required
            >
              <UInput
                v-model="form.altura"
                inputmode="decimal"
                placeholder="Ex.: 469,1"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Temp. tanque (°C)"
              required
            >
              <UInput
                v-model="form.temperatura"
                inputmode="decimal"
                placeholder="Ex.: 34"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Horário"
              required
            >
              <UInput
                v-model="form.horario"
                type="time"
                class="w-full"
              />
            </UFormField>
          </div>
          <p class="text-xs text-muted">
            Amostra: densidade {{ linhaEdicao?.densidadeObservada ?? '—' }} kg/L · temperatura {{ linhaEdicao?.temperaturaAmostra ?? '—' }} °C.
          </p>
          <div class="flex justify-end gap-2">
            <UButton
              color="neutral"
              variant="ghost"
              @click="modalAberto = false"
            >
              Cancelar
            </UButton>
            <UButton
              :loading="salvando"
              @click="salvarLeitura"
            >
              Salvar leitura
            </UButton>
          </div>
        </div>
      </template>
    </UModal>
  </div>
</template>
