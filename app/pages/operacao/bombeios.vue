<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { isAlcoolProduto, volume20FromAmb } from '~/utils/conversao'
import { labelStatusBombeio, numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { lookupAlcool, lookupPetroleo } = useConversao()
const buscandoFcv = ref<'inicial' | 'final' | null>(null)

type Bombeio = Database['public']['Tables']['bombeios']['Row']

const dataFiltro = ref(new Date().toISOString().slice(0, 10))
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const open = ref(false)
const salvando = ref(false)
const editId = ref<string | null>(null)

const form = reactive({
  data: new Date().toISOString().slice(0, 10),
  horario: new Date().toTimeString().slice(0, 5),
  terminal_id: (auth.usuario?.terminalId || undefined) as string | undefined,
  empresa_id: (auth.usuario?.empresaId || undefined) as string | undefined,
  tanque_id: undefined as string | undefined,
  produto_id: undefined as string | undefined,
  qtd_total_faturada: '',
  total_bombeio: '',
  rateio: false,
  observacoes: '',
  cotas: [] as { empresa_id: string, nome: string, volume: string, faturado: string }[],
  // medição inicial
  ini_altura: '',
  ini_vol_amb: '',
  ini_vol_20: '',
  ini_temp: '',
  ini_dens: '',
  ini_dens20: '',
  ini_fcv: '',
  // medição final
  fim_altura: '',
  fim_vol_amb: '',
  fim_vol_20: '',
  fim_temp: '',
  fim_dens: '',
  fim_dens20: '',
  fim_fcv: ''
})

const { data: terminais } = await useAsyncData('op-bomb-term', async () => {
  const { data, error } = await client.from('terminais').select('id, nome, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: empresas } = await useAsyncData('op-bomb-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('op-bomb-prod', async () => {
  const { data, error } = await client
    .from('produtos')
    .select('id, nome, nome_dois, tabela_alcool, ativo')
    .order('nome')
  if (error) throw error
  return data
})

async function buscarFcv(fase: 'inicial' | 'final') {
  const temp = numOrNull(fase === 'inicial' ? form.ini_temp : form.fim_temp)
  const dens = numOrNull(fase === 'inicial' ? form.ini_dens : form.fim_dens)
  if (temp == null || dens == null) {
    toast.add({ title: 'Informe temperatura e densidade observada.', color: 'warning' })
    return
  }
  buscandoFcv.value = fase
  try {
    const prod = produtos.value?.find(x => x.id === form.produto_id)
    const r = isAlcoolProduto(prod)
      ? await lookupAlcool(temp, dens)
      : await lookupPetroleo(temp, dens)
    if (fase === 'inicial') {
      form.ini_dens20 = String(r.dens20)
      form.ini_fcv = String(r.fcv)
      const amb = numOrNull(form.ini_vol_amb)
      if (amb != null) form.ini_vol_20 = String(volume20FromAmb(amb, r.fcv))
    } else {
      form.fim_dens20 = String(r.dens20)
      form.fim_fcv = String(r.fcv)
      const amb = numOrNull(form.fim_vol_amb)
      if (amb != null) form.fim_vol_20 = String(volume20FromAmb(amb, r.fcv))
    }
    toast.add({ title: `FCV ${r.fcv} · dens20 ${r.dens20} (${r.fonte})`, color: 'success' })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro no lookup', color: 'error' })
  } finally {
    buscandoFcv.value = null
  }
}

const { data: tanques } = await useAsyncData('op-bomb-tanques', async () => {
  const { data, error } = await client
    .from('tanques')
    .select('id, referencia, produto_id, terminal_id')
    .neq('status', 'Inativo')
    .order('referencia')
  if (error) throw error
  return data
})

const { data, pending, refresh } = await useAsyncData(
  'operacao-bombeios',
  async () => {
    let q = client
      .from('bombeios')
      .select('*')
      .eq('data', dataFiltro.value)
      .order('num_controle', { ascending: false })

    if (terminalId.value) q = q.eq('terminal_id', terminalId.value)

    const { data, error } = await q
    if (error) throw error
    return data as Bombeio[]
  },
  { watch: [dataFiltro, terminalId] }
)

const terminalItems = computed(() => (terminais.value ?? []).filter(t => t.ativo).map(t => ({ label: t.nome, value: t.id })))
const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))
const tanqueItems = computed(() => {
  const list = tanques.value ?? []
  const filtrados = form.terminal_id ? list.filter(t => t.terminal_id === form.terminal_id) : list
  return filtrados.map(t => ({ label: t.referencia, value: t.id }))
})

watch(() => form.tanque_id, (id) => {
  const t = tanques.value?.find(x => x.id === id)
  if (t?.produto_id) form.produto_id = t.produto_id
})

function syncCotasFromEmpresas() {
  if (form.cotas.length) return
  form.cotas = (empresas.value ?? []).filter(e => e.ativo).map(e => ({
    empresa_id: e.id,
    nome: e.nome_dois || e.nome,
    volume: '',
    faturado: ''
  }))
}

function adicionarCota() {
  form.cotas.push({ empresa_id: '', nome: '', volume: '', faturado: '' })
}

const totalCotas = computed(() =>
  form.cotas.reduce((s, c) => s + (numOrNull(c.volume) || 0), 0)
)

const delta20 = computed(() => {
  const i = numOrNull(form.ini_vol_20)
  const f = numOrNull(form.fim_vol_20)
  if (i == null || f == null) return null
  return f - i
})

function novo() {
  editId.value = null
  Object.assign(form, {
    data: dataFiltro.value,
    horario: new Date().toTimeString().slice(0, 5),
    terminal_id: auth.usuario?.terminalId || terminalId.value || undefined,
    empresa_id: auth.usuario?.empresaId || undefined,
    tanque_id: undefined,
    produto_id: undefined,
    qtd_total_faturada: '',
    total_bombeio: '',
    rateio: false,
    observacoes: '',
    cotas: [],
    ini_altura: '',
    ini_vol_amb: '',
    ini_vol_20: '',
    ini_temp: '',
    ini_dens: '',
    ini_dens20: '',
    ini_fcv: '',
    fim_altura: '',
    fim_vol_amb: '',
    fim_vol_20: '',
    fim_temp: '',
    fim_dens: '',
    fim_dens20: '',
    fim_fcv: ''
  })
  syncCotasFromEmpresas()
  open.value = true
}

async function carregarEdicao(b: Bombeio) {
  editId.value = b.id
  Object.assign(form, {
    data: b.data,
    horario: b.horario?.slice(0, 5) || '',
    terminal_id: b.terminal_id || undefined,
    empresa_id: b.empresa_id || undefined,
    tanque_id: b.tanque_id || undefined,
    qtd_total_faturada: b.qtd_total_faturada != null ? String(b.qtd_total_faturada) : '',
    total_bombeio: b.total_bombeio != null ? String(b.total_bombeio) : '',
    rateio: b.rateio,
    observacoes: b.observacoes || '',
    cotas: []
  })

  const vols = (b.volumes_solicitados || {}) as Record<string, number>
  const fats = (b.quantidades_faturadas || {}) as Record<string, number>
  const nomes = Object.keys(vols)
  if (nomes.length) {
    form.cotas = nomes.map((nome) => {
      const emp = empresas.value?.find(e => e.nome === nome || e.nome_dois === nome)
      return {
        empresa_id: emp?.id || '',
        nome,
        volume: String(vols[nome] ?? ''),
        faturado: String(fats[nome] ?? '')
      }
    })
  } else {
    syncCotasFromEmpresas()
  }

  if (b.medicao_inicial_id) {
    const { data: mi } = await client.from('medicoes').select('*').eq('id', b.medicao_inicial_id).maybeSingle()
    if (mi) {
      form.produto_id = mi.produto_id || undefined
      form.ini_altura = mi.altura_total_cm != null ? String(mi.altura_total_cm) : ''
      form.ini_vol_amb = mi.volume_ambiente != null ? String(mi.volume_ambiente) : ''
      form.ini_vol_20 = mi.volume_20 != null ? String(mi.volume_20) : ''
      form.ini_temp = mi.temperatura_tanque != null ? String(mi.temperatura_tanque) : ''
      form.ini_dens = mi.densidade_observada != null ? String(mi.densidade_observada) : ''
      form.ini_dens20 = mi.densidade_20 != null ? String(mi.densidade_20) : ''
      form.ini_fcv = mi.fcv != null ? String(mi.fcv) : ''
    }
  }
  if (b.medicao_final_id) {
    const { data: mf } = await client.from('medicoes').select('*').eq('id', b.medicao_final_id).maybeSingle()
    if (mf) {
      form.fim_altura = mf.altura_total_cm != null ? String(mf.altura_total_cm) : ''
      form.fim_vol_amb = mf.volume_ambiente != null ? String(mf.volume_ambiente) : ''
      form.fim_vol_20 = mf.volume_20 != null ? String(mf.volume_20) : ''
      form.fim_temp = mf.temperatura_tanque != null ? String(mf.temperatura_tanque) : ''
      form.fim_dens = mf.densidade_observada != null ? String(mf.densidade_observada) : ''
      form.fim_dens20 = mf.densidade_20 != null ? String(mf.densidade_20) : ''
      form.fim_fcv = mf.fcv != null ? String(mf.fcv) : ''
    }
  }
  open.value = true
}

async function upsertMedicao(
  existingId: string | null | undefined,
  prefix: 'ini' | 'fim',
  bombeioId: string
) {
  const isIni = prefix === 'ini'
  const body = {
    data: form.data,
    horario: form.horario || null,
    produto_id: form.produto_id || null,
    tanque_id: form.tanque_id || null,
    terminal_id: form.terminal_id || null,
    usuario_id: auth.usuario?.id || null,
    bombeio_id: bombeioId,
    altura_total_cm: numOrNull(isIni ? form.ini_altura : form.fim_altura),
    volume_ambiente: numOrNull(isIni ? form.ini_vol_amb : form.fim_vol_amb),
    volume_total_liquido: numOrNull(isIni ? form.ini_vol_amb : form.fim_vol_amb),
    volume_20: numOrNull(isIni ? form.ini_vol_20 : form.fim_vol_20),
    temperatura_tanque: numOrNull(isIni ? form.ini_temp : form.fim_temp),
    densidade_observada: numOrNull(isIni ? form.ini_dens : form.fim_dens),
    densidade_20: numOrNull(isIni ? form.ini_dens20 : form.fim_dens20),
    fcv: numOrNull(isIni ? form.ini_fcv : form.fim_fcv)
  }

  const hasData = body.volume_ambiente != null || body.volume_20 != null || body.altura_total_cm != null
  if (!hasData) return null

  if (existingId) {
    const { error } = await client.from('medicoes').update(body).eq('id', existingId)
    if (error) throw error
    return existingId
  }
  const { data, error } = await client.from('medicoes').insert(body).select('id').single()
  if (error) throw error
  return data.id
}

async function salvar() {
  if (!form.terminal_id || !form.tanque_id) {
    toast.add({ title: 'Informe terminal e tanque.', color: 'warning' })
    return
  }

  salvando.value = true
  try {
    const volumes: Record<string, number> = {}
    const faturados: Record<string, number> = {}
    for (const c of form.cotas) {
      const vol = numOrNull(c.volume)
      if (!vol || vol <= 0) continue
      const nome = c.nome || empresas.value?.find(e => e.id === c.empresa_id)?.nome_dois
        || empresas.value?.find(e => e.id === c.empresa_id)?.nome || c.empresa_id
      volumes[nome] = vol
      const fat = numOrNull(c.faturado)
      if (fat != null) faturados[nome] = fat
    }

    const qtdFat = (numOrNull(form.qtd_total_faturada)
      ?? Object.values(faturados).reduce((s, n) => s + n, 0))
      || null
    const total = numOrNull(form.total_bombeio)
      ?? (totalCotas.value || null)
      ?? (delta20.value != null ? Math.abs(delta20.value) : null)

    let bombeioId = editId.value
    const payload = {
      data: form.data,
      horario: form.horario || null,
      terminal_id: form.terminal_id,
      empresa_id: form.empresa_id || null,
      tanque_id: form.tanque_id,
      qtd_total_faturada: qtdFat,
      total_bombeio: total,
      rateio: form.rateio,
      volumes_solicitados: volumes,
      quantidades_faturadas: faturados,
      observacoes: form.observacoes.trim() || null
    }

    if (editId.value) {
      const { error } = await client.from('bombeios').update(payload).eq('id', editId.value)
      if (error) throw error
    } else {
      const { data: created, error } = await client
        .from('bombeios')
        .insert({ ...payload, created_by: auth.usuario?.id || null })
        .select('id')
        .single()
      if (error) throw error
      bombeioId = created.id
    }

    const { data: atual } = await client
      .from('bombeios')
      .select('medicao_inicial_id, medicao_final_id')
      .eq('id', bombeioId!)
      .single()
    const mi = await upsertMedicao(atual?.medicao_inicial_id, 'ini', bombeioId!)
    const mf = await upsertMedicao(atual?.medicao_final_id, 'fim', bombeioId!)

    await client
      .from('bombeios')
      .update({
        medicao_inicial_id: mi,
        medicao_final_id: mf,
        total_bombeio: total
      })
      .eq('id', bombeioId!)

    if (form.rateio && form.tanque_id && bombeioId) {
      await client.from('movimentacoes_tanque').delete().eq('bombeio_id', bombeioId)
      const rows = form.cotas
        .map((c) => {
          const vol = numOrNull(c.volume)
          if (!vol || vol <= 0) return null
          return {
            tanque_id: form.tanque_id!,
            produto_id: form.produto_id || null,
            empresa_id: c.empresa_id || form.empresa_id || null,
            terminal_id: form.terminal_id,
            bombeio_id: bombeioId!,
            data_mov: new Date(`${form.data}T12:00:00`).toISOString(),
            tipo_mov: 'bombeio',
            descricao: 'Cota Bombeio',
            entrada_amb: vol,
            entrada_vinte: 0
          }
        })
        .filter(Boolean)

      if (rows.length) {
        const { error: movError } = await client.from('movimentacoes_tanque').insert(rows as never)
        if (movError) throw movError
      } else if (total && total > 0) {
        const { error: movError } = await client.from('movimentacoes_tanque').insert({
          tanque_id: form.tanque_id,
          produto_id: form.produto_id || null,
          empresa_id: form.empresa_id || null,
          terminal_id: form.terminal_id,
          bombeio_id: bombeioId,
          data_mov: new Date(`${form.data}T12:00:00`).toISOString(),
          tipo_mov: 'bombeio',
          descricao: 'Rateio bombeio',
          entrada_amb: total,
          entrada_vinte: total
        })
        if (movError) throw movError
      }
    }

    toast.add({ title: 'Bombeio salvo', color: 'success' })
    open.value = false
    await refresh()
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao salvar', color: 'error' })
  } finally {
    salvando.value = false
  }
}

function nomeTanque(id: string | null) {
  return tanques.value?.find(t => t.id === id)?.referencia || '—'
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Gestão de bombeios
        </h1>
        <p class="text-sm text-muted mt-1">
          Medições inicial/final, faturamento e rateio simples.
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
          icon="i-lucide-plus"
          @click="novo"
        >
          Novo bombeio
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
        Nenhum bombeio neste dia.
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
                Horário
              </th>
              <th class="py-2 pr-3 font-medium">
                Tanque
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Total
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Faturado
              </th>
              <th class="py-2 pr-3 font-medium">
                Status
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="b in data"
              :key="b.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3 font-medium">
                {{ b.num_controle ?? '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ b.horario?.slice(0, 5) || '—' }}
              </td>
              <td class="py-2.5 pr-3">
                {{ nomeTanque(b.tanque_id) }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ b.total_bombeio != null ? litros(b.total_bombeio) : '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums">
                {{ b.qtd_total_faturada != null ? litros(b.qtd_total_faturada) : '—' }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  :color="labelStatusBombeio(b).color"
                  variant="subtle"
                >
                  {{ labelStatusBombeio(b).label }}
                </UBadge>
              </td>
              <td class="py-2.5 text-right">
                <UButton
                  size="xs"
                  variant="ghost"
                  @click="carregarEdicao(b)"
                >
                  Abrir
                </UButton>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>

    <USlideover
      v-model:open="open"
      :title="editId ? 'Editar bombeio' : 'Novo bombeio'"
      description="Registre medições e conclua com rateio quando pronto."
    >
      <template #body>
        <div class="flex flex-col gap-4 p-1">
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField
              label="Data"
              required
            >
              <UInput
                v-model="form.data"
                type="date"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Horário">
              <UInput
                v-model="form.horario"
                type="time"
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
              label="Tanque"
              required
            >
              <USelect
                v-model="form.tanque_id"
                :items="tanqueItems"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Produto">
              <USelect
                v-model="form.produto_id"
                :items="produtoItems"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Empresa">
              <USelect
                v-model="form.empresa_id"
                :items="empresaItems"
                class="w-full"
              />
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Medição inicial
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Altura (cm)">
              <UInput
                v-model="form.ini_altura"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Vol. amb. (L)">
              <UInput
                v-model="form.ini_vol_amb"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Vol. 20°C (L)">
              <UInput
                v-model="form.ini_vol_20"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. (°C)">
              <UInput
                v-model="form.ini_temp"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.ini_dens"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20°C">
              <UInput
                v-model="form.ini_dens20"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <div class="flex gap-2">
                <UInput
                  v-model="form.ini_fcv"
                  type="number"
                  step="0.0001"
                  class="w-full"
                />
                <UButton
                  :loading="buscandoFcv === 'inicial'"
                  variant="soft"
                  @click="buscarFcv('inicial')"
                >
                  Buscar FCV
                </UButton>
              </div>
            </UFormField>
          </div>

          <h3 class="text-sm font-semibold">
            Medição final
          </h3>
          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Altura (cm)">
              <UInput
                v-model="form.fim_altura"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Vol. amb. (L)">
              <UInput
                v-model="form.fim_vol_amb"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Vol. 20°C (L)">
              <UInput
                v-model="form.fim_vol_20"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Temp. (°C)">
              <UInput
                v-model="form.fim_temp"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. observada">
              <UInput
                v-model="form.fim_dens"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Dens. 20°C">
              <UInput
                v-model="form.fim_dens20"
                type="number"
                step="0.0001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="FCV">
              <div class="flex gap-2">
                <UInput
                  v-model="form.fim_fcv"
                  type="number"
                  step="0.0001"
                  class="w-full"
                />
                <UButton
                  :loading="buscandoFcv === 'final'"
                  variant="soft"
                  @click="buscarFcv('final')"
                >
                  Buscar FCV
                </UButton>
              </div>
            </UFormField>
          </div>

          <div class="rounded-lg border border-default p-3 text-sm">
            Δ 20°C:
            <span class="font-medium tabular-nums">
              {{ delta20 != null ? litros(delta20) : '—' }}
            </span>
          </div>

          <div class="grid gap-3 sm:grid-cols-2">
            <UFormField label="Total bombeio (L)">
              <UInput
                v-model="form.total_bombeio"
                type="number"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Qtd faturada (L)">
              <UInput
                v-model="form.qtd_total_faturada"
                type="number"
                class="w-full"
              />
            </UFormField>
          </div>

          <div>
            <div class="flex items-center justify-between mb-2">
              <h3 class="text-sm font-semibold">
                Cotas por empresa
              </h3>
              <UButton
                size="xs"
                variant="soft"
                @click="adicionarCota"
              >
                + cota
              </UButton>
            </div>
            <div class="flex flex-col gap-2">
              <div
                v-for="(c, i) in form.cotas"
                :key="i"
                class="grid gap-2 sm:grid-cols-3"
              >
                <USelect
                  v-model="c.empresa_id"
                  :items="empresaItems"
                  placeholder="Empresa"
                  class="w-full"
                  @update:model-value="(v) => {
                    const e = empresas?.find(x => x.id === v)
                    if (e) c.nome = e.nome_dois || e.nome
                  }"
                />
                <UInput
                  v-model="c.volume"
                  type="number"
                  placeholder="Solicitado (L)"
                  class="w-full"
                />
                <UInput
                  v-model="c.faturado"
                  type="number"
                  placeholder="Faturado (L)"
                  class="w-full"
                />
              </div>
            </div>
            <p class="text-xs text-muted mt-2">
              Total cotas: {{ litros(totalCotas) }} L
            </p>
          </div>

          <UCheckbox
            v-model="form.rateio"
            label="Concluir rateio (lança cotas em movimentações_tanque)"
          />

          <UFormField label="Observações">
            <UTextarea
              v-model="form.observacoes"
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
            icon="i-lucide-check"
            @click="salvar"
          >
            Salvar
          </UButton>
        </div>
      </template>
    </USlideover>
  </div>
</template>
