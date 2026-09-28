<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Row = Database['public']['Tables']['docs_juridicos']['Row']

const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)
const categoriaFiltro = ref<string | undefined>()

const form = reactive({
  titulo: '',
  categoria: 'contrato',
  processo_id: undefined as string | undefined,
  vigencia_fim: '',
  arquivo_url: '',
  observacao: ''
})

const { data: processos } = await useAsyncData('jur-docs-proc', async () => {
  const { data, error } = await client.from('processos_juridicos').select('id, numero, tipo, parte').order('numero')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'juridico-documentos',
  async () => {
    let q = client.from('docs_juridicos').select('*').order('created_at', { ascending: false })
    if (categoriaFiltro.value) q = q.eq('categoria', categoriaFiltro.value)
    const { data, error } = await q
    if (error) throw error
    return data as Row[]
  },
  { watch: [categoriaFiltro] }
)

const processoItems = computed(() =>
  (processos.value ?? []).map(p => ({
    label: [p.numero, p.tipo, p.parte].filter(Boolean).join(' — ') || p.id.slice(0, 8),
    value: p.id
  }))
)

const categoriaItems = [
  { label: 'Contrato', value: 'contrato' },
  { label: 'Parecer', value: 'parecer' },
  { label: 'Licença', value: 'licenca' },
  { label: 'Procuração', value: 'procuração' },
  { label: 'Outro', value: 'outro' }
]

function nomeProcesso(id: string | null) {
  if (!id) return '—'
  const p = processos.value?.find(x => x.id === id)
  if (!p) return '—'
  return p.numero || p.parte || p.tipo || '—'
}

function labelCategoria(c: string) {
  return categoriaItems.find(i => i.value === c)?.label || c
}

function novo() {
  editId.value = null
  Object.assign(form, {
    titulo: '',
    categoria: 'contrato',
    processo_id: undefined,
    vigencia_fim: '',
    arquivo_url: '',
    observacao: ''
  })
  open.value = true
}

function editar(r: Row) {
  editId.value = r.id
  Object.assign(form, {
    titulo: r.titulo || '',
    categoria: r.categoria,
    processo_id: r.processo_id || undefined,
    vigencia_fim: r.vigencia_fim || '',
    arquivo_url: r.arquivo_url || '',
    observacao: r.observacao || ''
  })
  open.value = true
}

async function salvar() {
  if (!form.titulo.trim()) {
    toast.add({ title: 'Informe o título.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const body = {
      titulo: form.titulo.trim(),
      categoria: form.categoria,
      processo_id: form.processo_id || null,
      vigencia_fim: form.vigencia_fim || null,
      arquivo_url: form.arquivo_url.trim() || null,
      observacao: form.observacao.trim() || null,
      created_by: auth.usuario?.id || null
    }
    if (editId.value) {
      const { created_by: _, ...upd } = body
      const { error } = await client.from('docs_juridicos').update(upd).eq('id', editId.value)
      if (error) throw error
    } else {
      const { error } = await client.from('docs_juridicos').insert(body)
      if (error) throw error
    }
    toast.add({ title: 'Documento salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(r: Row) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir documento?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('docs_juridicos').delete().eq('id', r.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Documentos jurídicos
        </h1>
        <p class="text-sm text-muted mt-1">
          Contratos, pareceres, licenças e procurações.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/juridico"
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

    <UCard>
      <UFormField
        label="Categoria"
        class="max-w-xs"
      >
        <USelect
          v-model="categoriaFiltro"
          :items="categoriaItems"
          placeholder="Todas"
          class="w-full"
        />
      </UFormField>
    </UCard>

    <UCard>
      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!data?.length"
        class="text-sm text-muted"
      >
        Nenhum documento cadastrado.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Título
              </th>
              <th class="py-2 pr-3 font-medium">
                Categoria
              </th>
              <th class="py-2 pr-3 font-medium">
                Processo
              </th>
              <th class="py-2 pr-3 font-medium">
                Vigência
              </th>
              <th class="py-2 pr-3 font-medium">
                Arquivo
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="r in data"
              :key="r.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ r.titulo }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  color="neutral"
                >
                  {{ labelCategoria(r.categoria) }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProcesso(r.processo_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ r.vigencia_fim?.split('-').reverse().join('/') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <a
                  v-if="r.arquivo_url"
                  :href="r.arquivo_url"
                  target="_blank"
                  rel="noopener"
                  class="text-primary underline"
                >
                  Abrir
                </a>
                <span v-else>—</span>
              </td>
              <td class="py-2.5 text-right whitespace-nowrap">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="editar(r)"
                >
                  Editar
                </UButton>
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(r)"
                >
                  Excluir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="editId ? 'Editar documento' : 'Novo documento'"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField
            label="Título"
            required
          >
            <UInput
              v-model="form.titulo"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Categoria">
            <USelect
              v-model="form.categoria"
              :items="categoriaItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Processo">
            <USelect
              v-model="form.processo_id"
              :items="processoItems"
              placeholder="Nenhum"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Vigência até">
            <UInput
              v-model="form.vigencia_fim"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="URL do arquivo">
            <UInput
              v-model="form.arquivo_url"
              class="w-full"
              placeholder="https://"
            />
          </UFormField>
          <UFormField label="Obs.">
            <UTextarea
              v-model="form.observacao"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <div class="flex justify-end gap-2">
          <UButton
            variant="ghost"
            color="neutral"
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
