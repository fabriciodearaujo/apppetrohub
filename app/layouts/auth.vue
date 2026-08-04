<template>
  <div class="min-h-screen flex flex-col bg-zinc-100 dark:bg-zinc-900">
    <div class="absolute inset-0 bg-[radial-gradient(ellipse_at_top,_rgba(113,113,122,0.12),_transparent_55%)] dark:bg-[radial-gradient(ellipse_at_top,_rgba(161,161,170,0.08),_transparent_55%)]" />
    <header class="relative z-10 px-6 py-5 flex items-center justify-between">
      <NuxtLink
        to="/login"
        class="inline-flex items-center gap-2 text-zinc-900 dark:text-zinc-100 font-semibold tracking-wide"
      >
        <span class="size-8 rounded-lg bg-zinc-200 dark:bg-zinc-800 border border-zinc-300 dark:border-zinc-700 flex items-center justify-center">
          <UIcon
            name="i-lucide-fuel"
            class="size-4 text-zinc-700 dark:text-zinc-300"
          />
        </span>
        Petrohub
      </NuxtLink>
      <UColorModeButton />
    </header>
    <main class="relative z-10 flex-1 flex items-center justify-center px-4 pb-12">
      <slot />
    </main>
  </div>
</template>
