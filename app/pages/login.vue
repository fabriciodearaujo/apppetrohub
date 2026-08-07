<script setup lang="ts">
definePageMeta({
  layout: 'auth',
  middleware: ['guest']
})

const auth = useAuthStore()
const toast = useToast()

const email = ref('')
const password = ref('')
const showPassword = ref(false)
const loading = ref(false)

async function onSubmit() {
  if (!email.value.trim() || !password.value) {
    toast.add({
      title: 'Preencha e-mail e senha.',
      color: 'warning'
    })
    return
  }

  loading.value = true
  try {
    const perfil = await auth.login(email.value, password.value)
    if (perfil?.senhaTemporaria) {
      await navigateTo('/escolher-senha')
      return
    }
    await navigateTo('/')
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao fazer login.',
      color: 'error'
    })
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <UCard class="w-full max-w-md border border-white/25 bg-white/90 shadow-2xl shadow-black/35 backdrop-blur-2xl dark:border-white/10 dark:bg-zinc-950/90">
    <template #header>
      <div class="flex flex-col gap-2 py-2">
        <div class="flex size-11 items-center justify-center rounded-xl bg-primary/10 text-primary">
          <UIcon
            name="i-lucide-shield-check"
            class="size-5"
          />
        </div>
        <p class="mt-2 text-xs font-semibold uppercase tracking-[0.18em] text-primary">
          Portal operacional
        </p>
        <h1 class="text-2xl font-semibold tracking-tight">
          Bem-vindo de volta
        </h1>
        <p class="text-sm text-muted">
          Entre com seu e-mail corporativo para acessar o Petrohub.
        </p>
      </div>
    </template>

    <form
      class="flex flex-col gap-4"
      @submit.prevent="onSubmit"
    >
      <UFormField
        label="E-mail"
        name="email"
        required
      >
        <UInput
          v-model="email"
          type="email"
          autocomplete="username"
          placeholder="Digite seu e-mail"
          icon="i-lucide-mail"
          size="lg"
          class="w-full"
        />
      </UFormField>

      <UFormField
        label="Senha"
        name="password"
        required
      >
        <UInput
          v-model="password"
          :type="showPassword ? 'text' : 'password'"
          autocomplete="current-password"
          placeholder="Digite sua senha"
          icon="i-lucide-lock"
          size="lg"
          class="w-full"
          :ui="{ trailing: 'pe-1' }"
        >
          <template #trailing>
            <UButton
              type="button"
              color="neutral"
              variant="link"
              size="sm"
              :icon="showPassword ? 'i-lucide-eye-off' : 'i-lucide-eye'"
              :aria-label="showPassword ? 'Ocultar senha' : 'Mostrar senha'"
              @click="showPassword = !showPassword"
            />
          </template>
        </UInput>
      </UFormField>

      <div class="flex justify-end">
        <UButton
          to="/esqueci-senha"
          variant="link"
          color="neutral"
          class="px-0"
        >
          Esqueci a senha
        </UButton>
      </div>

      <UButton
        type="submit"
        size="lg"
        block
        icon="i-lucide-log-in"
        :loading="loading"
      >
        Entrar
      </UButton>
    </form>

    <template #footer>
      <div class="flex items-center justify-center gap-1 text-sm">
        <span class="text-muted">Ainda não tem acesso?</span>
        <UButton
          to="/cadastro"
          variant="link"
          class="px-0"
        >
          Me cadastrar
        </UButton>
      </div>
    </template>
  </UCard>
</template>
