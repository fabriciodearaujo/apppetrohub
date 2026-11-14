<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()

const id = String(route.params.id)

const { data: row, pending } = await useAsyncData(`ajuda-${id}`, async () => {
  const { data, error } = await client.from('ajuda').select('*').eq('id', id).maybeSingle()
  if (error) throw error
  if (!data) throw createError({ statusCode: 404, statusMessage: 'Solicitação não encontrada' })
  if (!auth.isAdmin && data.usuario_id !== auth.usuario?.id) {
    throw createError({ statusCode: 403, statusMessage: 'Sem permissão' })
  }
  return data
})

const { data: usuario } = await useAsyncData(`ajuda-user-${id}`, async () => {
  if (!row.value?.usuario_id) return null
  const { data } = await client
    .from('usuarios')
    .select('nome, nome_apelido, email')
    .eq('id', row.value.usuario_id)
    .maybeSingle()
  return data
})
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex items-center justify-between gap-3">
      <h1 class="text-2xl font-semibold">
        Detalhe da solicitação
      </h1>
      <UButton
        :to="auth.isAdmin ? '/suporte/fila' : '/suporte'"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard v-if="pending">
      <p class="text-sm text-muted">
        Carregando…
      </p>
    </UCard>

    <UCard v-else-if="row">
      <dl class="grid grid-cols-1 sm:grid-cols-2 gap-4 text-sm">
        <div>
          <dt class="text-xs uppercase text-muted">
            Nº controle
          </dt>
          <dd class="font-mono mt-1">
            {{ row.n_controle || '—' }}
          </dd>
        </div>
        <div>
          <dt class="text-xs uppercase text-muted">
            Status
          </dt>
          <dd class="mt-1">
            {{ row.status }}
          </dd>
        </div>
        <div>
          <dt class="text-xs uppercase text-muted">
            Solicitante
          </dt>
          <dd class="mt-1">
            {{ usuario?.nome_apelido || usuario?.nome || '—' }}
            <span
              v-if="usuario?.email"
              class="text-muted"
            > · {{ usuario.email }}</span>
          </dd>
        </div>
        <div>
          <dt class="text-xs uppercase text-muted">
            Data
          </dt>
          <dd class="mt-1">
            {{ new Date(row.data_criacao).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }}
          </dd>
        </div>
        <div class="sm:col-span-2">
          <dt class="text-xs uppercase text-muted">
            Título
          </dt>
          <dd class="mt-1 font-medium">
            {{ row.titulo || '—' }}
          </dd>
        </div>
        <div class="sm:col-span-2">
          <dt class="text-xs uppercase text-muted">
            Descrição
          </dt>
          <dd class="mt-1 whitespace-pre-wrap">
            {{ row.texto }}
          </dd>
        </div>
      </dl>
    </UCard>
  </div>
</template>
