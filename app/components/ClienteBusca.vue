<script setup lang="ts">
import type { Database } from '~/types/database.types'
import type { Cliente } from '~/utils/clientes'
import { referenciaCliente, formatarDocumento } from '~/utils/clientes'

const props = defineProps<{ modelValue: string }>()
const emit = defineEmits<{ 'update:modelValue': [value: string] }>()
const client = useSupabaseClient<Database>()
const busca = ref('')
const resultados = ref<Cliente[]>([])
const carregando = ref(false)
const falha = ref(false)
const items = computed(() => {
  const lista = resultados.value.map(c => ({ value: referenciaCliente(c), label: `${referenciaCliente(c)} · ${formatarDocumento(c.documento)}${c.nome_fantasia && c.nome_fantasia !== '.' ? ` · ${c.nome_fantasia}` : ''}` }))
  if (props.modelValue && !lista.some(i => i.value === props.modelValue)) lista.unshift({ value: props.modelValue, label: props.modelValue })
  return lista
})
watch(busca, (termo, _, onCleanup) => {
  let cancelado = false
  falha.value = false
  carregando.value = Boolean(termo.trim())
  resultados.value = []
  const timer = setTimeout(async () => {
    if (!termo.trim()) return
    const { data, error } = await client.rpc('buscar_clientes', { p_busca: termo.trim() })
    if (cancelado) return
    resultados.value = data ?? []
    falha.value = Boolean(error)
    carregando.value = false
  }, 250)
  onCleanup(() => {
    cancelado = true
    clearTimeout(timer)
  })
})
</script>

<template>
  <div class="w-full">
    <UInputMenu
      v-model:search-term="busca"
      mode="autocomplete"
      :model-value="modelValue || undefined"
      :items="items"
      value-key="value"
      :ignore-filter="true"
      :loading="carregando"
      placeholder="Digite o nome ou busque por código/CPF/CNPJ"
      class="w-full"
      @update:model-value="emit('update:modelValue', $event ?? '')"
    >
      <template #empty>
        {{ falha ? 'Busca indisponível. Você pode continuar com o nome digitado.' : busca.trim() ? 'Você pode usar o nome digitado mesmo sem cadastro.' : 'Digite o nome do cliente ou busque um cadastro por código ou CPF/CNPJ.' }}
      </template>
    </UInputMenu>
    <p class="mt-1 text-xs text-muted">
      Cliente sem cadastro: informe o nome completo. Ele será salvo na venda, sem criar um cadastro automaticamente.
    </p>
    <p
      v-if="modelValue"
      class="mt-1 text-xs text-muted"
    >
      {{ modelValue }}
    </p>
  </div>
</template>
