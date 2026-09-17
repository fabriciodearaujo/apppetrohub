<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const toast = useToast()

const DOC_FIELDS = [
  { key: 'cipp', label: 'CIPP' },
  { key: 'civ', label: 'CIV' },
  { key: 'afericao', label: 'Aferição' },
  { key: 'tacografo', label: 'Tacógrafo' },
  { key: 'aet_fed', label: 'AET Fed' },
  { key: 'aet_ba', label: 'AET BA' },
  { key: 'aet_go', label: 'AET GO' },
  { key: 'aet_al', label: 'AET AL' },
  { key: 'aet_mg', label: 'AET MG' }
] as const

type DocKey = typeof DOC_FIELDS[number]['key']
type VeiculoDoc = Database['public']['Tables']['veiculos']['Row']

const busca = ref('')
const salvandoId = ref<string | null>(null)

const { data, pending, refresh } = await useAsyncData('frota-docs', async () => {
  return buscarTodasPaginas<VeiculoDoc>(async (inicio, fim) => {
    const { data, error } = await client
      .from('veiculos')
      .select('id, placa, cipp, civ, afericao, tacografo, aet_fed, aet_ba, aet_go, aet_al, aet_mg, status')
      .eq('status', 'ativo')
      .order('placa')
      .range(inicio, fim)
    return { data: data as VeiculoDoc[] | null, error }
  })
})

const filtrados = computed(() => {
  const q = busca.value.trim().toLowerCase()
  if (!q) return data.value ?? []
  return (data.value ?? []).filter(v => v.placa.toLowerCase().includes(q))
})

async function atualizarData(veiculo: VeiculoDoc, campo: DocKey, valor: string | null) {
  salvandoId.value = veiculo.id
  try {
    const payload: Database['public']['Tables']['veiculos']['Update'] = {
      [campo]: valor || null
    }
    const { error } = await client
      .from('veiculos')
      .update(payload)
      .eq('id', veiculo.id)
    if (error) throw error
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvandoId.value = null
  }
}

function vencido(dataStr: string | null) {
  if (!dataStr) return false
  return new Date(dataStr) < new Date(new Date().toDateString())
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Documentação
        </h1>
        <p class="text-sm text-muted mt-1">
          Datas de validade dos documentos por placa. Vermelho = vencido.
        </p>
      </div>
      <UButton
        to="/sessoes/frota"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UInput
      v-model="busca"
      icon="i-lucide-search"
      placeholder="Buscar placa…"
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
        <table class="w-full text-sm min-w-[900px]">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium sticky left-0 bg-elevated">
                Placa
              </th>
              <th
                v-for="doc in DOC_FIELDS"
                :key="doc.key"
                class="py-2 pr-3 font-medium whitespace-nowrap"
              >
                {{ doc.label }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="v in filtrados"
              :key="v.id"
              class="border-b border-default/60"
            >
              <td class="py-2 pr-3 font-mono font-medium sticky left-0 bg-elevated">
                {{ v.placa }}
                <UIcon
                  v-if="salvandoId === v.id"
                  name="i-lucide-loader-circle"
                  class="size-3.5 animate-spin inline ml-1 text-muted"
                />
              </td>
              <td
                v-for="doc in DOC_FIELDS"
                :key="doc.key"
                class="py-2 pr-3"
              >
                <input
                  type="date"
                  class="rounded-md border border-default bg-default px-2 py-1 text-xs w-[8.5rem]"
                  :class="vencido(v[doc.key]) ? 'text-red-600 border-red-400' : ''"
                  :value="v[doc.key] || ''"
                  @change="atualizarData(v, doc.key, ($event.target as HTMLInputElement).value || null)"
                >
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!filtrados.length"
          class="text-sm text-muted py-4"
        >
          Nenhum veículo ativo. Cadastre veículos primeiro.
        </p>
      </div>
    </UCard>
  </div>
</template>
