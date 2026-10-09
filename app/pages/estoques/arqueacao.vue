<script setup lang="ts">
import type { Database, Json } from '~/types/database.types'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

type Tabela = Database['public']['Tables']['tabelas_arqueacao']['Row']
type Ponto = { chave: string, altura: string, volume: string }

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const baseId: string = auth.usuario?.terminalId ?? ''
if (!baseId) throw createError({ statusCode: 403, statusMessage: 'Selecione uma base para consultar as arqueações.' })

const modalAberto = ref(false)
const somenteLeitura = ref(false)
const salvando = ref(false)
const importando = ref(false)
const filtroTanque = ref('')
const pontos = ref<Ponto[]>([])
const consulta = reactive({ tanque_id: '', altura: '', unidade: 'mm', carregando: false })
const resultadoConsulta = ref<Database['public']['Functions']['consultar_volume_arqueacao']['Returns'][number] | null>(null)

const form = reactive({
  tanque_id: '',
  codigo_certificado: '',
  data_emissao: '',
  data_validade: '',
  unidade_origem: 'mm',
  permite_interpolacao: true,
  modo_interpolacao: 'linear',
  ativa: true,
  observacoes: ''
})

const { data: tanques } = await useAsyncData('arqueacao-tanques', async () => {
  const { data, error } = await client
    .from('tanques')
    .select('id, referencia, capacidade, terminal_id, status')
    .eq('terminal_id', baseId)
    .order('referencia')
  if (error) throw error
  return data ?? []
})

const { data: tabelas, pending, refresh } = await useAsyncData('arqueacao-tabelas', async () => {
  const tanqueIds = (tanques.value ?? []).map(tanque => tanque.id)
  if (!tanqueIds.length) return []
  const { data, error } = await client
    .from('tabelas_arqueacao')
    .select('*')
    .in('tanque_id', tanqueIds)
    .order('tanque_id')
    .order('versao', { ascending: false })
  if (error) throw error
  return data ?? []
})

const tanqueItems = computed(() => (tanques.value ?? []).map(t => ({
  label: `${t.referencia} · ${litros(t.capacidade)} L`,
  value: t.id
})))

const tabelasFiltradas = computed(() => (tabelas.value ?? []).filter(t =>
  !filtroTanque.value || t.tanque_id === filtroTanque.value
))

function tanque(tanqueId: string) {
  return tanques.value?.find(item => item.id === tanqueId)
}

function dataBr(data: string | null) {
  if (!data) return '—'
  const [ano, mes, dia] = data.split('-')
  return `${dia}/${mes}/${ano}`
}

function novaChave() {
  return `${Date.now()}-${Math.random().toString(16).slice(2)}`
}

function resetForm(tanqueId = '') {
  Object.assign(form, {
    tanque_id: tanqueId,
    codigo_certificado: '',
    data_emissao: '',
    data_validade: '',
    unidade_origem: 'mm',
    permite_interpolacao: true,
    modo_interpolacao: 'linear',
    ativa: true,
    observacoes: ''
  })
  pontos.value = [
    { chave: novaChave(), altura: '0', volume: '0' },
    { chave: novaChave(), altura: '', volume: '' }
  ]
  somenteLeitura.value = false
}

function novaTabela() {
  resetForm(filtroTanque.value)
  modalAberto.value = true
}

async function carregarPontos(tabelaId: string, unidade: string) {
  const { data, error } = await client
    .from('pontos_arqueacao')
    .select('altura_mm, volume_l')
    .eq('tabela_id', tabelaId)
    .order('altura_mm')
  if (error) throw error
  return (data ?? []).map(p => ({
    chave: novaChave(),
    altura: String(unidade === 'cm' ? Number(p.altura_mm) / 10 : Number(p.altura_mm)),
    volume: String(p.volume_l)
  }))
}

async function abrirTabela(tabela: Tabela, leitura = true) {
  try {
    Object.assign(form, {
      tanque_id: tabela.tanque_id,
      codigo_certificado: tabela.codigo_certificado ?? '',
      data_emissao: tabela.data_emissao ?? '',
      data_validade: tabela.data_validade ?? '',
      unidade_origem: tabela.unidade_origem,
      permite_interpolacao: tabela.permite_interpolacao,
      modo_interpolacao: tabela.modo_interpolacao,
      ativa: tabela.ativa,
      observacoes: tabela.observacoes ?? ''
    })
    pontos.value = await carregarPontos(tabela.id, tabela.unidade_origem)
    somenteLeitura.value = leitura
    modalAberto.value = true
  } catch (error) {
    toast.add({ title: error instanceof Error ? error.message : 'Erro ao carregar tabela', color: 'error' })
  }
}

async function novaVersao(tabela: Tabela) {
  await abrirTabela(tabela, false)
  form.ativa = true
  form.data_emissao = ''
  form.data_validade = ''
  form.codigo_certificado = ''
}

function adicionarPonto() {
  pontos.value.push({ chave: novaChave(), altura: '', volume: '' })
}

function removerPonto(indice: number) {
  if (pontos.value.length <= 2) {
    toast.add({ title: 'A tabela precisa ter pelo menos dois pontos.', color: 'warning' })
    return
  }
  pontos.value.splice(indice, 1)
}

function numero(valor: unknown): number | null {
  if (typeof valor === 'number') return Number.isFinite(valor) ? valor : null
  const texto = String(valor ?? '').trim().replace(/\s/g, '')
  if (!texto) return null
  let normalizado = texto
  if (texto.includes(',')) normalizado = texto.replace(/\./g, '').replace(',', '.')
  const valorNumerico = Number(normalizado)
  return Number.isFinite(valorNumerico) ? valorNumerico : null
}

function pontosValidados() {
  const multiplicador = form.unidade_origem === 'cm' ? 10 : 1
  const lista = pontos.value.map((ponto, indice) => {
    const altura = numero(ponto.altura)
    const volume = numero(ponto.volume)
    if (altura == null || volume == null || altura < 0 || volume < 0) {
      throw new Error(`Revise altura e volume na linha ${indice + 1}.`)
    }
    return {
      altura_mm: Number((altura * multiplicador).toFixed(3)),
      volume_l: Number(volume.toFixed(3))
    }
  }).sort((a, b) => a.altura_mm - b.altura_mm)

  if (lista.length < 2) throw new Error('Informe pelo menos dois pontos.')
  for (let indice = 1; indice < lista.length; indice++) {
    const anterior = lista[indice - 1]!
    const atual = lista[indice]!
    if (atual.altura_mm === anterior.altura_mm) throw new Error(`Altura duplicada: ${atual.altura_mm} mm.`)
    if (atual.volume_l < anterior.volume_l) throw new Error('O volume não pode diminuir quando a altura aumenta.')
  }
  return lista
}

async function importarArquivo(evento: Event) {
  const input = evento.target as HTMLInputElement
  const arquivo = input.files?.[0]
  input.value = ''
  if (!arquivo) return
  importando.value = true
  try {
    const XLSX = await import('xlsx')
    const workbook = XLSX.read(await arquivo.arrayBuffer(), { type: 'array' })
    const primeiraAba = workbook.SheetNames[0]
    if (!primeiraAba) throw new Error('O arquivo não possui planilhas.')
    const sheet = workbook.Sheets[primeiraAba]
    if (!sheet) throw new Error('Não foi possível ler a primeira planilha.')
    const linhas = XLSX.utils.sheet_to_json<unknown[]>(sheet, { header: 1, raw: true, defval: null })

    let colunaAltura = -1
    let colunaVolume = -1
    let inicioDados = 0
    for (let linha = 0; linha < Math.min(linhas.length, 30); linha++) {
      const celulas = linhas[linha] ?? []
      for (let coluna = 0; coluna < celulas.length; coluna++) {
        const titulo = String(celulas[coluna] ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
        if (colunaAltura < 0 && /(altura|nivel|medida|regua)/.test(titulo)) colunaAltura = coluna
        if (colunaVolume < 0 && /(volume|litros|capacidade)/.test(titulo)) colunaVolume = coluna
      }
      if (colunaAltura >= 0 && colunaVolume >= 0) {
        inicioDados = linha + 1
        break
      }
    }

    if (colunaAltura < 0 || colunaVolume < 0) {
      colunaAltura = 0
      colunaVolume = 1
      inicioDados = 0
    }

    const importados: Ponto[] = []
    for (let linha = inicioDados; linha < linhas.length; linha++) {
      const celulas = linhas[linha] ?? []
      const altura = numero(celulas[colunaAltura])
      const volume = numero(celulas[colunaVolume])
      if (altura == null || volume == null) continue
      importados.push({ chave: novaChave(), altura: String(altura), volume: String(volume) })
    }

    if (importados.length < 2) throw new Error('Não encontrei ao menos duas linhas com altura e volume.')
    pontos.value = importados
    pontosValidados()
    toast.add({ title: `${importados.length} pontos importados`, description: `Aba: ${primeiraAba}`, color: 'success' })
  } catch (error) {
    toast.add({ title: 'Falha na importação', description: error instanceof Error ? error.message : String(error), color: 'error' })
  } finally {
    importando.value = false
  }
}

async function salvar() {
  if (!form.tanque_id || !tanque(form.tanque_id)) {
    toast.add({ title: 'Selecione um tanque da base ativa.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const lista = pontosValidados()
    const { error } = await client.rpc('salvar_tabela_arqueacao', {
      p_tabela_id: null,
      p_tanque_id: form.tanque_id,
      p_codigo_certificado: form.codigo_certificado.trim() || null,
      p_data_emissao: form.data_emissao || null,
      p_data_validade: form.data_validade || null,
      p_unidade_origem: form.unidade_origem,
      p_permite_interpolacao: form.permite_interpolacao,
      p_modo_interpolacao: form.modo_interpolacao,
      p_ativa: form.ativa,
      p_observacoes: form.observacoes.trim() || null,
      p_pontos: lista as unknown as Json
    })
    if (error) throw error
    toast.add({ title: 'Tabela de arqueação cadastrada', description: 'Uma nova versão foi preservada no histórico.', color: 'success' })
    modalAberto.value = false
    await refresh()
  } catch (error) {
    toast.add({ title: 'Não foi possível salvar', description: error instanceof Error ? error.message : String(error), color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function ativar(tabela: Tabela) {
  if (!tanque(tabela.tanque_id)) {
    toast.add({ title: 'A tabela não pertence à base ativa.', color: 'warning' })
    return
  }
  try {
    const dados = await carregarPontos(tabela.id, 'mm')
    const lista = dados.map(p => ({ altura_mm: Number(p.altura), volume_l: Number(p.volume) }))
    const { error } = await client.rpc('salvar_tabela_arqueacao', {
      p_tabela_id: tabela.id,
      p_tanque_id: tabela.tanque_id,
      p_codigo_certificado: tabela.codigo_certificado,
      p_data_emissao: tabela.data_emissao,
      p_data_validade: tabela.data_validade,
      p_unidade_origem: tabela.unidade_origem,
      p_permite_interpolacao: tabela.permite_interpolacao,
      p_modo_interpolacao: tabela.modo_interpolacao,
      p_ativa: true,
      p_observacoes: tabela.observacoes,
      p_pontos: lista as unknown as Json
    })
    if (error) throw error
    toast.add({ title: `Versão ${tabela.versao} ativada`, color: 'success' })
    await refresh()
  } catch (error) {
    toast.add({ title: error instanceof Error ? error.message : 'Erro ao ativar versão', color: 'error' })
  }
}

async function consultar() {
  const altura = numero(consulta.altura)
  if (!consulta.tanque_id || !tanque(consulta.tanque_id) || altura == null) {
    toast.add({ title: 'Selecione um tanque da base ativa e informe a altura.', color: 'warning' })
    return
  }
  consulta.carregando = true
  resultadoConsulta.value = null
  try {
    const { data, error } = await client.rpc('consultar_volume_arqueacao', {
      p_tanque_id: consulta.tanque_id,
      p_altura_mm: consulta.unidade === 'cm' ? altura * 10 : altura
    })
    if (error) throw error
    resultadoConsulta.value = data?.[0] ?? null
  } catch (error) {
    toast.add({ title: 'Consulta não realizada', description: error instanceof Error ? error.message : String(error), color: 'error' })
  } finally {
    consulta.carregando = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Tabelas de arqueação
        </h1>
        <p class="mt-1 text-sm text-muted">
          Cadastre as curvas oficiais de altura × volume ambiente de cada tanque.
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <UButton
          to="/sessoes/operacao"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="novaTabela"
        >
          Nova tabela
        </UButton>
      </div>
    </div>

    <UAlert
      color="info"
      variant="subtle"
      icon="i-lucide-info"
      title="Integrado ao CACL"
      description="Ao informar a altura do tanque no CACL, o volume ambiente é preenchido automaticamente pela versão ativa desta tabela."
    />

    <UCard>
      <template #header>
        <div>
          <h2 class="font-semibold">
            Consulta de conferência
          </h2>
          <p class="text-sm text-muted">
            Teste uma altura usando a versão ativa do tanque.
          </p>
        </div>
      </template>
      <div class="grid gap-4 md:grid-cols-[minmax(0,1fr)_minmax(0,220px)_120px_auto] md:items-end">
        <UFormField label="Tanque">
          <USelect
            v-model="consulta.tanque_id"
            :items="tanqueItems"
            value-key="value"
            label-key="label"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Altura medida">
          <UInput
            v-model="consulta.altura"
            inputmode="decimal"
            class="w-full"
            placeholder="Ex.: 1250"
          />
        </UFormField>
        <UFormField label="Unidade">
          <USelect
            v-model="consulta.unidade"
            :items="[{ label: 'mm', value: 'mm' }, { label: 'cm', value: 'cm' }]"
            value-key="value"
            class="w-full"
          />
        </UFormField>
        <UButton
          :loading="consulta.carregando"
          icon="i-lucide-search"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
      <div
        v-if="resultadoConsulta"
        class="mt-4 rounded-lg border border-success/30 bg-success/5 p-4"
      >
        <p class="text-sm text-muted">
          Volume ambiente encontrado
        </p>
        <p class="text-2xl font-semibold tabular-nums text-success">
          {{ litros(resultadoConsulta.volume_l) }} L
        </p>
        <p class="mt-1 text-xs text-muted">
          Versão {{ resultadoConsulta.versao }} ·
          {{ resultadoConsulta.exato ? 'ponto exato' : `interpolado entre ${resultadoConsulta.altura_inferior_mm} e ${resultadoConsulta.altura_superior_mm} mm` }}
        </p>
      </div>
    </UCard>

    <div class="flex flex-wrap items-end justify-between gap-3">
      <UFormField
        label="Filtrar por tanque"
        class="w-full max-w-sm"
      >
        <USelect
          v-model="filtroTanque"
          :items="[{ label: 'Todos os tanques', value: '' }, ...tanqueItems]"
          value-key="value"
          label-key="label"
          class="w-full"
        />
      </UFormField>
      <p class="text-sm text-muted">
        {{ tabelasFiltradas.length }} versão(ões)
      </p>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>
    <div
      v-else
      class="overflow-hidden rounded-xl border border-default"
    >
      <div class="overflow-x-auto">
        <table class="w-full min-w-[900px] text-sm">
          <thead class="bg-elevated/70 text-left text-xs uppercase tracking-wide text-muted">
            <tr>
              <th class="px-4 py-3">
                Tanque
              </th>
              <th class="px-4 py-3">
                Versão
              </th>
              <th class="px-4 py-3">
                Certificado
              </th>
              <th class="px-4 py-3">
                Emissão
              </th>
              <th class="px-4 py-3">
                Validade
              </th>
              <th class="px-4 py-3">
                Interpolação
              </th>
              <th class="px-4 py-3">
                Situação
              </th>
              <th class="px-4 py-3 text-right">
                Ações
              </th>
            </tr>
          </thead>
          <tbody class="divide-y divide-default">
            <tr
              v-for="tabela in tabelasFiltradas"
              :key="tabela.id"
              class="bg-default hover:bg-elevated/30"
            >
              <td class="px-4 py-3 font-medium">
                {{ tanque(tabela.tanque_id)?.referencia || '—' }}
              </td>
              <td class="px-4 py-3 tabular-nums">
                {{ tabela.versao }}
              </td>
              <td class="px-4 py-3">
                {{ tabela.codigo_certificado || '—' }}
              </td>
              <td class="px-4 py-3">
                {{ dataBr(tabela.data_emissao) }}
              </td>
              <td class="px-4 py-3">
                {{ dataBr(tabela.data_validade) }}
              </td>
              <td class="px-4 py-3">
                {{ !tabela.permite_interpolacao ? 'Somente pontos exatos' : tabela.modo_interpolacao === 'inmetro_mm' ? 'INMETRO por mm' : 'Linear' }}
              </td>
              <td class="px-4 py-3">
                <UBadge
                  :color="tabela.ativa ? 'success' : 'neutral'"
                  variant="subtle"
                >
                  {{ tabela.ativa ? 'Ativa' : 'Histórica' }}
                </UBadge>
              </td>
              <td class="px-4 py-3">
                <div class="flex justify-end gap-1">
                  <UButton
                    size="sm"
                    variant="ghost"
                    color="neutral"
                    icon="i-lucide-eye"
                    @click="abrirTabela(tabela)"
                  />
                  <UButton
                    size="sm"
                    variant="soft"
                    icon="i-lucide-copy-plus"
                    @click="novaVersao(tabela)"
                  >
                    Nova versão
                  </UButton>
                  <UButton
                    v-if="!tabela.ativa"
                    size="sm"
                    variant="ghost"
                    color="success"
                    @click="ativar(tabela)"
                  >
                    Ativar
                  </UButton>
                </div>
              </td>
            </tr>
            <tr v-if="!tabelasFiltradas.length">
              <td
                colspan="8"
                class="px-4 py-10 text-center text-muted"
              >
                Nenhuma tabela de arqueação cadastrada.
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>

    <UModal
      v-model:open="modalAberto"
      :ui="{ content: 'sm:max-w-[96vw] lg:max-w-7xl max-h-[92vh]' }"
      :title="somenteLeitura ? 'Consultar tabela de arqueação' : 'Cadastrar nova versão'"
      description="Os pontos são armazenados internamente em milímetros e litros."
    >
      <template #body>
        <div class="flex flex-col gap-5">
          <div class="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
            <UFormField
              label="Tanque"
              required
              class="lg:col-span-2"
            >
              <USelect
                v-model="form.tanque_id"
                :disabled="somenteLeitura"
                :items="tanqueItems"
                value-key="value"
                label-key="label"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Certificado / identificação">
              <UInput
                v-model="form.codigo_certificado"
                :disabled="somenteLeitura"
                class="w-full"
                placeholder="Ex.: CERT-2026-001"
              />
            </UFormField>
            <UFormField label="Unidade do arquivo">
              <USelect
                v-model="form.unidade_origem"
                :disabled="somenteLeitura"
                :items="[{ label: 'Milímetros (mm)', value: 'mm' }, { label: 'Centímetros (cm)', value: 'cm' }]"
                value-key="value"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Data de emissão">
              <UInput
                v-model="form.data_emissao"
                :disabled="somenteLeitura"
                type="date"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Validade">
              <UInput
                v-model="form.data_validade"
                :disabled="somenteLeitura"
                type="date"
                class="w-full"
              />
            </UFormField>
            <div class="flex items-center pt-6">
              <UCheckbox
                v-model="form.permite_interpolacao"
                :disabled="somenteLeitura"
                label="Permitir interpolação entre pontos"
              />
            </div>
            <UFormField label="Método de interpolação">
              <USelect
                v-model="form.modo_interpolacao"
                :disabled="somenteLeitura || !form.permite_interpolacao"
                :items="[
                  { label: 'Linear decimal', value: 'linear' },
                  { label: 'Tabela INMETRO por mm', value: 'inmetro_mm' }
                ]"
                value-key="value"
                class="w-full"
              />
            </UFormField>
            <div class="flex items-center pt-6">
              <UCheckbox
                v-model="form.ativa"
                :disabled="somenteLeitura"
                label="Ativar ao salvar"
              />
            </div>
          </div>

          <UFormField label="Observações">
            <UTextarea
              v-model="form.observacoes"
              :disabled="somenteLeitura"
              class="w-full"
              :rows="2"
            />
          </UFormField>

          <div
            v-if="!somenteLeitura"
            class="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-default bg-elevated/30 p-3"
          >
            <div>
              <p class="font-medium">
                Importar Excel ou CSV
              </p>
              <p class="text-xs text-muted">
                O sistema procura colunas com “altura/nível” e “volume/litros”. Confira a unidade antes de salvar.
              </p>
            </div>
            <label class="inline-flex cursor-pointer items-center gap-2 rounded-md bg-primary px-3 py-2 text-sm font-medium text-inverted hover:bg-primary/90">
              <UIcon
                name="i-lucide-file-up"
                class="size-4"
              />
              {{ importando ? 'Importando…' : 'Selecionar arquivo' }}
              <input
                type="file"
                accept=".xlsx,.xls,.csv"
                class="hidden"
                :disabled="importando"
                @change="importarArquivo"
              >
            </label>
          </div>

          <div class="overflow-hidden rounded-lg border border-default">
            <div class="flex items-center justify-between gap-3 border-b border-default bg-elevated/50 px-4 py-3">
              <div>
                <h3 class="font-semibold">
                  Pontos da curva
                </h3>
                <p class="text-xs text-muted">
                  {{ pontos.length }} pontos · altura em {{ form.unidade_origem }} · volume ambiente em litros
                </p>
              </div>
              <UButton
                v-if="!somenteLeitura"
                size="sm"
                variant="soft"
                icon="i-lucide-plus"
                @click="adicionarPonto"
              >
                Adicionar linha
              </UButton>
            </div>
            <div class="max-h-[42vh] overflow-auto">
              <table class="w-full min-w-[620px] text-sm">
                <thead class="sticky top-0 z-10 bg-elevated text-left text-xs uppercase text-muted">
                  <tr>
                    <th class="w-20 px-4 py-2">
                      Linha
                    </th>
                    <th class="px-4 py-2">
                      Altura ({{ form.unidade_origem }})
                    </th>
                    <th class="px-4 py-2">
                      Volume ambiente (L)
                    </th>
                    <th
                      v-if="!somenteLeitura"
                      class="w-16 px-4 py-2"
                    />
                  </tr>
                </thead>
                <tbody class="divide-y divide-default">
                  <tr
                    v-for="(ponto, indice) in pontos"
                    :key="ponto.chave"
                  >
                    <td class="px-4 py-2 text-muted tabular-nums">
                      {{ indice + 1 }}
                    </td>
                    <td class="px-4 py-2">
                      <UInput
                        v-model="ponto.altura"
                        :disabled="somenteLeitura"
                        inputmode="decimal"
                        class="w-full"
                      />
                    </td>
                    <td class="px-4 py-2">
                      <LitrosInput
                        v-model="ponto.volume"
                        :disabled="somenteLeitura"
                        class="w-full"
                      />
                    </td>
                    <td
                      v-if="!somenteLeitura"
                      class="px-4 py-2"
                    >
                      <UButton
                        variant="ghost"
                        color="error"
                        icon="i-lucide-trash-2"
                        aria-label="Remover ponto"
                        @click="removerPonto(indice)"
                      />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
        </div>
      </template>
      <template #footer>
        <div class="flex w-full justify-end gap-2">
          <UButton
            variant="ghost"
            color="neutral"
            @click="modalAberto = false"
          >
            {{ somenteLeitura ? 'Fechar' : 'Cancelar' }}
          </UButton>
          <UButton
            v-if="!somenteLeitura"
            :loading="salvando"
            icon="i-lucide-save"
            @click="salvar"
          >
            Salvar nova versão
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
