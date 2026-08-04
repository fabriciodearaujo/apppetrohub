<script setup lang="ts">
withDefaults(defineProps<{
  title?: string
  description?: string
  confirmLabel?: string
  cancelLabel?: string
  color?: 'error' | 'primary' | 'neutral' | 'warning' | 'success'
}>(), {
  title: 'Confirmar',
  description: '',
  confirmLabel: 'Confirmar',
  cancelLabel: 'Cancelar',
  color: 'error'
})

const emit = defineEmits<{
  close: [value: boolean]
}>()
</script>

<template>
  <UModal
    :title="title"
    :description="description || undefined"
    :dismissible="false"
    :close="{ onClick: () => emit('close', false) }"
    :ui="{ footer: 'justify-end gap-2' }"
  >
    <template #footer>
      <UButton
        :label="cancelLabel"
        color="neutral"
        variant="outline"
        @click="emit('close', false)"
      />
      <UButton
        :label="confirmLabel"
        :color="color"
        @click="emit('close', true)"
      />
    </template>
  </UModal>
</template>
