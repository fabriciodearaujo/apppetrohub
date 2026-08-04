<script setup lang="ts">
definePageMeta({
  layout: 'auth'
})

const auth = useAuthStore()
const toast = useToast()
const user = useSupabaseUser()

const password = ref('')
const confirm = ref('')
const showPassword = ref(false)
const loading = ref(false)
const sucesso = ref(false)

async function onSubmit() {
  if (password.value.length < 6) {
    toast.add({ title: 'A senha deve ter pelo menos 6 caracteres.', color: 'warning' })
    return
  }
  if (password.value !== confirm.value) {
    toast.add({ title: 'As senhas não coincidem.', color: 'warning' })
    return
  }
  if (!user.value) {
    toast.add({
      title: 'Sessão de recuperação inválida.',
      description: 'Abra novamente o link do e-mail.',
      color: 'error'
    })
    return
  }

  loading.value = true
  try {
    await auth.redefinirSenha(password.value)
    sucesso.value = true
    toast.add({ title: 'Senha redefinida com sucesso!', color: 'success' })
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao redefinir senha.',
      color: 'error'
    })
  } finally {
    loading.value = false
  }
}

async function irParaLogin() {
  await auth.logout()
}
</script>

<template>
  <UCard class="w-full max-w-md backdrop-blur-xl bg-zinc-50/95 dark:bg-zinc-800/90 shadow-2xl">
    <template #header>
      <div class="flex flex-col gap-1">
        <h1 class="text-xl font-semibold">
          Redefinir senha
        </h1>
        <p class="text-sm text-muted">
          Defina uma nova senha para a sua conta.
        </p>
      </div>
    </template>

    <div
      v-if="sucesso"
      class="flex flex-col items-center gap-3 text-center py-4"
    >
      <UIcon
        name="i-lucide-check-circle-2"
        class="size-12 text-success"
      />
      <p class="font-medium">
        Senha atualizada
      </p>
      <UButton @click="irParaLogin">
        Ir para o login
      </UButton>
    </div>

    <form
      v-else
      class="flex flex-col gap-4"
      @submit.prevent="onSubmit"
    >
      <UFormField
        label="Nova senha"
        required
      >
        <UInput
          v-model="password"
          :type="showPassword ? 'text' : 'password'"
          autocomplete="new-password"
          size="lg"
          class="w-full"
        >
          <template #trailing>
            <UButton
              type="button"
              color="neutral"
              variant="link"
              size="sm"
              :icon="showPassword ? 'i-lucide-eye-off' : 'i-lucide-eye'"
              @click="showPassword = !showPassword"
            />
          </template>
        </UInput>
      </UFormField>

      <UFormField
        label="Confirmar senha"
        required
      >
        <UInput
          v-model="confirm"
          type="password"
          autocomplete="new-password"
          size="lg"
          class="w-full"
        />
      </UFormField>

      <UButton
        type="submit"
        size="lg"
        block
        :loading="loading"
      >
        Salvar nova senha
      </UButton>
    </form>
  </UCard>
</template>
