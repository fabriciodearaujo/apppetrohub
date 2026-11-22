<script setup lang="ts">
const auth = useAuthStore()
const route = useRoute()
// Piloto visual: não propaga a mudança de fundos às demais rotinas.
const visualPiloto = computed(() => ['/', '/vendas/saidas'].includes(route.path))
const { sessoes, carregar, sessaoTemAcesso } = useModulos()

const sidebarOpen = useState('shell-sidebar-open', () => true)
const mobileSidebarOpen = ref(false)
const basesItems = computed(() => (auth.usuario?.basesAutorizadas ?? []).map(base => ({
  label: base.nome,
  value: base.id
})))

function trocarBase(id: string) {
  if (!id || id === auth.usuario?.terminalId) return
  auth.selecionarBase(id)
  // Descarta formulários e consultas da base anterior antes de abrir outra.
  if (import.meta.client) window.location.assign('/')
}

onMounted(() => {
  carregar()
})

watch(() => route.fullPath, () => {
  mobileSidebarOpen.value = false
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
      to: '/alterar-senha'
    }
  ],
  [
    {
      label: 'Sair',
      icon: 'i-lucide-log-out',
      onSelect: () => auth.logout()
    }
  ]
])

const usuarioIniciais = computed(() => {
  const nome = auth.usuario?.nome?.trim() || 'Usuário'
  return nome
    .split(/\s+/)
    .slice(0, 2)
    .map(parte => parte.charAt(0))
    .join('')
    .toUpperCase()
})

const contextoAtual = computed(() => {
  if (route.path === '/') return 'Visão geral'
  const segmento = route.path.split('/').filter(Boolean)[0]
  return sessoes.find(sessao => sessao.slug === segmento)?.label || 'Petrohub'
})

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
  if (slug === 'operacao' && route.path.startsWith('/operacao')) return true
  if (slug === 'circuito' && route.path.startsWith('/circuito')) return true
  if (slug === 'vendas' && route.path.startsWith('/vendas')) return true
  return false
}
</script>

<template>
  <div class="flex min-h-screen bg-default text-default">
    <Transition
      enter-active-class="transition-opacity duration-200"
      leave-active-class="transition-opacity duration-200"
      enter-from-class="opacity-0"
      leave-to-class="opacity-0"
    >
      <button
        v-if="mobileSidebarOpen"
        type="button"
        aria-label="Fechar menu"
        class="fixed inset-0 z-40 bg-navy-950/50 backdrop-blur-sm lg:hidden"
        @click="mobileSidebarOpen = false"
      />
    </Transition>

    <aside
      class="fixed inset-y-0 left-0 z-50 flex w-72 flex-col border-r border-white/10 bg-navy-950 text-white shadow-2xl shadow-navy-950/20 transition-[transform,width] duration-300 ease-out lg:sticky lg:top-0 lg:z-30 lg:h-screen lg:translate-x-0"
      :class="[
        mobileSidebarOpen ? 'translate-x-0' : '-translate-x-full',
        sidebarOpen ? 'lg:w-72' : 'lg:w-20'
      ]"
    >
      <div
        v-if="!visualPiloto"
        class="pointer-events-none absolute inset-0 overflow-hidden"
      >
        <div class="absolute -left-20 -top-24 size-64 rounded-full bg-primary/20 blur-3xl" />
        <div class="absolute -bottom-32 -right-28 size-72 rounded-full bg-sky-500/10 blur-3xl" />
      </div>

      <div class="relative flex h-20 shrink-0 items-center border-b border-white/10 px-4">
        <NuxtLink
          to="/"
          class="flex min-w-0 flex-1 items-center gap-3 rounded-xl"
        >
          <span class="flex size-11 shrink-0 items-center justify-center rounded-xl bg-white text-navy-800 shadow-lg shadow-black/15">
            <UIcon
              name="i-lucide-fuel"
              class="size-5 text-navy-800"
            />
          </span>
          <span
            class="min-w-0 lg:hidden"
          >
            <span class="block truncate text-lg font-bold tracking-tight">Petrohub</span>
            <span class="block truncate text-[11px] font-medium uppercase tracking-[0.18em] text-white/45">Gestão operacional</span>
          </span>
          <span
            v-if="sidebarOpen"
            class="hidden min-w-0 lg:block"
          >
            <span class="block truncate text-lg font-bold tracking-tight">Petrohub</span>
            <span class="block truncate text-[11px] font-medium uppercase tracking-[0.18em] text-white/45">Gestão operacional</span>
          </span>
        </NuxtLink>

        <UButton
          color="neutral"
          variant="ghost"
          icon="i-lucide-x"
          class="min-h-11 min-w-11 text-white hover:bg-white/10 lg:hidden"
          aria-label="Fechar menu"
          @click="mobileSidebarOpen = false"
        />
      </div>

      <div
        v-if="sidebarOpen"
        class="relative mx-3 mt-4 hidden rounded-xl border border-white/10 bg-white/[0.06] p-3 lg:block"
      >
        <p class="truncate text-xs font-medium text-white/55">
          Ambiente atual
        </p>
        <p class="mt-1 truncate text-sm font-semibold text-white/90">
          {{ auth.usuario?.terminalNome || auth.usuario?.empresaNome || 'Petrohub' }}
        </p>
      </div>

      <nav class="relative flex flex-1 flex-col gap-1 overflow-y-auto px-3 py-4 petro-scrollbar">
        <p
          v-if="sidebarOpen"
          class="mb-1 hidden px-3 text-[10px] font-semibold uppercase tracking-[0.18em] text-white/35 lg:block"
        >
          Navegação
        </p>

        <template
          v-for="sessao in sessoes"
          :key="sessao.slug"
        >
          <NuxtLink
            v-if="sessaoTemAcesso(sessao.slug)"
            :to="linkSessao(sessao.slug)"
            :title="!sidebarOpen ? sessao.label : undefined"
            class="group relative flex min-h-11 items-center gap-3 rounded-xl px-3 text-sm transition-all duration-200"
            :class="[
              isActive(sessao.slug)
                ? 'bg-white text-navy-900 shadow-lg shadow-black/10'
                : 'text-white/65 hover:bg-white/[0.08] hover:text-white',
              sessao.emBreve ? 'opacity-60' : '',
              sidebarOpen ? '' : 'lg:justify-center lg:px-0'
            ]"
          >
            <UIcon
              :name="sessao.icon"
              class="size-[18px] shrink-0"
              :class="isActive(sessao.slug) ? 'text-primary' : 'text-white/55 group-hover:text-white'"
            />
            <span class="min-w-0 flex-1 truncate lg:hidden">
              {{ sessao.label }}
            </span>
            <span
              v-if="sidebarOpen"
              class="hidden min-w-0 flex-1 truncate lg:block"
            >
              {{ sessao.label }}
            </span>
            <UBadge
              v-if="sidebarOpen && sessao.emBreve"
              color="neutral"
              variant="subtle"
              size="sm"
              class="hidden lg:inline-flex"
            >
              Em breve
            </UBadge>
          </NuxtLink>
        </template>
      </nav>

      <div class="relative border-t border-white/10 p-3">
        <div
          class="flex items-center gap-3 rounded-xl bg-white/[0.06] p-2.5"
          :class="sidebarOpen ? '' : 'lg:justify-center'"
        >
          <UAvatar
            :text="usuarioIniciais"
            size="sm"
            class="shrink-0 bg-primary text-white ring-2 ring-white/10"
          />
          <div class="min-w-0 flex-1 lg:hidden">
            <p class="truncate text-sm font-semibold">
              {{ auth.usuario?.nome }}
            </p>
            <p class="truncate text-xs text-white/45">
              {{ auth.usuario?.email }}
            </p>
          </div>
          <div
            v-if="sidebarOpen"
            class="hidden min-w-0 flex-1 lg:block"
          >
            <p class="truncate text-sm font-semibold">
              {{ auth.usuario?.nome }}
            </p>
            <p class="truncate text-xs text-white/45">
              {{ auth.usuario?.email }}
            </p>
          </div>
        </div>
      </div>
    </aside>

    <div class="flex min-h-screen min-w-0 flex-1 flex-col">
      <header class="sticky top-0 z-30 flex h-16 shrink-0 items-center gap-1.5 border-b border-default/80 bg-default/80 px-3 sm:gap-3 backdrop-blur-xl sm:px-6 lg:px-8">
        <UButton
          color="neutral"
          variant="ghost"
          icon="i-lucide-menu"
          class="min-h-11 min-w-11 lg:hidden"
          aria-label="Abrir menu"
          @click="mobileSidebarOpen = true"
        />
        <UButton
          color="neutral"
          variant="ghost"
          :icon="sidebarOpen ? 'i-lucide-panel-left-close' : 'i-lucide-panel-left-open'"
          class="hidden lg:inline-flex"
          :aria-label="sidebarOpen ? 'Recolher menu' : 'Expandir menu'"
          @click="sidebarOpen = !sidebarOpen"
        />

        <div
          class="min-w-0 flex-1"
          :class="basesItems.length > 1 ? 'hidden sm:block' : ''"
        >
          <p class="truncate text-[11px] font-semibold uppercase tracking-[0.16em] text-muted">
            {{ contextoAtual }}
          </p>
          <p class="truncate text-sm font-semibold text-highlighted">
            {{ auth.usuario?.terminalNome || auth.usuario?.empresaNome || 'PetroHub' }}
          </p>
        </div>

        <div
          class="flex min-w-0 items-center gap-1 sm:gap-1.5"
          :class="basesItems.length > 1 ? 'flex-1 sm:flex-none' : 'shrink-0'"
        >
          <USelect
            v-if="basesItems.length > 1"
            :model-value="auth.usuario?.terminalId ?? undefined"
            :items="basesItems"
            value-key="value"
            label-key="label"
            aria-label="Terminal ativo"
            class="min-w-0 flex-1 sm:w-44 sm:flex-none"
            :ui="{ base: 'max-sm:min-h-11 max-sm:text-base' }"
            @update:model-value="trocarBase(String($event))"
          />
          <UColorModeButton
            class="max-sm:min-h-11 max-sm:min-w-11"
            color="neutral"
            variant="ghost"
          />
          <UDropdownMenu :items="userMenu">
            <UButton
              color="neutral"
              variant="ghost"
              class="min-h-11 min-w-11 justify-center gap-2 px-1.5 sm:min-h-0 sm:min-w-0 sm:px-2.5"
              aria-label="Menu do usuário"
            >
              <UAvatar
                :text="usuarioIniciais"
                size="xs"
                class="bg-primary/10 text-primary"
              />
              <span class="hidden max-w-32 truncate text-sm sm:block">{{ auth.usuario?.nome }}</span>
              <UIcon
                name="i-lucide-chevron-down"
                class="hidden size-4 text-muted sm:block"
              />
            </UButton>
          </UDropdownMenu>
        </div>
      </header>

      <main class="app-content relative flex-1 overflow-x-hidden">
        <div
          v-if="!visualPiloto"
          class="pointer-events-none absolute inset-x-0 top-0 h-80 bg-[radial-gradient(circle_at_top_right,_rgba(30,77,140,0.10),_transparent_52%)] dark:bg-[radial-gradient(circle_at_top_right,_rgba(69,134,188,0.08),_transparent_52%)]"
        />
        <UContainer class="relative max-w-[96rem] px-4 py-6 sm:px-6 lg:px-8 lg:py-8">
          <slot />
        </UContainer>
      </main>
    </div>
  </div>
</template>
