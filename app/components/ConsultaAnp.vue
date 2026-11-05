<script setup lang="ts">
import { CDP_POSTOS } from '~/utils/anp'
import type { ResultadoAnp } from '~/utils/anp'

const props = defineProps<{ cliente: string, movimentacaoId?: string }>()
const resultado = ref<ResultadoAnp | null>(null)
const carregando = ref(false)
const falha = ref('')
let versao = 0
let controle: AbortController | undefined

async function consultar() {
  const atual = ++versao
  controle?.abort()
  controle = new AbortController()
  resultado.value = null
  falha.value = ''
  carregando.value = Boolean(props.cliente)
  if (!props.cliente) return
  try {
    const resposta = await $fetch<ResultadoAnp>('/api/anp/consulta', {
      method: 'POST', body: { cliente: props.cliente, movimentacaoId: props.movimentacaoId }, signal: controle.signal
    })
    if (atual === versao) resultado.value = resposta
  } catch {
    if (atual === versao) falha.value = 'Consulta ANP indisponível. Conferência necessária no CDP.'
  } finally {
    if (atual === versao) carregando.value = false
  }
}
onMounted(() => {
  watch(() => [props.cliente, props.movimentacaoId], consultar, { immediate: true })
})
onBeforeUnmount(() => {
  versao++
  controle?.abort()
})
</script>

<template>
  <div
    v-if="cliente"
    class="mt-2 rounded border border-default p-3 text-xs space-y-2"
  >
    <div class="flex flex-wrap items-center gap-2">
      <strong>Consulta ANP</strong>
      <UButton
        size="xs"
        variant="ghost"
        :loading="carregando"
        @click="consultar"
      >
        Consultar novamente
      </UButton>
      <UButton
        size="xs"
        variant="link"
        :to="CDP_POSTOS"
        target="_blank"
        rel="noopener noreferrer"
      >
        Abrir CDP
      </UButton>
    </div>
    <p v-if="carregando">
      Consultando a ANP pelo CNPJ…
    </p>
    <p
      v-if="falha"
      class="text-warning"
    >
      {{ falha }}
    </p>
    <template v-if="resultado">
      <p class="text-warning">
        {{ resultado.mensagem }}
      </p>
      <p v-if="resultado.cnpj">
        CNPJ: {{ resultado.cnpj }}
      </p>
      <template v-if="resultado.estado === 'encontrado'">
        <p>{{ resultado.razaoSocial }} · Autorização: {{ resultado.autorizacao || 'não informada' }}</p>
        <p>Bandeira: {{ resultado.bandeira || 'não informada' }}</p>
        <p>SIGAF: {{ resultado.statusSIGAF || 'não informado — não significa ausência de restrição' }}</p>
        <p v-if="resultado.produtos?.length">
          Produtos: {{ resultado.produtos.join(', ') }}
        </p>
      </template>
      <p>Consulta: {{ new Date(resultado.consultadoEm).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }} (Brasília)</p>
      <p v-if="resultado.consultaId">
        Consulta registrada para auditoria.
      </p>
    </template>
    <p class="text-muted">
      A consulta não é uma liberação automática. Para venda agendada, confira novamente no dia da operação.
    </p>
  </div>
</template>
