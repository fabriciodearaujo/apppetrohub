<script setup lang="ts">
const auth = useAuthStore()
const route = useRoute()
const { sessoes, carregar, sessaoTemAcesso } = useModulos()

const sidebarOpen = useState('shell-sidebar-open', () => true)

onMounted(() => {
  carregar()
})

const userMenu = computed(() => [
  [
    {
      label: 'Perfil',
      icon: 'i-lucide-user',
      to: '/perfil'
    },
    {
      label: 'Alterar senha',
      icon: 'i-lucide-key-round',
      to: '/senha'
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

function linkSessao(slug: string) {
  return slug === 'inicio' ? '/' : `/sessoes/${slug}`
}

function isActive(slug: string) {
  if (slug === 'inicio') return route.path === '/'
  if (route.path.startsWith(`/sessoes/${slug}`)) return true
  if (slug === 'configuracoes' && route.path.startsWith('/configuracoes')) return true
  if (slug === 'frota' && route.path.startsWith('/frota')) return true
  if (slug === 'suporte' && route.path.startsWith('/suporte')) return true
  if (slug === 'laboratorio' && route.path.startsWith('/laboratorio')) return true
  if (slug === 'relatorios' && route.path.startsWith('/relatorios')) return true
  if (slug === 'estoques' && route.path.startsWith('/estoques')) return true
  if (slug === 'operacao' && route.path.startsWith('/estoques')) return true
  return false
}
</script>

<template>
  <div class="min-h-screen flex bg-default">
    <aside
      class="sticky top-0 h-screen border-r border-default bg-elevated flex flex-col transition-[width] duration-200"
      :class="sidebarOpen ? 'w-60' : 'w-16'"
    >
      <div
        class="border-b border-default flex"
        :class="sidebarOpen
          ? 'h-14 px-3 flex-row items-center justify-between gap-2'
          : 'flex-col items-center gap-3 px-2 py-3'"
      >
        <NuxtLink
          to="/"
          class="flex items-center font-semibold min-w-0"
          :class="sidebarOpen ? 'gap-2' : 'p-1'"
        >
          <UIcon
            name="i-lucide-fuel"
            class="size-5 text-primary shrink-0"
          />
          <span
            v-if="sidebarOpen"
            class="truncate"
          >Petrohub</span>
        </NuxtLink>
        <UButton
          color="neutral"
          variant="ghost"
          size="sm"
          class="shrink-0"
          :icon="sidebarOpen ? 'i-lucide-panel-left-close' : 'i-lucide-panel-left-open'"
          @click="sidebarOpen = !sidebarOpen"
        />
      </div>

      <nav class="flex-1 overflow-y-auto py-3 px-2 flex flex-col gap-0.5">
        <template
          v-for="sessao in sessoes"
          :key="sessao.slug"
        >
          <NuxtLink
            v-if="sessaoTemAcesso(sessao.slug) || sessao.emBreve || auth.isAdmin"
            :to="sessao.emBreve ? undefined : linkSessao(sessao.slug)"
            class="flex items-center gap-2 rounded-md px-2.5 py-2 text-sm transition"
            :class="[
              isActive(sessao.slug)
                ? 'bg-primary/10 text-primary font-medium'
                : 'text-muted hover:bg-muted hover:text-default',
              sessao.emBreve ? 'opacity-50 cursor-not-allowed' : ''
            ]"
            @click="sessao.emBreve ? $event.preventDefault() : undefined"
          >
            <UIcon
              :name="sessao.icon"
              class="size-4 shrink-0"
            />
            <span
              v-if="sidebarOpen"
              class="truncate flex-1"
            >{{ sessao.label }}</span>
            <UBadge
              v-if="sidebarOpen && sessao.emBreve"
              color="neutral"
              variant="subtle"
              size="sm"
            >
              Em breve
            </UBadge>
          </NuxtLink>
        </template>
      </nav>
    </aside>

    <div class="flex-1 min-w-0 flex flex-col">
      <header class="h-14 border-b border-default bg-elevated/80 backdrop-blur sticky top-0 z-10 px-4 flex items-center justify-between gap-3">
        <div class="min-w-0">
          <p class="text-sm font-medium truncate">
            {{ auth.usuario?.nome }}
          </p>
          <p class="text-xs text-muted truncate">
            {{ auth.usuario?.empresaNome || auth.usuario?.terminalNome || 'Sem vínculo' }}
          </p>
        </div>
        <div class="flex items-center gap-2">
          <UColorModeButton />
          <UDropdownMenu :items="userMenu">
            <UButton
              color="neutral"
              variant="ghost"
              icon="i-lucide-circle-user-round"
            />
          </UDropdownMenu>
        </div>
      </header>

      <main class="flex-1">
        <UContainer class="py-8">
          <slot />
        </UContainer>
      </main>
    </div>
  </div>
</template>
