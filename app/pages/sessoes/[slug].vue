<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const route = useRoute()
const toast = useToast()
const auth = useAuthStore()
const { sessoes, cardsDaSessaoSlug, carregar, carregando, toggleFavorito } = useModulos()

const slug = computed(() => String(route.params.slug || ''))
const sessao = computed(() => sessoes.find(s => s.slug === slug.value))

await carregar()

if (!sessao.value) {
  throw createError({ statusCode: 404, statusMessage: 'Sessão não encontrada' })
}

if (sessao.value.somenteAdmin && !auth.isAdmin) {
  throw createError({
    statusCode: 403,
    statusMessage: 'Acesso restrito a administradores',
    fatal: true
  })
}

const cards = computed(() => cardsDaSessaoSlug(slug.value))

async function onToggle(card: Parameters<typeof toggleFavorito>[0]) {
  try {
    await toggleFavorito(card)
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao favoritar',
      color: 'error'
    })
  }
}
</script>

<template>
  <div class="flex flex-col gap-8">
    <section class="relative overflow-hidden rounded-2xl border border-primary/10 bg-gradient-to-br from-primary/[0.12] via-elevated to-elevated p-5 sm:p-7">
      <div class="pointer-events-none absolute -right-16 -top-20 size-56 rounded-full bg-primary/10 blur-3xl" />
      <div class="relative flex items-center gap-4">
        <div class="flex size-14 shrink-0 items-center justify-center rounded-2xl bg-primary text-white shadow-lg shadow-primary/20">
          <UIcon
            :name="sessao?.icon || 'i-lucide-folder'"
            class="size-6"
          />
        </div>
        <div class="min-w-0">
          <p class="text-xs font-semibold uppercase tracking-[0.16em] text-primary">
            Área do sistema
          </p>
          <h1 class="mt-1 truncate text-2xl font-semibold tracking-tight sm:text-3xl">
            {{ sessao?.label }}
          </h1>
          <p class="mt-1 text-sm text-muted">
            Selecione um módulo para continuar.
          </p>
        </div>
      </div>
    </section>

    <div
      v-if="sessao?.emBreve"
      class="mx-auto max-w-lg rounded-2xl border border-default bg-elevated p-8 text-center"
    >
      <UBadge
        color="neutral"
        variant="subtle"
        class="mb-3"
      >
        Em breve
      </UBadge>
      <p class="mb-2 text-muted">
        {{ sessao?.label }} ainda não faz parte do MVP do Petrohub.
      </p>
      <p class="text-sm text-muted">
        O núcleo operacional já está disponível nas outras áreas do sistema.
      </p>
      <UButton
        to="/"
        class="mt-5"
        variant="soft"
        icon="i-lucide-house"
      >
        Ir ao início
      </UButton>
    </div>

    <div
      v-else-if="carregando"
      class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
    >
      <USkeleton
        v-for="item in 6"
        :key="item"
        class="h-52 rounded-xl"
      />
    </div>

    <div
      v-else-if="cards.length"
      class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
    >
      <CardModuloItem
        v-for="card in cards"
        :key="card.id"
        :card="card"
        @toggle-favorito="onToggle"
      />
    </div>

    <UCard v-else>
      <div class="flex flex-col items-center gap-3 py-8 text-center">
        <div class="flex size-12 items-center justify-center rounded-xl bg-muted">
          <UIcon
            name="i-lucide-lock-keyhole"
            class="size-5 text-muted"
          />
        </div>
        <p class="text-sm text-muted">
          Nenhum módulo liberado para o seu usuário nesta área.
        </p>
      </div>
    </UCard>
  </div>
</template>
