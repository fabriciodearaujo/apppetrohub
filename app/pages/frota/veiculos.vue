<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { formatTanquesLitros, litrosParaM3, normalizarPlaca, parseTanquesLitros } from '~/utils/frota'
import { cadastroEhReboque, tipoCadastro, tipoPropriedade } from '~/utils/frotaClassificacao'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Veiculo = Database['public']['Tables']['veiculos']['Row']

const tab = ref<'veiculos' | 'reboques' | 'conjuntos'>('veiculos')
const busca = ref('')
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  id: '' as string,
  placa: '',
  renavam: '',
  tanquesLitros: '',
  transportadora_id: undefined as string | undefined,
  categoria: 'veiculo' as 'veiculo' | 'reboque',
  tipo: 'proprio',
  status: 'ativo'
})

const { data: transportadoras } = await useAsyncData('frota-tr-opts', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client
      .from('transportadoras')
      .select('id, nome')
      .eq('situacao', 'ativa')
      .order('nome')
      .range(inicio, fim)
    return { data, error }
  })
})

const { data, pending, refresh } = await useAsyncData('frota-veiculos', async () => {
  return buscarTodasPaginas<Veiculo>(async (inicio, fim) => {
    const { data, error } = await client.from('veiculos').select('*').order('placa').range(inicio, fim)
    return { data: data as Veiculo[] | null, error }
  })
})

const { data: motoristas } = await useAsyncData('frota-mot-opts', async () => {
  return buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client
      .from('motoristas')
      .select('id, nome')
      .eq('situacao', 'ativo')
      .order('nome')
      .range(inicio, fim)
    return { data, error }
  })
})

const { data: conjuntos, pending: pendingConj, refresh: refreshConj } = await useAsyncData('frota-conjuntos', async () => {
  const { data, error } = await client
    .from('conjuntos')
    .select('id, observacao, motorista_id, cavalo_id, reboque_um_id, reboque_dois_id')
    .order('created_at', { ascending: false })
  if (error) throw error
  return data
})

function nomeTransportadora(id: string | null) {
  if (!id) return '—'
  return transportadoras.value?.find(t => t.id === id)?.nome || '—'
}

function placaById(id: string | null | undefined) {
  if (!id) return '—'
  return data.value?.find(v => v.id === id)?.placa || '—'
}

function motoristaById(id: string | null | undefined) {
  if (!id) return '—'
  return motoristas.value?.find(m => m.id === id)?.nome || '—'
}

const idsReboquesVinculados = computed(() => new Set(
  (conjuntos.value ?? []).flatMap(conjunto => [
    conjunto.reboque_um_id,
    conjunto.reboque_dois_id
  ]).filter((id): id is string => Boolean(id))
))

function ehReboque(veiculo: Veiculo) {
  return idsReboquesVinculados.value.has(veiculo.id) || cadastroEhReboque(veiculo)
}

function descricaoReboque(id: string | null | undefined) {
  if (!id) return '—'
  const reboque = data.value?.find(v => v.id === id)
  if (!reboque) return '—'
  const capacidade = formatTanquesLitros(reboque.tanques)
  return capacidade === '—' ? reboque.placa : `${reboque.placa} · ${capacidade} L`
}

const filtrados = computed(() => {
  const q = busca.value.trim().toLowerCase()
  return (data.value ?? [])
    .filter(veiculo => tab.value === 'reboques' ? ehReboque(veiculo) : !ehReboque(veiculo))
    .filter(v => !q
      || v.placa.toLowerCase().includes(q)
      || (v.renavam || '').includes(q)
      || nomeTransportadora(v.transportadora_id).toLowerCase().includes(q))
})

const trItems = computed(() =>
  (transportadoras.value ?? []).map(t => ({ label: t.nome, value: t.id }))
)
const veiculoItems = computed(() =>
  (data.value ?? [])
    .filter(veiculo => !ehReboque(veiculo))
    .map(v => ({ label: v.placa, value: v.id }))
)
const reboqueItems = computed(() =>
  (data.value ?? [])
    .filter(ehReboque)
    .map(v => ({ label: v.placa, value: v.id }))
)
const motoristaItems = computed(() =>
  (motoristas.value ?? []).map(m => ({ label: m.nome, value: m.id }))
)

function novo() {
  Object.assign(form, {
    id: '',
    placa: '',
    renavam: '',
    tanquesLitros: '',
    transportadora_id: undefined,
    categoria: tab.value === 'reboques' ? 'reboque' : 'veiculo',
    tipo: 'proprio',
    status: 'ativo'
  })
  open.value = true
}

function editar(v: Veiculo) {
  Object.assign(form, {
    id: v.id,
    placa: v.placa,
    renavam: v.renavam || '',
    tanquesLitros: v.tanques?.length ? formatTanquesLitros(v.tanques).replace('—', '') : '',
    transportadora_id: v.transportadora_id || undefined,
    categoria: ehReboque(v) ? 'reboque' : 'veiculo',
    tipo: tipoPropriedade(v.tipo),
    status: v.status
  })
  open.value = true
}

async function salvar() {
  const placa = normalizarPlaca(form.placa)
  if (placa.length < 6) {
    toast.add({ title: 'Informe uma placa válida.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const reboque = form.categoria === 'reboque'
    const litros = reboque ? parseTanquesLitros(form.tanquesLitros) : []
    if (reboque && !litros.length) {
      toast.add({ title: 'Informe ao menos um compartimento do reboque.', color: 'warning' })
      return
    }
    const payload = {
      placa,
      renavam: form.renavam.trim() || null,
      tanques: litrosParaM3(litros),
      transportadora_id: form.transportadora_id || null,
      tipo: tipoCadastro(form.tipo, reboque),
      status: form.status
    }
    if (form.id) {
      const { error } = await client.from('veiculos').update(payload).eq('id', form.id)
      if (error) throw error
    } else {
      const { error } = await client.from('veiculos').insert(payload)
      if (error) throw error
    }
    toast.add({ title: 'Veículo salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(v: Veiculo) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: `Excluir veículo ${v.placa}?`,
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('veiculos').delete().eq('id', v.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  toast.add({ title: 'Excluído', color: 'success' })
  await refresh()
}

const openConj = ref(false)
const salvandoConj = ref(false)
const formConj = reactive({
  motorista_id: undefined as string | undefined,
  cavalo_id: undefined as string | undefined,
  reboque_um_id: undefined as string | undefined,
  reboque_dois_id: undefined as string | undefined,
  observacao: ''
})

function novoConjunto() {
  Object.assign(formConj, {
    motorista_id: undefined,
    cavalo_id: undefined,
    reboque_um_id: undefined,
    reboque_dois_id: undefined,
    observacao: ''
  })
  openConj.value = true
}

async function salvarConjunto() {
  salvandoConj.value = true
  try {
    const { error } = await client.from('conjuntos').insert({
      motorista_id: formConj.motorista_id || null,
      cavalo_id: formConj.cavalo_id || null,
      reboque_um_id: formConj.reboque_um_id || null,
      reboque_dois_id: formConj.reboque_dois_id || null,
      observacao: formConj.observacao.trim() || null
    })
    if (error) throw error
    toast.add({ title: 'Conjunto salvo', color: 'success' })
    openConj.value = false
    await refreshConj()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvandoConj.value = false
  }
}

async function removerConjunto(id: string) {
  const ok = await confirmDialog({
    title: 'Excluir',
    description: 'Excluir este conjunto?',
    confirmLabel: 'Excluir'
  })
  if (!ok) return
  const { error } = await client.from('conjuntos').delete().eq('id', id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refreshConj()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Gestão de frota
        </h1>
        <p class="text-sm text-muted mt-1">
          Cadastro separado de veículos, reboques e conjuntos.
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
          v-if="tab === 'veiculos'"
          icon="i-lucide-plus"
          @click="novo"
        >
          Novo veículo
        </UButton>
        <UButton
          v-else-if="tab === 'reboques'"
          icon="i-lucide-plus"
          @click="novo"
        >
          Novo reboque
        </UButton>
        <UButton
          v-else
          icon="i-lucide-plus"
          @click="novoConjunto"
        >
          Novo conjunto
        </UButton>
      </div>
    </div>

    <div class="flex gap-2">
      <UButton
        :variant="tab === 'veiculos' ? 'solid' : 'soft'"
        color="neutral"
        @click="tab = 'veiculos'"
      >
        Veículos
      </UButton>
      <UButton
        :variant="tab === 'reboques' ? 'solid' : 'soft'"
        color="neutral"
        @click="tab = 'reboques'"
      >
        Reboques
      </UButton>
      <UButton
        :variant="tab === 'conjuntos' ? 'solid' : 'soft'"
        color="neutral"
        @click="tab = 'conjuntos'"
      >
        Conjuntos
      </UButton>
    </div>

    <template v-if="tab !== 'conjuntos'">
      <UInput
        v-model="busca"
        icon="i-lucide-search"
        placeholder="Buscar placa, renavam ou transportadora…"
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
                  Placa
                </th>
                <th
                  v-if="tab === 'reboques'"
                  class="py-2 pr-3 font-medium"
                >
                  Compartimentos (L)
                </th>
                <th class="py-2 pr-3 font-medium">
                  Transportadora
                </th>
                <th class="py-2 pr-3 font-medium">
                  Tipo
                </th>
                <th class="py-2 pr-3 font-medium">
                  Status
                </th>
                <th class="py-2 font-medium" />
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="v in filtrados"
                :key="v.id"
                class="border-b border-default/60"
              >
                <td class="py-3 pr-3 font-medium font-mono">
                  {{ v.placa }}
                </td>
                <td
                  v-if="tab === 'reboques'"
                  class="py-3 pr-3 text-muted"
                >
                  {{ formatTanquesLitros(v.tanques) }}
                </td>
                <td class="py-3 pr-3">
                  {{ nomeTransportadora(v.transportadora_id) }}
                </td>
                <td class="py-3 pr-3 capitalize">
                  {{ tipoPropriedade(v.tipo) }}
                </td>
                <td class="py-3 pr-3">
                  <UBadge
                    :color="v.status === 'ativo' ? 'success' : 'neutral'"
                    variant="subtle"
                  >
                    {{ v.status }}
                  </UBadge>
                </td>
                <td class="py-3 text-right whitespace-nowrap">
                  <UButton
                    size="sm"
                    variant="ghost"
                    icon="i-lucide-pencil"
                    @click="editar(v)"
                  />
                  <UButton
                    size="sm"
                    variant="ghost"
                    color="error"
                    icon="i-lucide-trash-2"
                    @click="remover(v)"
                  />
                </td>
              </tr>
            </tbody>
          </table>
          <p
            v-if="!filtrados.length"
            class="text-sm text-muted py-4"
          >
            Nenhum {{ tab === 'reboques' ? 'reboque' : 'veículo' }} encontrado.
          </p>
        </div>
      </UCard>
    </template>

    <template v-else>
      <UCard>
        <div
          v-if="pendingConj"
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
                  Motorista
                </th>
                <th class="py-2 pr-3 font-medium">
                  Cavalo
                </th>
                <th class="py-2 pr-3 font-medium">
                  Reboque 1
                </th>
                <th class="py-2 pr-3 font-medium">
                  Reboque 2
                </th>
                <th class="py-2 font-medium" />
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="c in conjuntos || []"
                :key="c.id"
                class="border-b border-default/60"
              >
                <td class="py-3 pr-3">
                  {{ motoristaById(c.motorista_id) }}
                </td>
                <td class="py-3 pr-3 font-mono">
                  {{ placaById(c.cavalo_id) }}
                </td>
                <td class="py-3 pr-3 font-mono">
                  {{ descricaoReboque(c.reboque_um_id) }}
                </td>
                <td class="py-3 pr-3 font-mono">
                  {{ descricaoReboque(c.reboque_dois_id) }}
                </td>
                <td class="py-3 text-right">
                  <UButton
                    size="sm"
                    variant="ghost"
                    color="error"
                    icon="i-lucide-trash-2"
                    @click="removerConjunto(c.id)"
                  />
                </td>
              </tr>
            </tbody>
          </table>
          <p
            v-if="!(conjuntos || []).length"
            class="text-sm text-muted py-4"
          >
            Nenhum conjunto cadastrado.
          </p>
        </div>
      </UCard>
    </template>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="`${form.id ? 'Editar' : 'Novo'} ${form.categoria === 'reboque' ? 'reboque' : 'veículo'}`"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <UFormField
              label="Placa"
              required
            >
              <UInput
                v-model="form.placa"
                class="w-full uppercase"
                placeholder="ABC1D23"
              />
            </UFormField>
            <UFormField label="Renavam">
              <UInput
                v-model="form.renavam"
                class="w-full"
              />
            </UFormField>
          </div>
          <UFormField
            v-if="form.categoria === 'reboque'"
            label="Compartimentos (litros)"
            hint="Separe por vírgula, ex: 10000, 10000, 5000"
          >
            <UInput
              v-model="form.tanquesLitros"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Transportadora">
            <USelect
              v-model="form.transportadora_id"
              :items="trItems"
              value-key="value"
              label-key="label"
              placeholder="Opcional"
              class="w-full"
            />
          </UFormField>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
            <UFormField label="Tipo">
              <USelect
                v-model="form.tipo"
                :items="[{ label: 'Próprio', value: 'proprio' }, { label: 'Terceiro', value: 'terceiro' }]"
                value-key="value"
                label-key="label"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Status">
              <USelect
                v-model="form.status"
                :items="[{ label: 'Ativo', value: 'ativo' }, { label: 'Inativo', value: 'inativo' }]"
                value-key="value"
                label-key="label"
                class="w-full"
              />
            </UFormField>
          </div>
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

    <UModal
      v-model:open="openConj"
      :ui="{ content: 'sm:max-w-4xl' }"
      title="Novo conjunto"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <UFormField label="Motorista">
            <USelect
              v-model="formConj.motorista_id"
              :items="motoristaItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Cavalo">
            <USelect
              v-model="formConj.cavalo_id"
              :items="veiculoItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Reboque 1">
            <USelect
              v-model="formConj.reboque_um_id"
              :items="reboqueItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Reboque 2">
            <USelect
              v-model="formConj.reboque_dois_id"
              :items="reboqueItems"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>
          <UFormField label="Observação">
            <UInput
              v-model="formConj.observacao"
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
            @click="openConj = false"
          >
            Cancelar
          </UButton>
          <UButton
            :loading="salvandoConj"
            @click="salvarConjunto"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </UModal>
  </div>
</template>
