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
    <div class="flex flex-col gap-2">
      <div class="flex items-center gap-2">
        <UIcon
          :name="sessao?.icon || 'i-lucide-folder'"
          class="size-6 text-primary"
        />
        <h1 class="text-2xl font-semibold tracking-tight">
          {{ sessao?.label }}
        </h1>
      </div>
      <p class="text-muted">
        Selecione um módulo para abrir.
      </p>
    </div>

    <div
      v-if="sessao?.emBreve"
      class="rounded-lg border border-default bg-elevated p-8 text-center max-w-lg mx-auto"
    >
      <UBadge
        color="neutral"
        variant="subtle"
        class="mb-3"
      >
        Em breve
      </UBadge>
      <p class="text-muted mb-2">
        {{ sessao?.label }} ainda não faz parte do MVP do Petrohub.
      </p>
      <p class="text-sm text-muted">
        O núcleo operacional (estoques, circuito, vendas, operação, frota, lab e financeiro básico) já está disponível nas outras sessões.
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
      class="flex items-center gap-2 text-muted"
    >
      <UIcon
        name="i-lucide-loader-circle"
        class="size-5 animate-spin"
      />
      Carregando…
    </div>

    <div
      v-else-if="cards.length"
      class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4"
    >
      <CardModuloItem
        v-for="card in cards"
        :key="card.id"
        :card="card"
        @toggle-favorito="onToggle"
      />
    </div>

    <UCard v-else>
      <p class="text-muted text-sm">
        Nenhum módulo liberado para o seu usuário nesta sessão.
      </p>
    </UCard>
  </div>
</template>
