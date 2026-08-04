<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const auth = useAuthStore()
const toast = useToast()

const senhaAtual = ref('')
const novaSenha = ref('')
const confirmar = ref('')
const showAtual = ref(false)
const showNova = ref(false)
const loading = ref(false)

async function onSubmit() {
  if (!senhaAtual.value) {
    toast.add({ title: 'Informe a senha atual.', color: 'warning' })
    return
  }
  if (novaSenha.value.length < 6) {
    toast.add({ title: 'A nova senha deve ter pelo menos 6 caracteres.', color: 'warning' })
    return
  }
  if (!confirmar.value) {
    toast.add({ title: 'Confirme a nova senha.', color: 'warning' })
    return
  }
  if (novaSenha.value !== confirmar.value) {
    toast.add({ title: 'As senhas não coincidem.', color: 'warning' })
    return
  }
  if (novaSenha.value === senhaAtual.value) {
    toast.add({ title: 'A nova senha deve ser diferente da atual.', color: 'warning' })
    return
  }

  loading.value = true
  try {
    await auth.alterarSenha(senhaAtual.value, novaSenha.value)
    toast.add({ title: 'Senha alterada com sucesso!', color: 'success' })
    senhaAtual.value = ''
    novaSenha.value = ''
    confirmar.value = ''
    await navigateTo('/perfil')
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao alterar senha.',
      color: 'error'
    })
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-md">
    <div class="flex items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold">
          Alterar senha
        </h1>
        <p class="text-sm text-muted mt-1">
          Confirme a senha atual e defina uma nova.
        </p>
      </div>
      <UButton
        to="/perfil"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <form
        class="flex flex-col gap-4"
        @submit.prevent="onSubmit"
      >
        <UFormField
          label="Senha atual"
          required
        >
          <UInput
            v-model="senhaAtual"
            :type="showAtual ? 'text' : 'password'"
            autocomplete="current-password"
            size="lg"
            class="w-full"
          >
            <template #trailing>
              <UButton
                type="button"
                color="neutral"
                variant="link"
                size="sm"
                :icon="showAtual ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                @click="showAtual = !showAtual"
              />
            </template>
          </UInput>
        </UFormField>

        <UFormField
          label="Nova senha"
          required
        >
          <UInput
            v-model="novaSenha"
            :type="showNova ? 'text' : 'password'"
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
                :icon="showNova ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                @click="showNova = !showNova"
              />
            </template>
          </UInput>
        </UFormField>

        <UFormField
          label="Confirmar nova senha"
          required
        >
          <UInput
            v-model="confirmar"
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
  </div>
</template>
