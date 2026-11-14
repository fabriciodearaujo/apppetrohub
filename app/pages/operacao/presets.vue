<script setup lang="ts">
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import type { Database } from '~/types/database.types'
import { litros } from '~/utils/estoque'
import { numOrNull } from '~/utils/operacao'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()

type Preset = Database['public']['Tables']['presets']['Row']
type Registro = Database['public']['Tables']['preset_registro']['Row']

const tab = ref<'registro' | 'cadastro' | 'complementar'>('registro')
const dataMov = ref(dataHojeSaoPaulo())
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const salvando = ref(false)

const cadastro = reactive({
  preset_ref: '',
  produto_id: undefined as string | undefined,
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined
})

const formReg = reactive({
  preset_id: undefined as string | undefined,
  sd_inicial: '',
  sd_final: ''
})

const formComp = reactive({
  compl_carga: '',
  compl_descarga: '',
  consumo: '',
  afericao: '',
  observacoes: ''
})

const { data: terminais } = await useAsyncData('preset-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('preset-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: presets, refresh: refreshPresets } = await useAsyncData(
  'presets-cadastro',
  async () => {
    let q = client.from('presets').select('*').eq('ativo', true).order('preset_ref')
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Preset[]
  },
  { watch: [terminalId] }
)

const { data: registros, pending, refresh } = await useAsyncData(
  'preset-registros',
  async () => {
    let q = client
      .from('preset_registro')
      .select('*')
      .eq('data_mov', dataMov.value)
      .order('created_at', { ascending: false })
    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)
    const { data, error } = await q
    if (error) throw error
    return data as Registro[]
  },
  { watch: [dataMov, terminalId] }
)

const { data: orpDia } = await useAsyncData(
  'preset-orp',
  async () => {
    if (!terminalId.value) return 0
    const { data, error } = await client
      .from('movimentacoes_tanque')
      .select('saida_amb')
      .eq('terminal_id', terminalId.value)
      .gte('data_mov', `${dataMov.value}T00:00:00`)
      .lte('data_mov', `${dataMov.value}T23:59:59.999`)
    if (error) throw error
    return (data || []).reduce((s, r) => s + Number(r.saida_amb || 0), 0)
  },
  { watch: [dataMov, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const presetItems = computed(() =>
  (presets.value ?? []).map(p => ({
    label: `${p.preset_ref} · ${nomeProduto(p.produto_id)}`,
    value: p.id
  }))
)

const saidaCalc = computed(() => {
  const i = numOrNull(formReg.sd_inicial)
  const f = numOrNull(formReg.sd_final)
  if (i == null || f == null) return null
  return i - f
})

const totalSaidaPresets = computed(() =>
  (registros.value ?? [])
    .filter(r => r.tipo_registro === 'REGISTRO')
    .reduce((s, r) => s + Number(r.saida_registrada || 0), 0)
)

const diferencaOrp = computed(() => totalSaidaPresets.value - Number(orpDia.value || 0))

function nomeProduto(id: string | null | undefined) {
  const p = produtos.value?.find(x => x.id === id)
  return p?.nome_dois || p?.nome || '—'
}

function nomePreset(id: string | null) {
  return presets.value?.find(p => p.id === id)?.preset_ref || '—'
}

async function salvarCadastro() {
  if (!cadastro.preset_ref.trim() || !cadastro.produto_id || !cadastro.terminal_id) {
    toast.add({ title: 'Preencha referência, produto e terminal.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.from('presets').insert({
      preset_ref: cadastro.preset_ref.trim(),
      produto_id: cadastro.produto_id,
      terminal_id: cadastro.terminal_id
    })
    if (error) throw error
    toast.add({ title: 'Preset cadastrado', color: 'success' })
    cadastro.preset_ref = ''
    await refreshPresets()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function salvarRegistro() {
  const preset = presets.value?.find(p => p.id === formReg.preset_id)
  if (!preset || saidaCalc.value == null) {
    toast.add({ title: 'Selecione o preset e informe os saldos.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.from('preset_registro').insert({
      preset_id: preset.id,
      produto_id: preset.produto_id,
      terminal_id: preset.terminal_id,
      usuario_id: auth.usuario?.id || null,
      data_mov: dataMov.value,
      tipo_registro: 'REGISTRO',
      sd_inicial: numOrNull(formReg.sd_inicial),
      sd_final: numOrNull(formReg.sd_final),
      saida_registrada: saidaCalc.value
    })
    if (error) throw error
    toast.add({ title: 'Registro salvo', color: 'success' })
    formReg.preset_id = undefined
    formReg.sd_inicial = ''
    formReg.sd_final = ''
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function salvarComplementar() {
  if (!terminalId.value) {
    toast.add({ title: 'Selecione o terminal.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const totalOrp = Number(orpDia.value || 0)
    const totalPresets = totalSaidaPresets.value
    const dif = totalPresets - totalOrp
    const complCarga = numOrNull(formComp.compl_carga) || 0
    const complDesc = numOrNull(formComp.compl_descarga) || 0
    const consumo = numOrNull(formComp.consumo) || 0
    const afericao = numOrNull(formComp.afericao) || 0
    const difReal = dif - complCarga - complDesc - consumo - afericao

    const { error } = await client.from('preset_registro').insert({
      preset_id: null,
      terminal_id: terminalId.value,
      usuario_id: auth.usuario?.id || null,
      data_mov: dataMov.value,
      tipo_registro: 'COMPLEMENTAR',
      total_saida_presets: totalPresets,
      total_orp: totalOrp,
      diferenca: dif,
      compl_carga: complCarga,
      compl_descarga: complDesc,
      consumo,
      afericao,
      diferenca_real: difReal,
      observacoes: formComp.observacoes.trim() || null
    })
    if (error) throw error
    toast.add({ title: 'Complementar salvo', color: 'success' })
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function removerPreset(p: Preset) {
  const ok = await confirmDialog({
    title: 'Desativar',
    description: `Desativar preset ${p.preset_ref}?`,
    confirmLabel: 'Desativar'
  })
  if (!ok) return
  await client.from('presets').update({ ativo: false }).eq('id', p.id)
  await refreshPresets()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Registro de preset
        </h1>
        <p class="text-sm text-muted mt-1">
          Saldos diários dos presets e complementar vs ORP.
        </p>
      </div>
      <UButton
        to="/sessoes/operacao"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
        <UFormField label="Data">
          <UInput
            v-model="dataMov"
            type="date"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="terminalId"
            :items="terminalItems"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <div class="flex flex-wrap gap-2">
      <UButton
        :variant="tab === 'registro' ? 'solid' : 'soft'"
        color="neutral"
        size="sm"
        @click="tab = 'registro'"
      >
        Registro
      </UButton>
      <UButton
        :variant="tab === 'complementar' ? 'solid' : 'soft'"
        color="neutral"
        size="sm"
        @click="tab = 'complementar'"
      >
        Complementar
      </UButton>
      <UButton
        :variant="tab === 'cadastro' ? 'solid' : 'soft'"
        color="neutral"
        size="sm"
        @click="tab = 'cadastro'"
      >
        Cadastro
      </UButton>
    </div>

    <UCard v-if="tab === 'registro'">
      <div class="grid gap-3 md:grid-cols-4 items-end mb-4">
        <UFormField
          label="Preset"
          class="md:col-span-2"
        >
          <USelect
            v-model="formReg.preset_id"
            :items="presetItems"
            class="w-full"
          />
        </UFormField>
        <UFormField label="SD inicial">
          <UInput
            v-model="formReg.sd_inicial"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="SD final">
          <UInput
            v-model="formReg.sd_final"
            type="number"
            class="w-full"
          />
        </UFormField>
      </div>
      <div class="flex flex-wrap items-center justify-between gap-2 mb-4">
        <p class="text-sm">
          Saída calculada:
          <span class="font-semibold tabular-nums">{{ saidaCalc != null ? litros(saidaCalc) : '—' }}</span>
        </p>
        <UButton
          :loading="salvando"
          icon="i-lucide-check"
          @click="salvarRegistro"
        >
          Salvar registro
        </UButton>
      </div>

      <div
        v-if="pending"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <table
        v-else
        class="w-full text-sm"
      >
        <thead>
          <tr class="border-b border-default text-left text-muted">
            <th class="py-2 pr-3 font-medium">
              Preset
            </th>
            <th class="py-2 pr-3 font-medium">
              Produto
            </th>
            <th class="py-2 pr-3 font-medium text-right">
              Inicial
            </th>
            <th class="py-2 pr-3 font-medium text-right">
              Final
            </th>
            <th class="py-2 font-medium text-right">
              Saída
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="r in registros?.filter(x => x.tipo_registro === 'REGISTRO')"
            :key="r.id"
            class="border-b border-default/60"
          >
            <td class="py-2.5 pr-3">
              {{ nomePreset(r.preset_id) }}
            </td>
            <td class="py-2.5 pr-3">
              {{ nomeProduto(r.produto_id) }}
            </td>
            <td class="py-2.5 pr-3 text-right tabular-nums">
              {{ litros(r.sd_inicial) }}
            </td>
            <td class="py-2.5 pr-3 text-right tabular-nums">
              {{ litros(r.sd_final) }}
            </td>
            <td class="py-2.5 text-right tabular-nums font-medium">
              {{ litros(r.saida_registrada) }}
            </td>
          </tr>
        </tbody>
      </table>
    </UCard>

    <UCard v-else-if="tab === 'complementar'">
      <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4 mb-4">
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Total presets
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(totalSaidaPresets) }}
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            ORP (saídas tanque)
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(orpDia || 0) }}
          </p>
        </div>
        <div class="rounded-lg border border-default p-3">
          <p class="text-xs text-muted">
            Diferença
          </p>
          <p class="font-semibold tabular-nums">
            {{ litros(diferencaOrp) }}
          </p>
        </div>
      </div>
      <div class="grid gap-3 md:grid-cols-4 mb-4">
        <UFormField label="Compl. carga">
          <UInput
            v-model="formComp.compl_carga"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Compl. descarga">
          <UInput
            v-model="formComp.compl_descarga"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Consumo">
          <UInput
            v-model="formComp.consumo"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Aferição">
          <UInput
            v-model="formComp.afericao"
            type="number"
            class="w-full"
          />
        </UFormField>
      </div>
      <UFormField
        label="Observações"
        class="mb-4"
      >
        <UTextarea
          v-model="formComp.observacoes"
          class="w-full"
        />
      </UFormField>
      <div class="flex justify-end">
        <UButton
          :loading="salvando"
          @click="salvarComplementar"
        >
          Salvar complementar
        </UButton>
      </div>
    </UCard>

    <UCard v-else>
      <div class="grid gap-3 md:grid-cols-3 items-end mb-4">
        <UFormField label="Referência">
          <UInput
            v-model="cadastro.preset_ref"
            placeholder="Ex: P01"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="cadastro.produto_id"
            :items="produtoItems"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Terminal">
          <USelect
            v-model="cadastro.terminal_id"
            :items="terminalItems"
            class="w-full"
          />
        </UFormField>
      </div>
      <div class="flex justify-end mb-4">
        <UButton
          :loading="salvando"
          icon="i-lucide-plus"
          @click="salvarCadastro"
        >
          Cadastrar
        </UButton>
      </div>
      <table class="w-full text-sm">
        <thead>
          <tr class="border-b border-default text-left text-muted">
            <th class="py-2 pr-3 font-medium">
              Ref.
            </th>
            <th class="py-2 pr-3 font-medium">
              Produto
            </th>
            <th class="py-2 font-medium" />
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="p in presets"
            :key="p.id"
            class="border-b border-default/60"
          >
            <td class="py-2.5 pr-3 font-medium">
              {{ p.preset_ref }}
            </td>
            <td class="py-2.5 pr-3">
              {{ nomeProduto(p.produto_id) }}
            </td>
            <td class="py-2.5 text-right">
              <UButton
                size="xs"
                variant="ghost"
                color="error"
                @click="removerPreset(p)"
              >
                Desativar
              </UButton>
            </td>
          </tr>
        </tbody>
      </table>
    </UCard>
  </div>
</template>
