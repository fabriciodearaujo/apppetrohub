<script setup lang="ts">
const auth = useAuthStore()

const items = computed(() => [
  [
    {
      label: 'Perfil',
      icon: 'i-lucide-user',
      to: '/perfil'
    },
    {
      label: 'Alterar senha',
      icon: 'i-lucide-key-round',
      to: '/alterar-senha'
    }
  ],
  [
    {
      label: 'Sair',
      icon: 'i-lucide-log-out',
      onSelect: () => {
        auth.logout()
      }
    }
  ]
])
</script>

<template>
  <div class="min-h-screen flex flex-col bg-default">
    <UHeader>
      <template #left>
        <NuxtLink
          to="/"
          class="flex items-center gap-2 font-semibold"
        >
          <UIcon
            name="i-lucide-fuel"
            class="size-5 text-primary"
          />
          Petrohub
        </NuxtLink>
      </template>

      <template #right>
        <div class="flex items-center gap-3">
          <div class="hidden sm:flex flex-col items-end leading-tight">
            <span class="text-sm font-medium">{{ auth.usuario?.nome }}</span>
            <span class="text-xs text-muted">
              {{ auth.usuario?.empresaNome || auth.usuario?.terminalNome || 'Sem vínculo' }}
            </span>
          </div>
          <UColorModeButton />
          <UDropdownMenu :items="items">
            <UButton
              color="neutral"
              variant="ghost"
              icon="i-lucide-circle-user-round"
            />
          </UDropdownMenu>
        </div>
      </template>
    </UHeader>

    <UMain class="flex-1">
      <UContainer class="py-8">
        <slot />
      </UContainer>
    </UMain>
  </div>
</template>
