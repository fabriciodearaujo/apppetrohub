<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { montarLinhasFiscais, type LinhaFiscal, type MovFiscal } from '~/utils/estoqueFiscal'
import { downloadCsv, stampFilename } from '~/utils/exportCsv'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const route = useRoute()
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const dataIni = ref(new Date().toISOString().slice(0, 10))
const dataFim = ref(new Date().toISOString().slice(0, 10))
const empresaId = ref<string | undefined>(
  (route.query.empresa as string) || auth.usuario?.empresaId || undefined
)
const produtoId = ref<string | undefined>()
const carregando = ref(false)
const saldoIniAmb = ref(0)
const saldoIniVinte = ref(0)
const linhas = ref<LinhaFiscal[]>([])

const { data: empresas } = await useAsyncData('cf-emp', async () => {
  const { data, error } = await client.from('empresas').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const { data: produtos } = await useAsyncData('cf-prod', async () => {
  const { data, error } = await client.from('produtos').select('id, nome, nome_dois, ativo').order('nome')
  if (error) throw error
  return data
})

const empresaItems = computed(() => (empresas.value ?? []).filter(e => e.ativo).map(e => ({ label: e.nome_dois || e.nome, value: e.id })))
const produtoItems = computed(() => (produtos.value ?? []).filter(p => p.ativo).map(p => ({ label: p.nome_dois || p.nome, value: p.id })))

const totais = computed(() => {
  const list = linhas.value
  return {
    entAmb: list.reduce((s, l) => s + l.entrada_amb, 0),
    saiAmb: list.reduce((s, l) => s + l.saida_amb, 0),
    ent20: list.reduce((s, l) => s + l.entrada_vinte, 0),
    sai20: list.reduce((s, l) => s + l.saida_vinte, 0),
    fimAmb: list.length ? list[list.length - 1]!.saldo_amb : saldoIniAmb.value,
    fim20: list.length ? list[list.length - 1]!.saldo_vinte : saldoIniVinte.value
  }
})

async function consultar() {
  carregando.value = true
  try {
    let q = client
      .from('movimentacoes')
      .select(`
        id, tipo_op, tipo_mov_orig, tipo_mov_dest,
        entrada_amb, entrada_vinte, saida_amb, saida_vinte,
        data_mov, data_descarga, produto_id, cliente, nota_fiscal, placa,
        empresa_id, filial_id, filial_origem_id, filial_destino_id,
        terminal_orig_id, terminal_dest_id,
        produtos ( nome, nome_dois )
      `)
      .lte('data_mov', `${dataFim.value}T23:59:59.999`)
      .order('data_mov', { ascending: true })
      .limit(2000)

    if (empresaId.value) q = q.eq('empresa_id', empresaId.value)
    if (produtoId.value) q = q.eq('produto_id', produtoId.value)

    const { data, error } = await q
    if (error) throw error

    const result = montarLinhasFiscais((data || []) as unknown as MovFiscal[], dataIni.value, dataFim.value)
    saldoIniAmb.value = result.saldoInicialAmb
    saldoIniVinte.value = result.saldoInicialVinte
    linhas.value = result.linhas
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro na consulta', color: 'error' })
    linhas.value = []
  } finally {
    carregando.value = false
  }
}

function exportar() {
  downloadCsv(
    stampFilename('contabil_fisico'),
    ['Data', 'Tipo', 'Produto', 'Cliente', 'NF', 'Entrada_20', 'Saida_20', 'Saldo_20'],
    [
      ['', 'saldo_anterior', '', '', '', '', '', saldoIniVinte.value],
      ...linhas.value.map(l => [
        l.data,
        l.tipo,
        l.produto,
        l.cliente,
        l.nota,
        l.entrada_vinte,
        l.saida_vinte,
        l.saldo_vinte
      ])
    ]
  )
}

onMounted(() => consultar())
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Contábil × físico
        </h1>
        <p class="text-sm text-muted mt-1">
          Razão de movimentações com saldo corrente (ambiente e 20 °C).
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/sessoes/estoques"
          variant="ghost"
          color="neutral"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
        <UButton
          variant="soft"
          color="neutral"
          icon="i-lucide-download"
          :disabled="!linhas.length"
          @click="exportar"
        >
          CSV
        </UButton>
      </div>
    </div>

    <UCard>
      <div class="grid gap-3 md:grid-cols-5 items-end">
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
        <UFormField label="Empresa">
          <USelect
            v-model="empresaId"
            :items="empresaItems"
            placeholder="Todas"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Produto">
          <USelect
            v-model="produtoId"
            :items="produtoItems"
            placeholder="Todos"
            class="w-full"
          />
        </UFormField>
        <UButton
          :loading="carregando"
          icon="i-lucide-search"
          @click="consultar"
        >
          Consultar
        </UButton>
      </div>
    </UCard>

    <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      <UCard>
        <p class="text-xs text-muted">
          Saldo inicial 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(saldoIniVinte) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Entradas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-success">
          {{ litros(totais.ent20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saídas 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums text-error">
          {{ litros(totais.sai20) }}
        </p>
      </UCard>
      <UCard>
        <p class="text-xs text-muted">
          Saldo final 20°C
        </p>
        <p class="text-lg font-semibold tabular-nums">
          {{ litros(totais.fim20) }}
        </p>
      </UCard>
    </div>

    <UCard>
      <div
        v-if="carregando"
        class="text-sm text-muted"
      >
        Carregando…
      </div>
      <div
        v-else-if="!linhas.length"
        class="text-sm text-muted"
      >
        Sem movimentações no período.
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
                Tipo
              </th>
              <th class="py-2 pr-3 font-medium">
                Produto
              </th>
              <th class="py-2 pr-3 font-medium">
                Cliente
              </th>
              <th class="py-2 pr-3 font-medium">
                NF
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Ent. 20
              </th>
              <th class="py-2 pr-3 font-medium text-right">
                Sai. 20
              </th>
              <th class="py-2 font-medium text-right">
                Saldo 20
              </th>
            </tr>
          </thead>
          <tbody>
            <tr class="border-b border-default/60 bg-elevated/40">
              <td
                colspan="5"
                class="py-2 pr-3 text-muted"
              >
                Saldo anterior
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 pr-3 text-right tabular-nums">
                —
              </td>
              <td class="py-2 text-right tabular-nums font-medium">
                {{ litros(saldoIniVinte) }}
              </td>
            </tr>
            <tr
              v-for="l in linhas"
              :key="l.id"
              class="border-b border-default/60"
            >
              <td class="py-2.5 pr-3">
                {{ l.data.split('-').reverse().join('/') }}
              </td>
              <td class="py-2.5 pr-3">
                <UBadge
                  variant="subtle"
                  :color="l.sentido === 'entrada' ? 'success' : l.sentido === 'saida' ? 'error' : 'neutral'"
                >
                  {{ l.tipo }}
                </UBadge>
              </td>
              <td class="py-2.5 pr-3">
                {{ l.produto }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.cliente }}
              </td>
              <td class="py-2.5 pr-3">
                {{ l.nota }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-success">
                {{ l.entrada_vinte ? litros(l.entrada_vinte) : '—' }}
              </td>
              <td class="py-2.5 pr-3 text-right tabular-nums text-error">
                {{ l.saida_vinte ? litros(l.saida_vinte) : '—' }}
              </td>
              <td class="py-2.5 text-right tabular-nums font-medium">
                {{ litros(l.saldo_vinte) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </UCard>
  </div>
</template>
