<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Motorista = Database['public']['Tables']['motoristas']['Row']

const busca = ref('')
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  id: '',
  nome: '',
  nome_dois: '',
  cpf: '',
  cnh: '',
  categoria: '',
  telefone: '',
  telefone_dois: '',
  transportadora_id: undefined as string | undefined,
  situacao: 'ativo'
})

const { data: transportadoras } = await useAsyncData('frota-tr-mot', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client.from('transportadoras').select('id, nome').order('nome').range(inicio, fim)
    return { data, error }
  })
})

const { data, pending, refresh } = await useAsyncData('frota-motoristas', async () => {
  return buscarTodasPaginas<Motorista>(async (inicio, fim) => {
    const { data, error } = await client.from('motoristas').select('*').order('nome').range(inicio, fim)
    return { data: data as Motorista[] | null, error }
  })
})

function nomeTransportadora(id: string | null) {
  if (!id) return '—'
  return transportadoras.value?.find(t => t.id === id)?.nome || '—'
}

const filtrados = computed(() => {
  const q = busca.value.trim().toLowerCase()
  if (!q) return data.value ?? []
  return (data.value ?? []).filter(m =>
    m.nome.toLowerCase().includes(q)
    || (m.cpf || '').includes(q)
    || (m.cnh || '').includes(q)
    || nomeTransportadora(m.transportadora_id).toLowerCase().includes(q)
  )
})

const trItems = computed(() =>
  (transportadoras.value ?? []).map(t => ({ label: t.nome, value: t.id }))
)

function novo() {
  Object.assign(form, {
    id: '',
    nome: '',
    nome_dois: '',
    cpf: '',
    cnh: '',
    categoria: '',
    telefone: '',
    telefone_dois: '',
    transportadora_id: undefined,
    situacao: 'ativo'
  })
  open.value = true
}

function editar(m: Motorista) {
  Object.assign(form, {
    id: m.id,
    nome: m.nome,
    nome_dois: m.nome_dois || '',
    cpf: m.cpf || '',
    cnh: m.cnh || '',
    categoria: m.categoria || '',
    telefone: m.telefone || '',
    telefone_dois: m.telefone_dois || '',
    transportadora_id: m.transportadora_id || undefined,
    situacao: m.situacao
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
      cpf: form.cpf.replace(/\D/g, '') || null,
      cnh: form.cnh.trim() || null,
      categoria: form.categoria.trim() || null,
      telefone: form.telefone.trim() || null,
      telefone_dois: form.telefone_dois.trim() || null,
      transportadora_id: form.transportadora_id || null,
      situacao: form.situacao
    }
    if (form.id) {
      const { error } = await client.from('motoristas').update(payload).eq('id', form.id)
      if (error) throw error
    } else {
      const { error } = await client.from('motoristas').insert(payload)
      if (error) throw error
    }
    toast.add({ title: 'Motorista salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(m: Motorista) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: `Excluir motorista "${m.nome}"?`,
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('motoristas').delete().eq('id', m.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  toast.add({ title: 'Excluído', color: 'success' })
  await refresh()
}

function maskCpf(cpf: string | null) {
  if (!cpf) return '—'
  if (cpf.length < 11) return cpf
  return `***.${cpf.slice(3, 6)}.${cpf.slice(6, 9)}-**`
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Motoristas
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro de motoristas. CPF parcialmente mascarado na lista.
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
          Novo
        </UButton>
      </div>
    </div>

    <UInput
      v-model="busca"
      icon="i-lucide-search"
      placeholder="Buscar nome, CPF ou CNH…"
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
                CPF
              </th>
              <th class="py-2 pr-3 font-medium">
                CNH
              </th>
              <th class="py-2 pr-3 font-medium">
                Transportadora
              </th>
              <th class="py-2 pr-3 font-medium">
                Situação
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="m in filtrados"
              :key="m.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ m.nome }}
              </td>
              <td class="py-3 pr-3 font-mono text-muted">
                {{ maskCpf(m.cpf) }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ m.cnh || '—' }}{{ m.categoria ? ` (${m.categoria})` : '' }}
              </td>
              <td class="py-3 pr-3">
                {{ nomeTransportadora(m.transportadora_id) }}
              </td>
              <td class="py-3 pr-3">
                <UBadge
                  :color="m.situacao === 'ativo' ? 'success' : 'neutral'"
                  variant="subtle"
                >
                  {{ m.situacao }}
                </UBadge>
              </td>
              <td class="py-3 text-right whitespace-nowrap">
                <UButton
                  size="sm"
                  variant="ghost"
                  icon="i-lucide-pencil"
                  @click="editar(m)"
                />
                <UButton
                  size="sm"
                  variant="ghost"
                  color="error"
                  icon="i-lucide-trash-2"
                  @click="remover(m)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!filtrados.length"
          class="text-sm text-muted py-4"
        >
          Nenhum motorista encontrado.
        </p>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="form.id ? 'Editar motorista' : 'Novo motorista'"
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
          <UFormField label="Apelido / nome 2">
            <UInput
              v-model="form.nome_dois"
              class="w-full"
            />
          </UFormField>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <UFormField label="CPF">
              <UInput
                v-model="form.cpf"
                class="w-full"
              />
            </UFormField>
            <UFormField label="CNH">
              <UInput
                v-model="form.cnh"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Categoria">
              <UInput
                v-model="form.categoria"
                class="w-full"
                placeholder="E"
              />
            </UFormField>
            <UFormField label="Telefone">
              <UInput
                v-model="form.telefone"
                class="w-full"
              />
            </UFormField>
          </div>
          <UFormField label="Transportadora">
            <USelect
              v-model="form.transportadora_id"
              :items="trItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Situação">
            <USelect
              v-model="form.situacao"
              :items="[{ label: 'Ativo', value: 'ativo' }, { label: 'Inativo', value: 'inativo' }]"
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
