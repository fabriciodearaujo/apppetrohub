<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({
  middleware: ['auth']
})

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

if (!auth.isAdmin) {
  throw createError({ statusCode: 403, statusMessage: 'Acesso restrito a administradores' })
}

type UsuarioLista = Database['public']['Tables']['usuarios']['Row']

const { data, pending, refresh } = await useAsyncData('config-usuarios', async () => {
  const { data, error } = await client
    .from('usuarios')
    .select('*')
    .order('nome', { ascending: true })
  if (error) throw error
  return data as UsuarioLista[]
})

const editando = ref<UsuarioLista | null>(null)
const salvando = ref(false)

const niveis = [
  { label: '1 — Operacional', value: 1 },
  { label: '2 — Gerência', value: 2 },
  { label: '3 — Admin', value: 3 }
]

const statusOpts = [
  { label: 'Ativo', value: 'ativo' },
  { label: 'Inativo', value: 'inativo' },
  { label: 'Bloqueado', value: 'bloqueado' }
]

function abrirEdicao(u: UsuarioLista) {
  editando.value = { ...u }
}

async function salvar() {
  if (!editando.value) return
  salvando.value = true
  try {
    const { error } = await client
      .from('usuarios')
      .update({
        nome: editando.value.nome,
        nome_apelido: editando.value.nome_apelido,
        nivel: editando.value.nivel,
        status: editando.value.status,
        senha_temporaria: editando.value.senha_temporaria
      })
      .eq('id', editando.value.id)

    if (error) throw error
    toast.add({ title: 'Usuário atualizado', color: 'success' })
    editando.value = null
    await refresh()
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao salvar',
      color: 'error'
    })
  } finally {
    salvando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold">
          Usuários
        </h1>
        <p class="text-sm text-muted mt-1">
          Gestão de perfis da aplicação (tabela usuarios).
        </p>
      </div>
      <UButton
        to="/sessoes/configuracoes"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <div
        v-if="pending"
        class="text-muted text-sm"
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
                Nome
              </th>
              <th class="py-2 pr-3 font-medium">
                E-mail
              </th>
              <th class="py-2 pr-3 font-medium">
                Nível
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="u in data || []"
              :key="u.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3">
                {{ u.nome_apelido || u.nome }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ u.email }}
              </td>
              <td class="py-3 pr-3">
                {{ u.nivel }}
              </td>
              <td class="py-3 pr-3">
                <UBadge
                  :color="u.status === 'ativo' ? 'success' : 'neutral'"
                  variant="subtle"
                >
                  {{ u.status }}
                </UBadge>
              </td>
              <td class="py-3 text-right">
                <UButton
                  size="sm"
                  variant="soft"
                  icon="i-lucide-pencil"
                  @click="abrirEdicao(u)"
                >
                  Editar
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      :open="!!editando"
      title="Editar usuário"
      @update:open="(v: boolean) => { if (!v) editando = null }"
    >
      <template #body>
        <div
          v-if="editando"
          class="flex flex-col gap-4"
        >
          <UFormField label="Nome">
            <UInput
              v-model="editando.nome"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Apelido">
            <UInput
              :model-value="editando.nome_apelido ?? ''"
              class="w-full"
              @update:model-value="editando.nome_apelido = String($event || '') || null"
            />
          </UFormField>
          <UFormField label="Nível">
            <USelect
              v-model="editando.nivel"
              :items="niveis"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Status">
            <USelect
              v-model="editando.status"
              :items="statusOpts"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UCheckbox
            v-model="editando.senha_temporaria"
            label="Senha temporária (forçar troca no próximo login)"
          />
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="editando = null"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvando"
            @click="salvar"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
