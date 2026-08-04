<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const auth = useAuthStore()

const cards = computed(() => [
  {
    title: 'Perfil',
    description: 'Dados da sua conta e vínculos.',
    icon: 'i-lucide-user',
    to: '/perfil'
  },
  {
    title: 'Configurações',
    description: 'Usuários e ACL — próxima fase.',
    icon: 'i-lucide-settings',
    disabled: true
  },
  {
    title: 'Operação',
    description: 'Módulos operacionais em construção.',
    icon: 'i-lucide-gauge',
    disabled: true
  }
])
</script>

<template>
  <div class="flex flex-col gap-8">
    <div class="flex flex-col gap-2">
      <h1 class="text-2xl font-semibold tracking-tight">
        Olá, {{ auth.usuario?.nome }}
      </h1>
      <p class="text-muted">
        Shell inicial do Petrohub. Auth e sessão prontos — módulos de negócio nas próximas fases.
      </p>
    </div>

    <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
      <UCard
        v-for="card in cards"
        :key="card.title"
        :class="card.disabled ? 'opacity-60' : 'hover:ring-1 hover:ring-primary/30 transition'"
      >
        <div class="flex flex-col gap-3">
          <div class="size-10 rounded-lg bg-primary/10 flex items-center justify-center">
            <UIcon
              :name="card.icon"
              class="size-5 text-primary"
            />
          </div>
          <div>
            <h2 class="font-medium">
              {{ card.title }}
            </h2>
            <p class="text-sm text-muted mt-1">
              {{ card.description }}
            </p>
          </div>
          <UButton
            v-if="!card.disabled && card.to"
            :to="card.to"
            variant="soft"
            size="sm"
            class="self-start"
          >
            Abrir
          </UButton>
          <UBadge
            v-else
            color="neutral"
            variant="subtle"
            class="self-start"
          >
            Em breve
          </UBadge>
        </div>
      </UCard>
    </div>
  </div>
</template>
