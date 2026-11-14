<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

type Ajuda = Database['public']['Tables']['ajuda']['Row']

const { data: usuarios } = await useAsyncData('suporte-users', async () => {
  if (!auth.isAdmin) return []
  const { data, error } = await client.from('usuarios').select('id, nome, nome_apelido')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData('suporte-fila', async () => {
  const proprioId = auth.usuario?.id
  if (!auth.isAdmin && !proprioId) return []

  let query = client
    .from('ajuda')
    .select('*')
    .order('data_criacao', { ascending: false })

  // Sem ser admin, a fila é a lista das próprias solicitações.
  if (!auth.isAdmin) query = query.eq('usuario_id', proprioId!)

  const { data, error } = await query
  if (error) throw error
  return data as Ajuda[]
})

const statusItems = [
  { label: 'Pendente', value: 'pendente' },
  { label: 'Em análise', value: 'em_analise' },
  { label: 'Desenvolvimento', value: 'desenvolvimento' },
  { label: 'Concluído', value: 'concluido' },
  { label: 'Cancelado', value: 'cancelado' }
]

function nomeUsuario(id: string | null) {
  if (!id) return '—'
  const u = usuarios.value?.find(x => x.id === id)
  return u?.nome_apelido || u?.nome || '—'
}

function formatData(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
}

async function atualizarStatus(row: Ajuda, status: string) {
  const { error } = await client.from('ajuda').update({ status }).eq('id', row.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  toast.add({ title: 'Status atualizado', color: 'success' })
  await refresh()
}

function corStatus(status: string) {
  if (status === 'concluido') return 'success'
  if (status === 'cancelado') return 'neutral'
  if (status === 'desenvolvimento') return 'primary'
  return 'warning'
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          {{ auth.isAdmin ? 'Fila de solicitações' : 'Minhas solicitações' }}
        </h1>
        <p class="text-sm text-muted mt-0.5">
          {{ auth.isAdmin
            ? 'Todas as solicitações de suporte.'
            : 'Acompanhe o andamento das solicitações que você abriu.' }}
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          v-if="!auth.isAdmin"
          to="/suporte"
          variant="soft"
          size="sm"
          icon="i-lucide-plus"
        >
          Nova solicitação
        </UButton>
        <UButton
          to="/suporte"
          variant="ghost"
          color="neutral"
          size="sm"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
      </div>
    </div>

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Data
              </th>
              <th class="py-2 pr-3 font-medium">
                Nº
              </th>
              <th
                v-if="auth.isAdmin"
                class="py-2 pr-3 font-medium"
              >
                Solicitante
              </th>
              <th class="py-2 pr-3 font-medium">
                Título
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in data || []"
              :key="row.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 text-muted whitespace-nowrap">
                {{ formatData(row.data_criacao) }}
              </td>
              <td class="py-3 pr-3 font-mono text-xs">
                {{ row.n_controle || '—' }}
              </td>
              <td
                v-if="auth.isAdmin"
                class="py-3 pr-3"
              >
                {{ nomeUsuario(row.usuario_id) }}
              </td>
              <td class="py-3 pr-3">
                {{ row.titulo || row.texto.slice(0, 40) }}
              </td>
              <td class="py-3 pr-3">
                <UBadge
                  :color="corStatus(row.status)"
                  variant="subtle"
                >
                  {{ statusItems.find(s => s.value === row.status)?.label || row.status }}
                </UBadge>
              </td>
              <td class="py-3 text-right whitespace-nowrap">
                <UButton
                  size="sm"
                  variant="soft"
                  :to="`/suporte/${row.id}`"
                >
                  Detalhe
                </UButton>
                <USelect
                  v-if="auth.isAdmin"
                  :model-value="row.status"
                  :items="statusItems"
                  value-key="value"
                  label-key="label"
                  size="sm"
                  class="inline-flex w-40 ml-2"
                  @update:model-value="(v) => atualizarStatus(row, String(v))"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!(data || []).length"
          class="text-sm text-muted py-4"
        >
          {{ auth.isAdmin
            ? 'Nenhuma solicitação.'
            : 'Você ainda não abriu nenhuma solicitação.' }}
        </p>
      </div>
    </UCard>
  </div>
</template>
