<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const route = useRoute()
const { carregar, cardsPermitidos } = useModulos()
const local = catalogoPorTipo(String(route.params.tipo))

await carregar()

const card = computed(() =>
  cardsPermitidos.value.find(c => c.tipo === route.params.tipo) || null
)

const titulo = computed(() => card.value?.titulo || local?.titulo || String(route.params.tipo))
const descricao = computed(() => card.value?.descricao || local?.descricao || '')
const icone = computed(() => card.value?.icone || local?.icone || 'i-lucide-app-window')
const emBreve = computed(() => card.value?.emBreve || local?.emBreve || false)

const sessaoSlug = computed(() => {
  const label = card.value?.sessao || local?.sessao
  return label ? slugDaSessao(label) : null
})
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex items-start gap-3">
      <div class="size-12 rounded-xl bg-primary/10 flex items-center justify-center">
        <UIcon
          :name="icone"
          class="size-6 text-primary"
        />
      </div>
      <div class="flex-1">
        <h1 class="text-2xl font-semibold">
          {{ titulo }}
        </h1>
        <p class="text-muted mt-1">
          {{ descricao }}
        </p>
      </div>
    </div>

    <UCard>
      <div class="flex flex-col gap-4">
        <UBadge
          v-if="emBreve"
          color="neutral"
          variant="subtle"
          class="self-start"
        >
          Em breve
        </UBadge>
        <UBadge
          v-else
          color="primary"
          variant="subtle"
          class="self-start"
        >
          Em desenvolvimento
        </UBadge>
        <p class="text-sm text-muted">
          Este módulo está mapeado na Fase 2 (shell). A lógica de negócio será reescrita nas próximas fases do plano de migração.
        </p>
        <div class="flex flex-wrap gap-2">
          <UButton
            v-if="sessaoSlug"
            :to="`/sessoes/${sessaoSlug}`"
            variant="soft"
            icon="i-lucide-arrow-left"
          >
            Voltar à sessão
          </UButton>
          <UButton
            to="/"
            variant="ghost"
            color="neutral"
          >
            Início
          </UButton>
        </div>
      </div>
    </UCard>
  </div>
</template>
