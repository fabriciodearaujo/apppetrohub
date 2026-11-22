<script setup lang="ts" generic="T extends { capacidadeL: number; ativo: boolean }">
const compartimentos = defineModel<T[]>('compartimentos', { required: true })

defineProps<{
  placa?: string | null
}>()
</script>

<template>
  <UCard v-if="compartimentos.length">
    <h2 class="font-medium mb-4">
      Compartimentos<span v-if="placa"> — {{ placa }}</span>
    </h2>
    <div class="flex flex-col gap-4">
      <div
        v-for="(c, i) in compartimentos"
        :key="i"
        class="rounded-lg border border-default p-4 flex flex-col gap-3"
      >
        <div class="flex flex-wrap items-center justify-between gap-2">
          <span class="text-sm font-medium">
            Tanque {{ i + 1 }} · {{ c.capacidadeL.toLocaleString('pt-BR') }} L
          </span>
          <UCheckbox
            v-model="c.ativo"
            label="Incluir"
            :ui="{ root: 'min-h-11 items-center', label: 'py-2' }"
          />
        </div>
        <slot
          v-if="c.ativo"
          :compartimento="c"
          :index="i"
        />
      </div>
    </div>
  </UCard>
</template>
