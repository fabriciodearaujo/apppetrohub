<script setup lang="ts">
definePageMeta({
  layout: false
})

const user = useSupabaseUser()

watch(user, async (next) => {
  if (next) {
    const auth = useAuthStore()
    try {
      await auth.carregarPerfil(next.id)
      if (auth.precisaTrocarSenha) {
        await navigateTo('/escolher-senha')
        return
      }
      await navigateTo('/')
    } catch {
      await navigateTo('/login')
    }
  }
}, { immediate: true })
</script>

<template>
  <div class="min-h-screen flex items-center justify-center bg-default">
    <div class="flex flex-col items-center gap-3">
      <UIcon
        name="i-lucide-loader-circle"
        class="size-8 animate-spin text-primary"
      />
      <p class="text-sm text-muted">
        Confirmando autenticação…
      </p>
    </div>
  </div>
</template>
