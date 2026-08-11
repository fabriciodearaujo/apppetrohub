<script setup lang="ts">
import { nextTick, ref, watch } from 'vue'

defineOptions({ inheritAttrs: false })

type ModelValue = string | number | null | undefined

const props = withDefaults(defineProps<{
  signed?: boolean
  maxDecimals?: number
}>(), {
  signed: false,
  maxDecimals: 3
})

const model = defineModel<ModelValue>()
const display = ref('')
let internalUpdate = false

function agruparMilhares(value: string) {
  const digits = value.replace(/\D/g, '').replace(/^0+(?=\d)/, '') || '0'
  return digits.replace(/\B(?=(\d{3})+(?!\d))/g, '.')
}

function formatarRaw(value: ModelValue) {
  if (value == null || value === '') return ''

  const raw = String(value).trim().replace(',', '.')
  const negative = props.signed && raw.startsWith('-')
  const unsigned = raw.replace('-', '')
  const [integer = '0', decimal = ''] = unsigned.split('.')
  const fraction = decimal.replace(/\D/g, '').slice(0, props.maxDecimals)

  return `${negative ? '-' : ''}${agruparMilhares(integer)}${fraction ? `,${fraction}` : ''}`
}

function atualizar(value: string | number | null | undefined) {
  const text = String(value ?? '')
  if (!text) {
    display.value = ''
    internalUpdate = true
    model.value = ''
    void nextTick(() => {
      internalUpdate = false
    })
    return
  }

  const negative = props.signed && text.trimStart().startsWith('-')
  const hasDecimal = text.includes(',')
  const [integerText = '', ...decimalParts] = text.split(',')
  const integerDigits = integerText.replace(/\D/g, '')
  const decimalDigits = decimalParts.join('').replace(/\D/g, '').slice(0, props.maxDecimals)
  const integer = integerDigits.replace(/^0+(?=\d)/, '') || '0'

  display.value = `${negative ? '-' : ''}${agruparMilhares(integer)}${hasDecimal ? `,${decimalDigits}` : ''}`

  internalUpdate = true
  model.value = `${negative ? '-' : ''}${integer}${decimalDigits ? `.${decimalDigits}` : ''}`
  void nextTick(() => {
    internalUpdate = false
  })
}

function finalizarEdicao() {
  display.value = formatarRaw(model.value)
}

watch(model, (value) => {
  if (!internalUpdate) display.value = formatarRaw(value)
}, { immediate: true })
</script>

<template>
  <UInput
    v-bind="$attrs"
    :model-value="display"
    type="text"
    :inputmode="signed ? 'text' : 'decimal'"
    @update:model-value="atualizar"
    @blur="finalizarEdicao"
  />
</template>
