<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const auth = useAuthStore()
const toast = useToast()
const { favoritos, carregar, carregando, toggleFavorito } = useModulos()

await carregar()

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
      <h1 class="text-2xl font-semibold tracking-tight">
        Olá, {{ auth.usuario?.nome }}
      </h1>
      <p class="text-muted">
        Início — seus módulos favoritos. Use o menu lateral para navegar pelas sessões.
      </p>
    </div>

    <div
      v-if="carregando"
      class="flex items-center gap-2 text-muted"
    >
      <UIcon
        name="i-lucide-loader-circle"
        class="size-5 animate-spin"
      />
      Carregando módulos…
    </div>

    <div
      v-else-if="favoritos.length"
      class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4"
    >
      <CardModuloItem
        v-for="card in favoritos"
        :key="card.id"
        :card="card"
        @toggle-favorito="onToggle"
      />
    </div>

    <UCard v-else>
      <div class="flex flex-col items-start gap-3 py-2">
        <UIcon
          name="i-lucide-star"
          class="size-8 text-muted"
        />
        <div>
          <p class="font-medium">
            Nenhum favorito ainda
          </p>
          <p class="text-sm text-muted mt-1">
            Abra uma sessão no menu e marque os cards com a estrela.
          </p>
        </div>
        <UButton
          v-if="auth.isAdmin"
          to="/sessoes/configuracoes"
          variant="soft"
        >
          Ir para Configurações
        </UButton>
      </div>
    </UCard>
  </div>
</template>
