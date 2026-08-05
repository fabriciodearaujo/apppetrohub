<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const router = useRouter()
const auth = useAuthStore()

const empresaId = ref<string | undefined>(auth.usuario?.empresaId || undefined)

const { data: empresas } = await useAsyncData('mov-emp-list', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const empresaItems = computed(() =>
  (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id }))
)

function abrir() {
  if (!empresaId.value) return
  router.push({ path: '/estoques/contabil-fisico', query: { empresa: empresaId.value } })
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-lg">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Movimentação por empresa
        </h1>
        <p class="text-sm text-muted mt-1">
          Escolha a empresa e abra o razão contábil × físico.
        </p>
      </div>
      <UButton
        to="/sessoes/estoques"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <UFormField
        label="Empresa"
        required
      >
        <USelect
          v-model="empresaId"
          :items="empresaItems"
          class="w-full"
        />
      </UFormField>
      <div class="mt-4 flex justify-end">
        <UButton
          icon="i-lucide-arrow-right"
          :disabled="!empresaId"
          @click="abrir"
        >
          Abrir razão
        </UButton>
      </div>
    </UCard>
  </div>
</template>
