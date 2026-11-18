<template>
  <div class="relative min-h-screen overflow-hidden bg-navy-950">
    <div
      class="pointer-events-none absolute inset-0"
      aria-hidden="true"
    >
      <img
        src="/images/petroserra-terminal-real.jpg"
        alt=""
        width="1440"
        height="1440"
        class="absolute inset-0 size-full object-cover object-[50%_60%]"
        loading="eager"
        fetchpriority="high"
        decoding="async"
      >
      <div class="absolute inset-0 bg-navy-950/20" />
      <div class="absolute inset-0 bg-gradient-to-b from-navy-950/35 via-transparent to-navy-950/45" />
    </div>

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
      <div class="rounded-lg border border-default bg-default/80">
        <UColorModeButton />
      </div>
    </header>

    <main class="relative z-10 flex min-h-screen items-center justify-center px-4 py-24 sm:px-8">
      <slot />
    </main>

    <footer class="absolute inset-x-0 bottom-0 z-20 px-6 py-5 text-center text-xs text-white/75">
      Petroserra
    </footer>
  </div>
</template>
