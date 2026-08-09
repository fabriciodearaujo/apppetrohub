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
    class="group block h-full focus-visible:outline-none"
  >
    <UCard
      class="relative h-full overflow-hidden transition-all duration-300 group-hover:-translate-y-1 group-hover:ring-primary/25 group-hover:shadow-lg group-hover:shadow-primary/10 group-focus-visible:ring-2 group-focus-visible:ring-primary"
      :ui="{ body: 'h-full p-5 sm:p-5' }"
    >
      <div class="absolute inset-x-0 top-0 h-0.5 origin-left scale-x-0 bg-gradient-to-r from-primary to-sky-400 transition-transform duration-300 group-hover:scale-x-100" />
      <div class="flex h-full flex-col gap-5">
        <div class="flex items-start justify-between gap-3">
          <div class="flex size-11 items-center justify-center rounded-xl bg-primary/10 ring-1 ring-primary/10 transition-all duration-300 group-hover:bg-primary group-hover:text-white group-hover:shadow-md group-hover:shadow-primary/20">
            <UIcon
              :name="card.icone"
              class="size-5 text-primary transition-colors group-hover:text-white"
            />
          </div>
          <UButton
            type="button"
            color="neutral"
            variant="ghost"
            size="sm"
            icon="i-lucide-star"
            :class="card.favorito ? 'text-amber-500' : 'text-muted/60 opacity-70 hover:text-amber-500 group-hover:opacity-100'"
            :ui="{ leadingIcon: card.favorito ? 'fill-current' : '' }"
            :aria-label="card.favorito ? 'Remover dos favoritos' : 'Adicionar aos favoritos'"
            @click="onFavorito"
          />
        </div>

        <div class="flex-1">
          <h2 class="font-semibold tracking-tight text-highlighted transition-colors group-hover:text-primary">
            {{ card.titulo }}
          </h2>
          <p class="mt-1.5 line-clamp-2 text-sm leading-6 text-muted">
            {{ card.descricao }}
          </p>
        </div>

        <div class="flex items-center justify-between border-t border-default/70 pt-3 text-xs font-medium text-muted">
          <span>Acessar módulo</span>
          <UIcon
            name="i-lucide-arrow-right"
            class="size-4 transition-all duration-200 group-hover:translate-x-1 group-hover:text-primary"
          />
        </div>
      </div>
    </UCard>
  </NuxtLink>

  <UCard
    v-else
    class="relative h-full overflow-hidden opacity-65"
    :ui="{ body: 'h-full p-5 sm:p-5' }"
  >
    <div class="flex h-full flex-col gap-5">
      <div class="flex items-start justify-between gap-3">
        <div class="flex size-11 items-center justify-center rounded-xl bg-muted">
          <UIcon
            :name="card.icone"
            class="size-5 text-muted"
          />
        </div>
        <UBadge
          color="neutral"
          variant="subtle"
          size="sm"
        >
          Em breve
        </UBadge>
      </div>
      <div>
        <h2 class="font-semibold tracking-tight">
          {{ card.titulo }}
        </h2>
        <p class="mt-1.5 text-sm leading-6 text-muted">
          {{ card.descricao }}
        </p>
      </div>
    </div>
  </UCard>
</template>
