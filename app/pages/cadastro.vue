<script setup lang="ts">
definePageMeta({
  layout: 'auth',
  middleware: ['guest']
})

const auth = useAuthStore()
const toast = useToast()

const form = reactive({
  nome: '',
  nome_apelido: '',
  email: '',
  celular: '',
  funcao: '',
  empresa: '',
  terminal: ''
})

const loading = ref(false)
const enviado = ref(false)

// Espelha a policy cadastros_insert_anon (migration 016) para o usuário não
// receber o erro cru de violação de RLS.
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

async function onSubmit() {
  const nome = form.nome.trim()
  const email = form.email.trim()

  if (nome.length < 3 || nome.length > 120) {
    toast.add({ title: 'Informe o nome completo, entre 3 e 120 caracteres.', color: 'warning' })
    return
  }

  if (!EMAIL_RE.test(email)) {
    toast.add({ title: 'Informe um e-mail válido.', color: 'warning' })
    return
  }

  loading.value = true
  try {
    await auth.solicitarCadastro({ ...form })
    enviado.value = true
    toast.add({
      title: 'Solicitação enviada!',
      description: 'Aguarde a aprovação do administrador.',
      color: 'success'
    })
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao enviar cadastro.',
      color: 'error'
    })
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <UCard class="w-full max-w-lg backdrop-blur-xl bg-zinc-50/95 dark:bg-zinc-800/90 shadow-2xl">
    <template #header>
      <div class="flex flex-col gap-1">
        <h1 class="text-xl font-semibold">
          Solicitar acesso
        </h1>
        <p class="text-sm text-muted">
          Seu cadastro ficará pendente até a aprovação.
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
        Cadastro enviado
      </p>
      <p class="text-sm text-muted">
        Você será notificado quando o acesso for liberado.
      </p>
      <UButton to="/login">
        Ir para o login
      </UButton>
    </div>

    <form
      v-else
      class="flex flex-col gap-4"
      @submit.prevent="onSubmit"
    >
      <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
        <UFormField
          label="Nome completo"
          required
          class="sm:col-span-2"
        >
          <UInput
            v-model="form.nome"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField label="Apelido">
          <UInput
            v-model="form.nome_apelido"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField
          label="E-mail"
          required
        >
          <UInput
            v-model="form.email"
            type="email"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField label="Celular">
          <UInput
            v-model="form.celular"
            placeholder="(99) 9 9999-9999"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField label="Função">
          <UInput
            v-model="form.funcao"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField label="Empresa">
          <UInput
            v-model="form.empresa"
            size="lg"
            class="w-full"
          />
        </UFormField>

        <UFormField label="Terminal">
          <UInput
            v-model="form.terminal"
            size="lg"
            class="w-full"
          />
        </UFormField>
      </div>

      <UButton
        type="submit"
        size="lg"
        block
        :loading="loading"
      >
        Enviar solicitação
      </UButton>

      <UButton
        to="/login"
        variant="ghost"
        color="neutral"
        block
      >
        Já tenho conta
      </UButton>
    </form>
  </UCard>
</template>
