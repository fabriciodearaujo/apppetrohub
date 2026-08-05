<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { isAlcoolProduto, volume20FromAmb } from '~/utils/conversao'
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const confirmDialog = useConfirmDialog()
const { lookupAlcool, lookupPetroleo } = useConversao()
const buscandoFcv = ref(false)

type Analise = Database['public']['Tables']['ordens_analises']['Row']

const dataFiltro = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)

const form = reactive({
  tipo_analise: 'origem',
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  movimentacao_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  produto_nome: '',
  placa_cavalo: '',
  carreta1: '',
  carreta2: '',
  transportadora: '',
  motorista: '',
  notas_fiscais: '',
  temperatura_amostra: '',
  densidade_observada: '',
  temperatura_ct: '',
  densidade_20c: '',
  fator_correcao: '',
  origem_ambiente: '',
  origem_20c: '',
  destino_ambiente: '',
  destino_20c: ''
})

const { data: terminais } = await useAsyncData('op-cert-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('op-cert-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, tabela_alcool, ativo')
    .order('nome')
  if (error) throw error
  return data
})

async function buscarFcv() {
  const temp = numOrNull(form.temperatura_amostra) ?? numOrNull(form.temperatura_ct)
  const dens = numOrNull(form.densidade_observada)
  if (temp == null || dens == null) {
    toast.add({ title: 'Informe temperatura (amostra ou CT) e densidade observada.', color: 'warning' })
    return
  }
  buscandoFcv.value = true
  try {
    const prod = produtos.value?.find(x => x.id === form.produto_id)
    const r = isAlcoolProduto(prod)
      ? await lookupAlcool(temp, dens)
      : await lookupPetroleo(temp, dens)
    form.densidade_20c = String(r.dens20)
    form.fator_correcao = String(r.fcv)
    const origAmb = numOrNull(form.origem_ambiente)
    if (origAmb != null) form.origem_20c = String(volume20FromAmb(origAmb, r.fcv))
    const destAmb = numOrNull(form.destino_ambiente)
    if (destAmb != null) form.destino_20c = String(volume20FromAmb(destAmb, r.fcv))
    toast.add({ title: `FCV ${r.fcv} · dens20 ${r.dens20} (${r.fonte})`, color: 'success' })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro no lookup', color: 'error' })
  } finally {
    buscandoFcv.value = false
  }
}

const { data: movsPendentes } = await useAsyncData(
  'op-cert-movs',
  async () => {
    const ini = `${dataFiltro.value}T00:00:00`
    const fim = `${dataFiltro.value}T23:59:59.999`
    let q = client
      .from('movimentacoes')
      .select('id, placa, cliente, qtd_faturada, saida_amb, entrada_amb, tipo_op, produto_id, ordem_id, status_circuito_orig, nota_fiscal')
      .gte('data_mov', ini)
      .lte('data_mov', fim)
      .in('status_circuito_orig', ['1', '2', '3', '4'])
      .order('data_mov', { ascending: false })
      .limit(80)

    if (terminalId.value) {
      q = q.or(`terminal_orig_id.eq.${terminalId.value},terminal_dest_id.eq.${terminalId.value}`)
    }

    const { data, error } = await q
    if (error) throw error
    return data
  },
  { watch: [dataFiltro, terminalId] }
)

const { data, pending, refresh } = await useAsyncData(
  'operacao-certificados',
  async () => {
    const ini = `${dataFiltro.value}T00:00:00`
    const fim = `${dataFiltro.value}T23:59:59.999`
    let q = client
      .from('ordens_analises')
      .select('*')
      .gte('data_criacao', ini)
      .lte('data_criacao', fim)
      .neq('status', 'cancelada')
      .order('data_criacao', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return data as Analise[]
  },
  { watch: [dataFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const movItems = computed(() =>
  (movsPendentes.value ?? []).map((m) => {
    const placa = (m.placa || []).join('/') || 's/ placa'
    const vol = m.qtd_faturada ?? m.saida_amb ?? m.entrada_amb ?? 0
    return {
      label: `${placa} · ${m.tipo_op} · ${litros(Number(vol))} L`,
      value: m.id
    }
  })
)

watch(() => form.movimentacao_id, (id) => {
  const m = movsPendentes.value?.find(x => x.id === id)
  if (!m) return
  form.produto_id = m.produto_id || undefined
  const p = produtos.value?.find(x => x.id === m.produto_id)
  form.produto_nome = p?.nome_dois || p?.nome || ''
  form.placa_cavalo = m.placa?.[0] || ''
  form.carreta1 = m.placa?.[1] || ''
  form.carreta2 = m.placa?.[2] || ''
  form.notas_fiscais = m.nota_fiscal || ''
  const vol = m.qtd_faturada ?? m.saida_amb ?? m.entrada_amb
  if (form.tipo_analise === 'origem') {
    form.origem_ambiente = vol != null ? String(vol) : ''
    form.origem_20c = vol != null ? String(vol) : ''
  } else {
    form.destino_ambiente = vol != null ? String(vol) : ''
    form.destino_20c = vol != null ? String(vol) : ''
  }
})

watch(() => form.produto_id, (id) => {
  const p = produtos.value?.find(x => x.id === id)
  if (p) form.produto_nome = p.nome_dois || p.nome
})

function novo() {
  Object.assign(form, {
    tipo_analise: 'origem',
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    movimentacao_id: undefined,
    produto_id: undefined,
    produto_nome: '',
    placa_cavalo: '',
    carreta1: '',
    carreta2: '',
    transportadora: '',
    motorista: '',
    notas_fiscais: '',
    temperatura_amostra: '',
    densidade_observada: '',
    temperatura_ct: '',
    densidade_20c: '',
    fator_correcao: '',
    origem_ambiente: '',
    origem_20c: '',
    destino_ambiente: '',
    destino_20c: ''
  })
  open.value = true
}

async function emitir() {
  if (!form.terminal_id || !form.produto_id) {
    toast.add({ title: 'Informe terminal e produto.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const mov = movsPendentes.value?.find(m => m.id === form.movimentacao_id)
    const agora = new Date()
    const { data: row, error } = await client
      .from('ordens_analises')
      .insert({
        tipo_analise: form.tipo_analise,
        status: 'concluida',
        terminal_id: form.terminal_id,
        movimentacao_id: form.movimentacao_id || null,
        ordem_id: mov?.ordem_id || null,
        usuario_id: auth.usuario?.id || null,
        produto_id: form.produto_id,
        produto_nome: form.produto_nome || null,
        transportadora: form.transportadora.trim() || null,
        motorista: form.motorista.trim() || null,
        notas_fiscais: form.notas_fiscais.trim() || null,
        placa_cavalo: form.placa_cavalo.trim() || null,
        carreta1: form.carreta1.trim() || null,
        carreta2: form.carreta2.trim() || null,
        temperatura_amostra: numOrNull(form.temperatura_amostra),
        densidade_observada: numOrNull(form.densidade_observada),
        temperatura_ct: numOrNull(form.temperatura_ct),
        densidade_20c: numOrNull(form.densidade_20c),
        fator_correcao: numOrNull(form.fator_correcao),
        origem_ambiente: numOrNull(form.origem_ambiente),
        origem_20c: numOrNull(form.origem_20c),
        destino_ambiente: numOrNull(form.destino_ambiente),
        destino_20c: numOrNull(form.destino_20c),
        analise_concluida: true,
        data_analise: agora.toISOString().slice(0, 10),
        hora_analise: agora.toTimeString().slice(0, 8),
        tipo_operacao: mov?.tipo_op || null
      })
      .select('id, numero_controle')
      .single()

    if (error) throw error

    if (form.movimentacao_id) {
      const patch: Database['public']['Tables']['movimentacoes']['Update'] = {
        data_carga: agora.toISOString()
      }
      if (form.tipo_analise === 'origem') {
        patch.status_circuito_orig = '5'
        const amb = numOrNull(form.origem_ambiente)
        const v20 = numOrNull(form.origem_20c)
        if (amb != null) {
          patch.saida_amb = amb
          patch.qtd_faturada = amb
        }
        if (v20 != null) patch.saida_vinte = v20
      } else {
        patch.status_circuito_dest = '5'
        const amb = numOrNull(form.destino_ambiente)
        const v20 = numOrNull(form.destino_20c)
        if (amb != null) patch.entrada_amb = amb
        if (v20 != null) patch.entrada_vinte = v20
      }
      const { error: movError } = await client
        .from('movimentacoes')
        .update(patch)
        .eq('id', form.movimentacao_id)
      if (movError) throw movError
    }

    toast.add({ title: `Certificado #${row.numero_controle ?? ''} emitido`, color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao emitir', color: 'error' })
  } finally {
    salvando.value = false
  }
}

async function remover(a: Analise) {
  const ok = await confirmDialog({
    title: "Excluir",
    description: `Excluir certificado #${a.numero_controle}?`,
    confirmLabel: "Excluir"
  })
  if (!ok) return
  const { error } = await client.from('ordens_analises').delete().eq('id', a.id)
  if (error) {
    toast.add({ title: error.message, color: 'error' })
    return
  }
  await refresh()
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Ordens / Análises
        </h1>
        <p class="text-sm text-muted mt-1">
          Certificados de apuração origem e destino.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/operacao"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          icon="i-lucide-file-check"
          @click="novo"
        >
          Emitir certificado
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-2">
        <UFormField label="Data">
          <UInput
            v-model="dataFiltro"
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
        Nenhum certificado neste dia.
      </div>
      <div
        v-else
        class="overflow-x-auto"
      >
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b border-default text-left text-muted">
              <th class="py-2 pr-3 font-medium">
                Nº
              </th>
              <th class="py-2 pr-3 font-medium">
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Placa
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Dens. 20°C
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Vol. amb.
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
              <td class="py-2.5 pr-3 font-medium">
                {{ a.numero_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="a.tipo_analise === 'origem' ? 'info' : 'success'"
                >
                  {{ a.tipo_analise }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ [a.placa_cavalo, a.carreta1, a.carreta2].filter(Boolean).join(' / ') || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ a.produto_nome || '—' }}
              </td>
              <td class="py-2.5 pr-3 tabular-nums">
                {{ a.densidade_20c ?? '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ litros(a.tipo_analise === 'destino' ? (a.destino_ambiente ?? 0) : (a.origem_ambiente ?? 0)) }}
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

    <USlideover
      v-model:open="open"
      title="Emitir certificado"
      description="Vincula a uma movimentação do circuito e avança o status."
    >
      <template #body>
        <div class="flex flex-col gap-4 p-1">
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Tipo">
              <USelect
                v-model="form.tipo_analise"
                :items="[
                  { label: 'Origem (saída)', value: 'origem' },
                  { label: 'Destino (entrada)', value: 'destino' }
                ]"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Terminal"
              required
            >
              <USelect
                v-model="form.terminal_id"
                :items="terminalItems"
                class="w-full"
              />
            </UFormField>
            <UFormField
              label="Movimentação"
              class="sm:col-span-2"
            >
              <USelect
                v-model="form.movimentacao_id"
                :items="movItems"
                placeholder="Opcional — do dia"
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
            <UFormField label="NF">
              <UInput
                v-model="form.notas_fiscais"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Placa cavalo">
              <UInput
                v-model="form.placa_cavalo"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Carreta 1">
              <UInput
                v-model="form.carreta1"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Transportadora">
              <UInput
                v-model="form.transportadora"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Motorista">
              <UInput
                v-model="form.motorista"
                class="w-full"
              />
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Laboratório
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Temp. amostra">
              <UInput
                v-model="form.temperatura_amostra"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.densidade_observada"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. CT">
              <UInput
                v-model="form.temperatura_ct"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20°C">
              <UInput
                v-model="form.densidade_20c"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <div class="flex gap-2">
                <UInput
                  v-model="form.fator_correcao"
                  type="number"
                  step="0.0001"
                  class="w-full"
                />
                <UButton
                  :loading="buscandoFcv"
                  variant="soft"
                  @click="buscarFcv"
                >
                  Buscar FCV
                </UButton>
              </div>
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Volumes
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <template v-if="form.tipo_analise === 'origem'">
              <UFormField label="Origem amb. (L)">
                <UInput
                  v-model="form.origem_ambiente"
                  type="number"
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Origem 20°C (L)">
                <UInput
                  v-model="form.origem_20c"
                  type="number"
                  class="w-full"
                />
              </UFormField>
            </template>
            <template v-else>
              <UFormField label="Destino amb. (L)">
                <UInput
                  v-model="form.destino_ambiente"
                  type="number"
                  class="w-full"
                />
              </UFormField>
              <UFormField label="Destino 20°C (L)">
                <UInput
                  v-model="form.destino_20c"
                  type="number"
                  class="w-full"
                />
              </UFormField>
            </template>
          </div>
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
            icon="i-lucide-check"
            @click="emitir"
          >
            Emitir
          </UButton>
        </div>
      </template>
    </USlideover>
  </div>
</template>
