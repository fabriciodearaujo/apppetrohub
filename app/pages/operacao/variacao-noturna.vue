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
  caclFechamentoId: string | null
  medicaoNoturnaId: string | null
  abertura20: number | null
  fechamento20: number | null
  entradas20: number
  saidas20: number
  esperado20: number | null
  variacao20: number | null
  horarioAbertura: string | null
  horarioFechamento: string | null
  densidadeObservada: number | null
  temperaturaAmostra: number | null
  alturaFinal: number | null
  temperaturaFinal: number | null
  erroConversao: string | null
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

const leiturasRegistradas = computed(() => linhas.value.filter(linha => linha.medicaoNoturnaId != null))
const leiturasApuradas = computed(() => linhas.value.filter(linha => linha.variacao20 != null))
const variacaoTotal = computed(() => leiturasApuradas.value.reduce((total, linha) => total + (linha.variacao20 ?? 0), 0))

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
    const [anteriores, leituras, tanquesResult] = await Promise.all([
      client.from('cacl').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('tipo', 'verificacao')
        .eq('data', dataNoite.value)
        .eq('status', 'emitido'),
      client.from('medicoes').select('*')
        .eq('terminal_id', terminalId.value)
        .eq('finalidade', 'variacao_noturna')
        .eq('data_referencia', dataNoite.value),
      client.from('tanques').select('id, referencia, produto_id')
        .eq('terminal_id', terminalId.value)
        .order('referencia')
    ])
    if (anteriores.error) throw anteriores.error
    if (leituras.error) throw leituras.error
    if (tanquesResult.error) throw tanquesResult.error

    const fechamentos = (anteriores.data ?? []).filter(cacl => cacl.tanque_id && cacl.volume_20_final != null && cacl.horario_final) as Cacl[]
    const fechamentosMap = new Map(fechamentos.map(cacl => [cacl.tanque_id, cacl]))
    const leiturasMap = new Map((leituras.data ?? []).filter(medicao => medicao.tanque_id).map(medicao => [medicao.tanque_id, medicao as Medicao]))
    const listaTanques = tanquesResult.data ?? []
    const tanquesIds = listaTanques.map(tanque => tanque.id)

    if (!tanquesIds.length) {
      linhas.value = []
      consultado.value = true
      return
    }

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

    const produtoMap = new Map((produtos.value ?? []).map(produto => [produto.id, produto.nome_dois || produto.nome]))

    linhas.value = await Promise.all(listaTanques.map(async (tanque) => {
      const fechamento = fechamentosMap.get(tanque.id)
      const leitura = leiturasMap.get(tanque.id)
      const produtoId = fechamento?.produto_id || tanque.produto_id || leitura?.produto_id || ''
      const produto = produtos.value?.find(item => item.id === produtoId)
      const horarioAbertura = fechamento?.horario_final ?? null
      const horarioFechamento = leitura?.horario ?? null
      const abertura20 = fechamento?.volume_20_final == null ? null : numero(fechamento.volume_20_final)
      let fechamento20: number | null = null
      let erroConversao: string | null = null

      if (leitura && fechamento && produto && leitura.volume_ambiente != null
        && fechamento.temperatura_amostra_final != null && fechamento.densidade_observada_final != null
        && leitura.temperatura_tanque != null) {
        try {
          const correcao = await lookupCacl(
            produtoId,
            fechamento.temperatura_amostra_final,
            fechamento.densidade_observada_final,
            leitura.temperatura_tanque,
            isAlcoolProduto(produto)
          )
          fechamento20 = volume20CaclFromAmb(leitura.volume_ambiente, correcao.fcv)
        } catch (erro) {
          erroConversao = erro instanceof Error ? erro.message : 'Não foi possível converter a leitura.'
        }
      }

      const movimentosNoite = horarioAbertura && horarioFechamento
        ? movimentos.filter(movimento => movimento.tanque_id === tanque.id && ocorreuNaNoite(
            movimento.data_mov,
            dataNoite.value,
            horarioAbertura,
            dataLeituraFinal.value,
            horarioFechamento
          ))
        : []
      const entradas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.entrada_vinte), 0)
      const saidas20 = movimentosNoite.reduce((total, movimento) => total + numero(movimento.saida_vinte), 0)
      const esperado20 = fechamento20 == null || abertura20 == null ? null : abertura20 + entradas20 - saidas20

      return {
        tanqueId: tanque.id,
        tanque: tanque.referencia,
        produto: produtoMap.get(produtoId) || '—',
        produtoId,
        caclFechamentoId: fechamento?.id ?? null,
        medicaoNoturnaId: leitura?.id ?? null,
        abertura20,
        fechamento20,
        entradas20,
        saidas20,
        esperado20,
        variacao20: fechamento20 == null || abertura20 == null ? null : calcularVariacaoNoturna(abertura20, fechamento20, entradas20, saidas20),
        horarioFechamento,
        horarioAbertura,
        densidadeObservada: fechamento?.densidade_observada_final ?? null,
        temperaturaAmostra: fechamento?.temperatura_amostra_final ?? null,
        alturaFinal: leitura?.altura_total_cm ?? null,
        temperaturaFinal: leitura?.temperatura_tanque ?? null,
        erroConversao
      }
    }))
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

  salvando.value = true
  try {
    const arqueacao = await client.rpc('consultar_volume_arqueacao', {
      p_tanque_id: linha.tanqueId,
      p_altura_mm: Number((altura * 10).toFixed(3))
    })
    if (arqueacao.error) throw arqueacao.error
    const ambiente = arqueacao.data?.[0]?.volume_l
    if (ambiente == null) throw new Error('A arqueação não retornou volume para a altura informada.')

    const payload = {
      data: dataLeituraFinal.value,
      data_referencia: dataNoite.value,
      finalidade: 'variacao_noturna',
      horario: form.horario,
      produto_id: linha.produtoId || null,
      tanque_id: linha.tanqueId,
      terminal_id: terminalId.value,
      usuario_id: auth.usuario?.id || null,
      bombeio_id: null,
      altura_total_cm: altura,
      temperatura_tanque: temperatura,
      densidade_observada: null,
      temperatura_amostra: null,
      densidade_20: null,
      fcv: null,
      volume_ambiente: Number(ambiente),
      volume_20: null,
      observacoes: `Leitura bruta final da noite de ${dataBr(dataNoite.value)}; apuração a 20 °C vinculada ao fechamento do CACL quando disponível.`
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
          Registre a leitura da manhã independentemente do CACL. Quando o fechamento do dia anterior estiver emitido, a variação noturna será apurada a 20 °C.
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
      description="O lançamento noturno não cria CACL nem movimentação de estoque. Ele pode ser feito antes da emissão do CACL; somente o comparativo fica pendente. Sua variação não entra nas sobras e perdas do dia."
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
          Tanques do terminal
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Leituras noturnas registradas
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasRegistradas.length }} / {{ linhas.length }}
        </p>
      </UCard>
      <UCard>
        <p class="text-sm text-muted">
          Variação apurada ({{ leiturasApuradas.length }} tanques)
        </p>
        <p class="mt-1 text-2xl font-semibold tabular-nums">
          {{ leiturasApuradas.length ? sinalLitros(variacaoTotal) : '—' }}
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
                {{ linha.abertura20 == null ? 'Aguardando CACL' : `${litros(linha.abertura20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? '—' : `${litros(linha.entradas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? '—' : `${litros(linha.saidas20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right tabular-nums">
                {{ linha.fechamento20 == null ? (linha.medicaoNoturnaId ? 'Aguardando apuração' : 'Pendente') : `${litros(linha.fechamento20)} L` }}
              </td>
              <td class="py-3 pr-3 text-right font-semibold tabular-nums">
                {{ linha.erroConversao || (linha.variacao20 == null ? '—' : sinalLitros(linha.variacao20)) }}
              </td>
              <td class="py-3">
                <div class="flex flex-col gap-1">
                  <NuxtLink
                    v-if="linha.caclFechamentoId"
                    :to="`/operacao/cacl/${linha.caclFechamentoId}`"
                    class="text-primary hover:underline"
                  >CACL de origem</NuxtLink>
                  <span
                    v-else
                    class="text-muted"
                  >Aguardando CACL</span>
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
      title="Sem tanques no terminal"
      description="Não há tanques cadastrados neste terminal para registrar leituras noturnas."
    />

    <UModal
      v-model:open="modalAberto"
      :title="`Leitura final da noite · ${linhaEdicao?.tanque || ''}`"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <p class="text-sm text-muted">
            Manhã de {{ dataBr(dataLeituraFinal) }}. Salve apenas a altura, a temperatura do tanque e o horário. A conversão a 20 °C usa a amostra do fechamento do CACL de {{ dataBr(dataNoite) }} quando ele estiver disponível.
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
          <p
            v-if="linhaEdicao?.densidadeObservada != null"
            class="text-xs text-muted"
          >
            Amostra do CACL: densidade {{ linhaEdicao.densidadeObservada }} kg/L · temperatura {{ linhaEdicao.temperaturaAmostra }} °C.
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
