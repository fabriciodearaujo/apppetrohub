<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const auth = useAuthStore()
const toast = useToast()
const { favoritos, sessoes, carregar, carregando, sessaoTemAcesso, toggleFavorito } = useModulos()

const primeiroNome = computed(() => auth.usuario?.nome?.trim().split(/\s+/)[0] || 'bem-vindo')
const sessoesDisponiveis = computed(() => sessoes.filter(sessao => sessaoTemAcesso(sessao.slug)).length)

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
    <section class="relative overflow-hidden rounded-2xl bg-navy-950 px-5 py-7 text-white shadow-xl shadow-navy-950/10 sm:px-8 sm:py-9">
      <div class="pointer-events-none absolute inset-0">
        <div class="absolute -right-20 -top-32 size-80 rounded-full bg-primary/35 blur-3xl" />
        <div class="absolute -bottom-28 left-1/3 size-64 rounded-full bg-sky-400/10 blur-3xl" />
        <div class="absolute inset-0 opacity-[0.08] [background-image:linear-gradient(rgba(255,255,255,.18)_1px,transparent_1px),linear-gradient(90deg,rgba(255,255,255,.18)_1px,transparent_1px)] [background-size:32px_32px]" />
      </div>

      <div class="relative flex flex-col gap-7 lg:flex-row lg:items-end lg:justify-between">
        <div class="max-w-2xl">
          <div class="mb-4 inline-flex items-center gap-2 rounded-full border border-white/10 bg-white/[0.07] px-3 py-1.5 text-xs font-medium text-white/70">
            <span class="size-1.5 rounded-full bg-emerald-400 shadow-[0_0_0_4px_rgba(52,211,153,.12)]" />
            Ambiente operacional
          </div>
          <h1 class="text-2xl font-bold tracking-tight text-white sm:text-3xl">
            Olá, {{ primeiroNome }}.
          </h1>
          <p class="mt-2 max-w-xl text-sm leading-6 text-white/60 sm:text-base">
            Acompanhe suas rotinas e acesse rapidamente os módulos mais usados do Petrohub.
          </p>
        </div>

        <div class="grid grid-cols-2 gap-3 sm:flex">
          <div class="min-w-32 rounded-xl border border-white/10 bg-white/[0.07] px-4 py-3 backdrop-blur-sm">
            <p class="text-2xl font-bold tabular-nums">
              {{ favoritos.length }}
            </p>
            <p class="mt-0.5 text-xs text-white/50">
              Favoritos
            </p>
          </div>
          <div class="min-w-32 rounded-xl border border-white/10 bg-white/[0.07] px-4 py-3 backdrop-blur-sm">
            <p class="text-2xl font-bold tabular-nums">
              {{ sessoesDisponiveis }}
            </p>
            <p class="mt-0.5 text-xs text-white/50">
              Áreas disponíveis
            </p>
          </div>
        </div>
      </div>
    </section>

    <div class="flex flex-wrap items-end justify-between gap-3">
      <div>
        <p class="text-xs font-semibold uppercase tracking-[0.16em] text-primary">
          Acesso rápido
        </p>
        <h2 class="mt-1 text-xl font-semibold tracking-tight text-highlighted">
          Seus módulos favoritos
        </h2>
      </div>
      <p class="max-w-md text-sm text-muted">
        Favorite novos módulos pela estrela para encontrá-los aqui.
      </p>
    </div>

    <div
      v-if="carregando"
      class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-3"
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

    <UCard v-else>
      <div class="flex flex-col items-center gap-4 py-8 text-center">
        <div class="flex size-14 items-center justify-center rounded-2xl bg-amber-500/10">
          <UIcon
            name="i-lucide-star"
            class="size-6 text-amber-500"
          />
        </div>
        <div class="max-w-md">
          <p class="font-semibold text-highlighted">
            Nenhum favorito ainda
          </p>
          <p class="mt-1 text-sm leading-6 text-muted">
            Abra uma área no menu lateral e marque os módulos mais usados com a estrela.
          </p>
        </div>
        <UButton
          v-if="auth.isAdmin"
          to="/sessoes/configuracoes"
          variant="soft"
          icon="i-lucide-settings"
        >
          Ir para Configurações
        </UButton>
      </div>
    </UCard>
  </div>
</template>
