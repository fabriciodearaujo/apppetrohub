<script setup lang="ts">
definePageMeta({
  middleware: ['auth']
})

const auth = useAuthStore()

const campos = computed(() => [
  { label: 'Nome', value: auth.usuario?.nome },
  { label: 'E-mail', value: auth.usuario?.email },
  { label: 'Nível', value: String(auth.usuario?.nivel ?? '-') },
  { label: 'Empresa', value: auth.usuario?.empresaNome || '—' },
  { label: 'Terminal', value: auth.usuario?.terminalNome || '—' },
  { label: 'Status', value: auth.usuario?.status || '—' }
])
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold">
          Meu perfil
        </h1>
        <p class="text-sm text-muted mt-1">
          Dados carregados da tabela usuarios no Supabase novo.
        </p>
      </div>
      <UButton
        to="/"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <dl class="grid grid-cols-1 sm:grid-cols-2 gap-4">
        <div
          v-for="campo in campos"
          :key="campo.label"
          class="flex flex-col gap-1"
        >
          <dt class="text-xs uppercase tracking-wide text-muted">
            {{ campo.label }}
          </dt>
          <dd class="font-medium">
            {{ campo.value }}
          </dd>
        </div>
      </dl>
    </UCard>

    <UButton
      to="/alterar-senha"
      icon="i-lucide-key-round"
      variant="soft"
      class="self-start"
    >
      Alterar senha
    </UButton>
  </div>
</template>
