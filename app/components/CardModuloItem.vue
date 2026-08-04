<script setup lang="ts">
import type { CardModulo } from '~/composables/useModulos'

const props = defineProps<{
  card: CardModulo
}>()

const emit = defineEmits<{
  toggleFavorito: [card: CardModulo]
}>()

const toast = useToast()

async function onFavorito(e: Event) {
  e.preventDefault()
  e.stopPropagation()
  try {
    emit('toggleFavorito', props.card)
  } catch (err) {
    toast.add({
      title: err instanceof Error ? err.message : 'Erro ao favoritar',
      color: 'error'
    })
  }
}
</script>

<template>
  <NuxtLink
    v-if="!card.emBreve"
    :to="card.rota"
    class="group block"
  >
    <UCard class="h-full transition hover:ring-1 hover:ring-primary/30">
      <div class="flex flex-col gap-3">
        <div class="flex items-start justify-between gap-2">
          <div class="size-10 rounded-lg bg-primary/10 flex items-center justify-center">
            <UIcon
              :name="card.icone"
              class="size-5 text-primary"
            />
          </div>
          <UButton
            type="button"
            color="neutral"
            variant="ghost"
            size="sm"
            :icon="card.favorito ? 'i-lucide-star' : 'i-lucide-star'"
            :class="card.favorito ? 'text-amber-500' : 'text-muted opacity-60 group-hover:opacity-100'"
            :ui="{ leadingIcon: card.favorito ? 'fill-current' : '' }"
            aria-label="Favoritar"
            @click="onFavorito"
          />
        </div>
        <div>
          <h2 class="font-medium">
            {{ card.titulo }}
          </h2>
          <p class="text-sm text-muted mt-1">
            {{ card.descricao }}
          </p>
        </div>
      </div>
    </UCard>
  </NuxtLink>

  <UCard
    v-else
    class="h-full opacity-60"
  >
    <div class="flex flex-col gap-3">
      <div class="size-10 rounded-lg bg-muted flex items-center justify-center">
        <UIcon
          :name="card.icone"
          class="size-5 text-muted"
        />
      </div>
      <div>
        <h2 class="font-medium">
          {{ card.titulo }}
        </h2>
        <p class="text-sm text-muted mt-1">
          {{ card.descricao }}
        </p>
      </div>
      <UBadge
        color="neutral"
        variant="subtle"
        class="self-start"
      >
        Em breve
      </UBadge>
    </div>
  </UCard>
</template>
