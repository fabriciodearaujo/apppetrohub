<template>
  <div class="relative min-h-screen overflow-hidden bg-navy-950">
    <img
      src="/images/login-terminal.png"
      alt=""
      class="absolute inset-0 size-full object-cover"
      loading="eager"
      fetchpriority="high"
    >
    <div class="absolute inset-0 bg-navy-950/55" />
    <div class="absolute inset-0 bg-gradient-to-b from-navy-950/45 via-transparent to-navy-950/80" />
    <div class="absolute inset-0 bg-[radial-gradient(circle_at_center,_rgba(30,77,140,0.08),_rgba(7,18,34,0.35)_75%)]" />

    <header class="absolute inset-x-0 top-0 z-20 flex items-center justify-between px-5 py-5 sm:px-8">
      <NuxtLink
        to="/login"
        class="inline-flex items-center gap-3 text-white"
      >
        <span class="flex size-10 items-center justify-center rounded-xl border border-white/20 bg-white/10 backdrop-blur-md">
          <UIcon
            name="i-lucide-fuel"
            class="size-5"
          />
        </span>
        <span class="text-lg font-semibold tracking-wide">Petrohub</span>
      </NuxtLink>
      <div class="rounded-lg border border-white/15 bg-black/15 backdrop-blur-md">
        <UColorModeButton class="text-white hover:bg-white/10" />
      </div>
    </header>

    <main class="relative z-10 flex min-h-screen items-center justify-center px-4 py-24 sm:px-8">
      <slot />
    </main>

    <footer class="absolute inset-x-0 bottom-0 z-20 px-6 py-5 text-center text-xs text-white/65">
      Ambiente seguro · Petrohub
    </footer>
  </div>
</template>
