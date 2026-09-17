<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Transportadora = Database['public']['Tables']['transportadoras']['Row']

const busca = ref('')
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  id: '',
  nome: '',
  nome_dois: '',
  cnpj: '',
  inscricao_estadual: '',
  telefone_um: '',
  telefone_dois: '',
  situacao: 'ativa'
})

const { data, pending, refresh } = await useAsyncData('frota-transportadoras', async () => {
  return buscarTodasPaginas<Transportadora>(async (inicio, fim) => {
    const { data, error } = await client.from('transportadoras').select('*').order('nome').range(inicio, fim)
    return { data: data as Transportadora[] | null, error }
  })
})

const filtradas = computed(() => {
  const q = busca.value.trim().toLowerCase()
  if (!q) return data.value ?? []
  return (data.value ?? []).filter(t =>
    t.nome.toLowerCase().includes(q)
    || (t.cnpj || '').includes(q)
    || (t.nome_dois || '').toLowerCase().includes(q)
  )
})

function novo() {
  Object.assign(form, {
    id: '',
    nome: '',
    nome_dois: '',
    cnpj: '',
    inscricao_estadual: '',
    telefone_um: '',
    telefone_dois: '',
    situacao: 'ativa'
  })
  open.value = true
}

function editar(t: Transportadora) {
  Object.assign(form, {
    id: t.id,
    nome: t.nome,
    nome_dois: t.nome_dois || '',
    cnpj: t.cnpj || '',
    inscricao_estadual: t.inscricao_estadual || '',
    telefone_um: t.telefone_um || '',
    telefone_dois: t.telefone_dois || '',
    situacao: t.situacao
  })
  open.value = true
}

async function salvar() {
  if (!form.nome.trim()) {
    toast.add({ title: 'Informe o nome.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const payload = {
      nome: form.nome.trim(),
      nome_dois: form.nome_dois.trim() || null,
      cnpj: form.cnpj.trim() || null,
      inscricao_estadual: form.inscricao_estadual.trim() || null,
      telefone_um: form.telefone_um.trim() || null,
      telefone_dois: form.telefone_dois.trim() || null,
      situacao: form.situacao
    }
    if (form.id) {
      const { error } = await client.from('transportadoras').update(payload).eq('id', form.id)
      if (error) throw error
    } else {
      const { error } = await client.from('transportadoras').insert(payload)
      if (error) throw error
    }
    toast.add({ title: 'Transportadora salva', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(t: Transportadora) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: `Excluir transportadora "${t.nome}"?`,
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('transportadoras').delete().eq('id', t.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  toast.add({ title: 'Excluída', color: 'success' })
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Transportadoras
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro de transportadoras da frota.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/frota"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-plus"
          @click="novo"
        >
          Nova
        </UButton>
      </div>
    </div>

    <UInput
      v-model="busca"
      icon="i-lucide-search"
      placeholder="Buscar por nome ou CNPJ…"
      class="max-w-md"
    />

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
                Nome
              </th>
              <th class="py-2 pr-3 font-medium">
                CNPJ
              </th>
              <th class="py-2 pr-3 font-medium">
                Telefone
              </th>
              <th class="py-2 pr-3 font-medium">
                Situação
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="t in filtradas"
              :key="t.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ t.nome }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ t.cnpj || '—' }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ t.telefone_um || '—' }}
              </td>
              <td class="py-3 pr-3">
                <UBadge
                  :color="t.situacao === 'ativa' ? 'success' : 'neutral'"
                  variant="subtle"
                >
                  {{ t.situacao }}
                </UBadge>
              </td>
              <td class="py-3 text-right whitespace-nowrap">
                <UButton
                  size="sm"
                  variant="ghost"
                  icon="i-lucide-pencil"
                  @click="editar(t)"
                />
                <UButton
                  size="sm"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-trash-2"
                  @click="remover(t)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!filtradas.length"
          class="text-sm text-muted py-4"
        >
          Nenhuma transportadora encontrada.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="form.id ? 'Editar transportadora' : 'Nova transportadora'"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField
            label="Nome"
            required
          >
            <UInput
              v-model="form.nome"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Nome alternativo">
            <UInput
              v-model="form.nome_dois"
              class="w-full"
            />
          </UFormField>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <UFormField label="CNPJ">
              <UInput
                v-model="form.cnpj"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Inscrição estadual">
              <UInput
                v-model="form.inscricao_estadual"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Telefone 1">
              <UInput
                v-model="form.telefone_um"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Telefone 2">
              <UInput
                v-model="form.telefone_dois"
                class="w-full"
              />
            </UFormField>
          </div>
          <UFormField label="Situação">
            <USelect
              v-model="form.situacao"
              :items="[{ label: 'Ativa', value: 'ativa' }, { label: 'Inativa', value: 'inativa' }]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            color="neutral"
            variant="ghost"
            @click="open = false"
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
