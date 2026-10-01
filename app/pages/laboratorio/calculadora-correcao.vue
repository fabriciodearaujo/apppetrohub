<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { lerDadosLaboratoriais, numeroLaboratorial } from '~/utils/medicaoCompartimentos'
import { volume20FromAmb } from '~/utils/conversao'
import { mensagemDeErro } from '~/utils/erroApi'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const { lookupAlcool, lookupPetroleoDetalhado } = useConversao()

const { data: produtos, error: erroProdutos } = await useAsyncData('calculadora-correcao-produtos', async () => {
  const { data, error } = await client.from('produtos')
    .select('id, nome, ativo, tabela_alcool')
    .eq('ativo', true)
    .order('nome')
  if (error) throw error
  return data
})

const produtoItems = computed(() => (produtos.value ?? []).map(produto => ({
  label: produto.nome,
  value: produto.id
})))

const form = reactive({
  produtoId: undefined as string | undefined,
  tempAmostra: '',
  densidadeObs: '',
  tempCt: '',
  volumeAmbiente: ''
})

type Resultado = {
  produto: string
  tempAmostra: number
  densidadeObs: number
  dens20: number
  densidadeTabela: number
  tempCt: number
  fcv: number
  volumeAmbiente: number | null
  volume20: number | null
  alcool: boolean
  densidadeCt: number | null
  grauInpm: number | null
  grauGl: number | null
  fonte: string
}

const resultado = ref<Resultado | null>(null)
const erro = ref('')
const calculando = ref(false)
let consultaAtual = 0

watch(form, () => {
  consultaAtual++
  resultado.value = null
  erro.value = ''
  calculando.value = false
})

function limpar() {
  form.produtoId = undefined
  form.tempAmostra = ''
  form.densidadeObs = ''
  form.tempCt = ''
  form.volumeAmbiente = ''
  resultado.value = null
  erro.value = ''
}

function densidadeFormatada(valor: number, casas: number) {
  return (valor / 1000).toFixed(casas).replace('.', ',')
}

function decimalFormatado(valor: number, casas: number) {
  return valor.toLocaleString('pt-BR', { minimumFractionDigits: casas, maximumFractionDigits: casas })
}

async function calcular() {
  erro.value = ''
  resultado.value = null
  const produto = produtos.value?.find(item => item.id === form.produtoId)
  const valores = lerDadosLaboratoriais({
    temp_amostra: form.tempAmostra,
    densid_obs: form.densidadeObs,
    temp_ct: form.tempCt
  })
  if (!produto || !valores) {
    erro.value = 'Preencha produto, temperatura da amostra, densidade observada e temperatura do CT/tanque com valores válidos.'
    return
  }

  const volumeInformado = form.volumeAmbiente.trim() !== ''
  const volume = volumeInformado ? numeroLaboratorial(form.volumeAmbiente) : null
  if (volumeInformado && (volume === null || volume <= 0)) {
    erro.value = 'Informe um volume ambiente maior que zero ou deixe o campo em branco.'
    return
  }

  const numeroConsulta = ++consultaAtual
  calculando.value = true
  try {
    const conversao = produto.tabela_alcool
      ? await lookupAlcool(valores.temp_amostra, valores.densid_obs, valores.temp_ct)
      : await lookupPetroleoDetalhado(valores.temp_amostra, valores.densid_obs, valores.temp_ct)
    if (numeroConsulta !== consultaAtual) return
    resultado.value = {
      produto: produto.nome,
      tempAmostra: valores.temp_amostra,
      densidadeObs: valores.densid_obs,
      dens20: conversao.dens20,
      densidadeTabela: conversao.densidadeTabela,
      tempCt: valores.temp_ct,
      fcv: conversao.fcv,
      volumeAmbiente: volume,
      volume20: volume === null ? null : volume20FromAmb(volume, conversao.fcv),
      alcool: !!produto.tabela_alcool,
      densidadeCt: 'densidadeCt' in conversao && typeof conversao.densidadeCt === 'number'
        ? conversao.densidadeCt
        : null,
      grauInpm: 'grauInpm' in conversao && typeof conversao.grauInpm === 'number'
        ? conversao.grauInpm
        : null,
      grauGl: 'grau' in conversao && typeof conversao.grau === 'number'
        ? conversao.grau
        : null,
      fonte: conversao.fonte
    }
  } catch (e) {
    if (numeroConsulta === consultaAtual) {
      erro.value = mensagemDeErro(e, 'Não foi possível consultar as tabelas TCD/TCV.')
    }
  } finally {
    if (numeroConsulta === consultaAtual) calculando.value = false
  }
}
</script>

<template>
  <div class="mx-auto flex max-w-3xl flex-col gap-6">
    <header class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold tracking-tight sm:text-3xl">
          Calculadora de Correção
        </h1>
        <p class="mt-1 text-sm text-muted">
          Consulta rápida ao mesmo método de correção utilizado pelo Laboratório. Nenhum lançamento é criado.
        </p>
      </div>
      <UButton
        to="/sessoes/laboratorio"
        icon="i-lucide-arrow-left"
        color="neutral"
        variant="ghost"
      >
        Voltar
      </UButton>
    </header>

    <UCard>
      <div class="grid gap-5 sm:grid-cols-2">
        <UFormField
          label="Produto"
          required
          class="sm:col-span-2"
        >
          <USelect
            v-model="form.produtoId"
            :items="produtoItems"
            placeholder="Selecione o produto"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Temperatura da amostra (°C)"
          required
        >
          <UInput
            v-model="form.tempAmostra"
            inputmode="decimal"
            placeholder="29,5"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Densidade observada (kg/L)"
          required
        >
          <UInput
            v-model="form.densidadeObs"
            inputmode="decimal"
            placeholder="0,7130"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Temperatura do CT/tanque (°C)"
          required
        >
          <UInput
            v-model="form.tempCt"
            inputmode="decimal"
            placeholder="33,0"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Volume ambiente (L)"
          hint="Opcional"
        >
          <LitrosInput
            v-model="form.volumeAmbiente"
            placeholder="62.350"
            class="w-full"
          />
        </UFormField>
      </div>

      <p
        v-if="erroProdutos"
        class="mt-4 text-sm text-error"
      >
        Não foi possível carregar os produtos: {{ mensagemDeErro(erroProdutos, 'Erro desconhecido') }}
      </p>
      <p
        v-if="erro"
        role="alert"
        class="mt-4 text-sm text-error"
      >
        {{ erro }}
      </p>

      <div class="mt-6 flex flex-wrap gap-3">
        <UButton
          icon="i-lucide-calculator"
          :loading="calculando"
          :disabled="!!erroProdutos"
          @click="calcular"
        >
          Calcular
        </UButton>
        <UButton
          color="neutral"
          variant="outline"
          :disabled="calculando"
          @click="limpar"
        >
          Limpar
        </UButton>
      </div>
    </UCard>

    <UCard v-if="resultado">
      <template #header>
        <h2 class="text-lg font-semibold">
          Resultado da consulta
        </h2>
      </template>
      <dl class="grid gap-4 sm:grid-cols-2">
        <div>
          <dt class="text-sm text-muted">
            Produto
          </dt><dd class="font-medium">
            {{ resultado.produto }}
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">
            Temperatura da amostra
          </dt><dd class="font-medium">
            {{ decimalFormatado(resultado.tempAmostra, 1) }} °C
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">
            Densidade observada
          </dt><dd class="font-medium">
            {{ densidadeFormatada(resultado.densidadeObs, 4) }} kg/L
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">
            Densidade a 20 °C
          </dt><dd class="font-medium">
            {{ densidadeFormatada(resultado.dens20, 4) }} kg/L
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">
            {{ resultado.alcool ? 'Densidade utilizada no cálculo' : 'Densidade utilizada na TCV' }}
          </dt><dd class="font-medium">
            {{ densidadeFormatada(resultado.densidadeTabela, Number.isInteger(resultado.densidadeTabela) ? 3 : 4) }} kg/L
          </dd>
        </div>
        <div v-if="resultado.densidadeCt !== null">
          <dt class="text-sm text-muted">
            Densidade na temperatura do CT
          </dt><dd class="font-medium">
            {{ densidadeFormatada(resultado.densidadeCt, 4) }} kg/L
          </dd>
        </div>
        <div v-if="resultado.grauInpm !== null">
          <dt class="text-sm text-muted">
            Teor alcoólico INPM
          </dt><dd class="font-medium">
            {{ decimalFormatado(resultado.grauInpm, 1) }} °INPM
          </dd>
        </div>
        <div v-if="resultado.grauGl !== null">
          <dt class="text-sm text-muted">
            Teor alcoólico GL
          </dt><dd class="font-medium">
            {{ decimalFormatado(resultado.grauGl, 1) }} °GL
          </dd>
        </div>
        <div>
          <dt class="text-sm text-muted">
            Temperatura do CT/tanque
          </dt><dd class="font-medium">
            {{ decimalFormatado(resultado.tempCt, 1) }} °C
          </dd>
        </div>
        <div class="rounded-lg border border-primary/20 bg-primary/5 p-3 sm:col-span-2">
          <dt class="text-sm text-muted">
            Fator de Correção de Volume (FCV)
          </dt>
          <dd class="text-2xl font-semibold text-primary">
            {{ decimalFormatado(resultado.fcv, 4) }}
          </dd>
        </div>
        <template v-if="resultado.volumeAmbiente !== null && resultado.volume20 !== null">
          <div>
            <dt class="text-sm text-muted">
              Volume ambiente
            </dt><dd class="font-medium">
              {{ decimalFormatado(resultado.volumeAmbiente, Number.isInteger(resultado.volumeAmbiente) ? 0 : 3) }} L
            </dd>
          </div>
          <div>
            <dt class="text-sm text-muted">
              Volume a 20 °C = ambiente × FCV
            </dt><dd class="font-semibold">
              {{ decimalFormatado(resultado.volume20, 3) }} L
            </dd>
          </div>
        </template>
        <div class="sm:col-span-2">
          <dt class="text-sm text-muted">
            Método
          </dt><dd class="text-sm font-medium">
            {{ resultado.fonte }}
          </dd>
        </div>
      </dl>
    </UCard>
  </div>
</template>
