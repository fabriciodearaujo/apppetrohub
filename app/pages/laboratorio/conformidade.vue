<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { numOrNull } from '~/utils/operacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Analise = Database['public']['Tables']['analises_conformidade']['Row']

const dataIni = ref(new Date().toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  data_analise: new Date().toISOString().slice(0, 10),
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  produto_id: undefined as string | undefined,
  placa: '',
  amostra_ref: '',
  temperatura: '',
  densidade: '',
  resultado: 'conforme',
  observacao: ''
})

const { data: terminais } = await useAsyncData('conf-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('conf-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'lab-conformidade',
  async () => {
    let q = client
      .from('analises_conformidade')
      .select('*')
      .gte('data_analise', dataIni.value)
      .lte('data_analise', dataFim.value)
      .order('data_analise', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return data as Analise[]
  },
  { watch: [dataIni, dataFim, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const resultadoItems = [
  { label: 'Conforme', value: 'conforme' },
  { label: 'Não conforme', value: 'nao_conforme' },
  { label: 'Pendente', value: 'pendente' }
]

function nomeProduto(id: string | null) {
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function colorResultado(r: string) {
  if (r === 'conforme') return 'success' as const
  if (r === 'nao_conforme') return 'error' as const
  return 'warning' as const
}

function novo() {
  Object.assign(form, {
    data_analise: new Date().toISOString().slice(0, 10),
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    produto_id: undefined,
    placa: '',
    amostra_ref: '',
    temperatura: '',
    densidade: '',
    resultado: 'conforme',
    observacao: ''
  })
  open.value = true
}

async function salvar() {
  if (!form.produto_id) {
    toast.add({ title: 'Selecione o produto.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.from('analises_conformidade').insert({
      data_analise: form.data_analise,
      terminal_id: form.terminal_id || null,
      produto_id: form.produto_id,
      placa: form.placa.trim() || null,
      amostra_ref: form.amostra_ref.trim() || null,
      temperatura: numOrNull(form.temperatura),
      densidade: numOrNull(form.densidade),
      resultado: form.resultado,
      observacao: form.observacao.trim() || null,
      usuario_id: auth.usuario?.id || null
    })
    if (error) throw error
    toast.add({ title: 'Análise registrada', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(a: Analise) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir análise?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  await client.from('analises_conformidade').delete().eq('id', a.id)
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Análise de conformidade
        </h1>
        <p class="text-sm text-muted mt-1">
          Registro simples de amostras (conforme / não conforme).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/laboratorio/temp-densidade"
          variant="soft"
          icon="i-lucide-thermometer"
        >
          Temp/Dens
        </UButton>
        <UButton
          to="/sessoes/laboratorio"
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
          Nova análise
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-3">
        <UFormField label="De">
          <UInput
            v-model="dataIni"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Até">
          <UInput
            v-model="dataFim"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
      </div>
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
        Nenhuma análise no período.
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
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa / amostra
              </th>
              <th class="py-2 pr-3 font-medium">
                Temp.
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens.
              </th>
              <th class="py-2 pr-3 font-medium">
                Resultado
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="a in data"
              :key="a.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ a.data_analise.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeProduto(a.produto_id) }}
              </td>
              <td class="py-2.5 pr-3">
                {{ a.placa || a.amostra_ref || '—' }}
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.temperatura ?? '—' }}
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.densidade ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  :color="colorResultado(a.resultado)"
                  variant="subtle"
                >
                  {{ a.resultado.replace('_', ' ') }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  color="error"
                  @click="remover(a)"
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
      title="Nova análise"
    >
      <template #body>
        <div class="flex flex-col gap-3">
          <UFormField label="Data">
            <UInput
              v-model="form.data_analise"
              type="date"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Terminal">
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Produto"
            required
          >
            <USelect
              v-model="form.produto_id"
              :items="produtoItems"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Placa">
            <UInput
              v-model="form.placa"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Ref. amostra">
            <UInput
              v-model="form.amostra_ref"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Temperatura">
            <UInput
              v-model="form.temperatura"
              type="number"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Densidade">
            <UInput
              v-model="form.densidade"
              type="number"
              step="0.0001"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Resultado">
            <USelect
              v-model="form.resultado"
              :items="resultadoItems"
              class="w-full"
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
