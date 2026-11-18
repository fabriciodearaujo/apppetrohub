<template>
  <div class="relative min-h-screen overflow-hidden bg-navy-950 lg:grid lg:grid-cols-[1.15fr_1fr]">
    <section
      class="relative hidden min-h-screen overflow-hidden lg:block"
      aria-label="Terminal Petroserra"
    >
      <img
        src="/images/petroserra-terminal-real.jpg"
        alt="Tanques e estrutura operacional de um terminal da Petroserra"
        width="1440"
        height="1440"
        class="absolute inset-0 size-full object-cover object-[50%_60%]"
        loading="eager"
        fetchpriority="high"
        decoding="async"
      >
      <div class="absolute inset-x-0 top-0 h-36 bg-gradient-to-b from-navy-950/65 to-transparent" />
      <div class="absolute inset-x-0 bottom-0 h-64 bg-gradient-to-t from-navy-950/85 to-transparent" />
      <div class="absolute inset-x-0 bottom-0 px-10 py-12 text-white xl:px-14">
        <p class="text-xs font-semibold uppercase tracking-[0.2em] text-white/75">
          PETROSERRA
        </p>
        <h2 class="mt-3 text-3xl font-semibold tracking-tight">
          Nossa operação. Nosso controle.
        </h2>
        <p class="mt-3 max-w-md text-sm leading-6 text-white/80">
          Informações conectadas para acompanhar cada etapa da operação.
        </p>
      </div>
    </section>

    <header class="absolute inset-x-0 top-0 z-20 flex items-center justify-between px-5 py-5 sm:px-8">
      <NuxtLink
        to="/login"
        class="inline-flex items-center gap-3 text-navy-950 dark:text-white lg:text-white"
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

    <main class="relative z-10 flex min-h-screen items-center justify-center bg-gray-100 px-4 py-24 sm:px-8 dark:bg-navy-950">
      <slot />
    </main>

    <footer class="absolute inset-x-0 bottom-0 z-20 px-6 py-5 text-center text-xs text-muted lg:left-[53.49%]">
      Ambiente seguro · Petrohub
    </footer>
  </div>
</template>
