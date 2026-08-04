<script setup lang="ts">
definePageMeta({
  layout: 'auth',
  middleware: ['guest']
})

const auth = useAuthStore()
const toast = useToast()

const email = ref('')
const loading = ref(false)
const enviado = ref(false)

async function onSubmit() {
  if (!email.value.trim()) {
    toast.add({ title: 'Informe o e-mail.', color: 'warning' })
    return
  }

  loading.value = true
  try {
    await auth.solicitarResetSenha(email.value)
    enviado.value = true
    toast.add({
      title: 'Link de redefinição enviado!',
      description: 'Verifique sua caixa de entrada.',
      color: 'success'
    })
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao enviar link.',
      color: 'error'
    })
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <UCard class="w-full max-w-md backdrop-blur-xl bg-zinc-50/95 dark:bg-zinc-800/90 shadow-2xl">
    <template #header>
      <div class="flex flex-col gap-1">
        <h1 class="text-xl font-semibold">
          Esqueci a senha
        </h1>
        <p class="text-sm text-muted">
          Enviaremos um link para redefinir sua senha.
        </p>
      </div>
    </template>

    <div
      v-if="enviado"
      class="flex flex-col items-center gap-3 text-center py-4"
    >
      <UIcon
        name="i-lucide-check-circle-2"
        class="size-12 text-success"
      />
      <p class="font-medium">
        Link enviado
      </p>
      <p class="text-sm text-muted">
        Se o e-mail existir na base, você receberá as instruções em instantes.
      </p>
      <UButton
        to="/login"
        variant="soft"
      >
        Voltar ao login
      </UButton>
    </div>

    <form
      v-else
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
          autocomplete="email"
          placeholder="Digite seu e-mail"
          icon="i-lucide-mail"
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
        Enviar link
      </UButton>

      <UButton
        to="/login"
        variant="ghost"
        color="neutral"
        block
      >
        Voltar
      </UButton>
    </form>
  </UCard>
</template>
