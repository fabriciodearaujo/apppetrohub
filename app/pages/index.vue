<script setup lang="ts">
definePageMeta({ middleware: ['auth'] })

const auth = useAuthStore()
const toast = useToast()
const { favoritos, sessoes, carregar, carregando, sessaoTemAcesso, toggleFavorito } = useModulos()
const sessoesDisponiveis = computed(() => sessoes.filter(sessao => sessaoTemAcesso(sessao.slug)).length)

await carregar()

async function onToggle(card: Parameters<typeof toggleFavorito>[0]) {
  try {
    await toggleFavorito(card)
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao favoritar', color: 'error' })
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <header class="flex flex-wrap items-end justify-between gap-3 border-b border-default pb-5">
      <div>
        <h1 class="text-2xl font-semibold">
          Início
        </h1>
        <p class="mt-1 text-sm text-muted">
          {{ auth.usuario?.terminalNome || auth.usuario?.empresaNome || 'PetroHub' }}
        </p>
      </div>
      <p class="text-sm text-muted tabular-nums">
        {{ sessoesDisponiveis }} áreas disponíveis no menu
      </p>
    </header>
    <section aria-labelledby="favoritos-titulo">
      <div class="mb-4 flex flex-wrap items-baseline justify-between gap-2">
        <h2
          id="favoritos-titulo"
          class="text-base font-semibold"
        >
          Rotinas favoritas
          <span
            v-if="!carregando"
            class="ml-2 text-sm font-normal text-muted"
          >{{ favoritos.length }}</span>
        </h2>
        <p class="text-sm text-muted">
          Marque a estrela de uma rotina para adicioná-la aqui.
        </p>
      </div>
      <div
        v-if="carregando"
        class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
        aria-label="Carregando favoritos"
      >
        <USkeleton
          v-for="item in 3"
          :key="item"
          class="h-52 rounded-xl"
        />
      </div>
      <div
        v-else-if="favoritos.length"
        class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
      >
        <CardModuloItem
          v-for="card in favoritos"
          :key="card.id"
          :card="card"
          @toggle-favorito="onToggle"
        />
      </div>
      <div
        v-else
        class="border-y border-default py-10"
      >
        <p class="font-medium">
          Nenhum favorito ainda
        </p>
        <p class="mt-2 text-sm text-muted">
          Abra uma área no menu lateral e marque a estrela das rotinas que você usa.
        </p>
        <UButton
          v-if="auth.isAdmin"
          to="/sessoes/configuracoes"
          variant="outline"
          color="neutral"
          class="mt-4"
        >
          Abrir Configurações
        </UButton>
      </div>
    </section>
  </div>
</template>
