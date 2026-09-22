<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({
  middleware: ['auth', 'admin']
})

const client = useSupabaseClient<Database>()
const toast = useToast()

type Empresa = Database['public']['Tables']['empresas']['Row']
type Terminal = Database['public']['Tables']['terminais']['Row']
type Filial = Database['public']['Tables']['filiais']['Row']
type Produto = Database['public']['Tables']['produtos']['Row']
type ProdutoComposicao = Database['public']['Tables']['produto_composicoes']['Row'] & {
  itens: Database['public']['Tables']['produto_composicao_itens']['Row'][]
}

type AbaId = 'empresas' | 'terminais' | 'filiais' | 'produtos'

interface Aba {
  id: AbaId
  label: string
  novo: string
  colunas: [string, string, string]
}

const ABAS: Aba[] = [
  { id: 'empresas', label: 'Empresas', novo: 'Nova empresa', colunas: ['Nome', 'Nome alternativo', 'Abreviação'] },
  { id: 'terminais', label: 'Terminais', novo: 'Novo terminal', colunas: ['Nome', 'Nome alternativo', 'Cidade'] },
  { id: 'filiais', label: 'Filiais', novo: 'Nova filial', colunas: ['Nome', 'Terminal', ''] },
  { id: 'produtos', label: 'Produtos', novo: 'Novo produto', colunas: ['Nome', 'Nome alternativo', 'Código'] }
]

const aba = ref<AbaId>('empresas')
const abaAtual = computed(() => ABAS.find(a => a.id === aba.value)!)

const busca = ref('')
const mostrarInativos = ref(false)

const { data: empresas, pending: loadEmpresas, refresh: refreshEmpresas } = await useAsyncData(
  'cad-empresas',
  async () => {
    const { data, error } = await client.from('empresas').select('*').order('nome')
    if (error) throw error
    return data as Empresa[]
  }
)

const { data: terminais, pending: loadTerminais, refresh: refreshTerminais } = await useAsyncData(
  'cad-terminais',
  async () => {
    const { data, error } = await client.from('terminais').select('*').order('nome')
    if (error) throw error
    return data as Terminal[]
  }
)

const { data: filiais, pending: loadFiliais, refresh: refreshFiliais } = await useAsyncData(
  'cad-filiais',
  async () => {
    const { data, error } = await client.from('filiais').select('*').order('nome')
    if (error) throw error
    return data as Filial[]
  }
)

const { data: produtos, pending: loadProdutos, refresh: refreshProdutos } = await useAsyncData(
  'cad-produtos',
  async () => {
    const { data, error } = await client.from('produtos').select('*').order('nome')
    if (error) throw error
    return data as Produto[]
  }
)

const { data: composicoes, refresh: refreshComposicoes } = await useAsyncData(
  'cad-produto-composicoes',
  async () => {
    const { data: cabecalhos, error } = await client
      .from('produto_composicoes')
      .select('*')
      .order('vigencia_inicio', { ascending: false })
    if (error) throw error

    const ids = (cabecalhos ?? []).map(item => item.id)
    const { data: itens, error: itensError } = ids.length
      ? await client
          .from('produto_composicao_itens')
          .select('*')
          .in('composicao_id', ids)
          .order('ordem')
      : { data: [], error: null }
    if (itensError) throw itensError

    return (cabecalhos ?? []).map(item => ({
      ...item,
      itens: (itens ?? []).filter(componente => componente.composicao_id === item.id)
    })) as ProdutoComposicao[]
  }
)

const carregando = computed(() => {
  if (aba.value === 'empresas') return loadEmpresas.value
  if (aba.value === 'terminais') return loadTerminais.value
  if (aba.value === 'filiais') return loadFiliais.value
  return loadProdutos.value
})

/** Terminal desativado continua sendo traduzido em telas de histórico. */
function nomeTerminal(id: string | null) {
  if (!id) return '—'
  return terminais.value?.find(t => t.id === id)?.nome || '—'
}

const terminalItems = computed(() =>
  (terminais.value ?? [])
    .filter(t => t.ativo)
    .map(t => ({ label: t.nome, value: t.id }))
)

interface Linha {
  id: string
  ativo: boolean
  c1: string
  c2: string
  c3: string
  marcadores: string[]
}

const linhas = computed<Linha[]>(() => {
  if (aba.value === 'empresas') {
    return (empresas.value ?? []).map(e => ({
      id: e.id,
      ativo: e.ativo,
      c1: e.nome,
      c2: e.nome_dois || '—',
      c3: e.nome_abrev || '—',
      marcadores: []
    }))
  }
  if (aba.value === 'terminais') {
    return (terminais.value ?? []).map(t => ({
      id: t.id,
      ativo: t.ativo,
      c1: t.nome,
      c2: t.nome_dois || '—',
      c3: t.cidade || '—',
      marcadores: []
    }))
  }
  if (aba.value === 'filiais') {
    return (filiais.value ?? []).map(f => ({
      id: f.id,
      ativo: f.ativo,
      c1: f.nome,
      c2: nomeTerminal(f.terminal_id),
      c3: '',
      marcadores: []
    }))
  }
  return (produtos.value ?? []).map(p => ({
    id: p.id,
    ativo: p.ativo,
    c1: p.nome,
    c2: p.nome_dois || '—',
    c3: p.codigo || '—',
    marcadores: [
      ...(p.aditivo ? ['aditivo'] : []),
      ...(p.tabela_alcool ? ['tabela álcool'] : []),
      composicoes.value?.some(c => c.produto_id === p.id && c.ativo) ? 'composto' : 'puro',
      ...(p.venda_direta ? ['venda direta'] : [])
    ]
  }))
})

const linhasFiltradas = computed(() => {
  const q = busca.value.trim().toLowerCase()
  return linhas.value.filter((l) => {
    if (!mostrarInativos.value && !l.ativo) return false
    if (!q) return true
    return [l.c1, l.c2, l.c3].some(v => v.toLowerCase().includes(q))
  })
})

const inativosOcultos = computed(() =>
  mostrarInativos.value ? 0 : linhas.value.filter(l => !l.ativo).length
)

/* ---------- Formulário ---------- */

const open = ref(false)
const salvando = ref(false)

const form = reactive({
  id: '',
  nome: '',
  nome_dois: '',
  nome_abrev: '',
  cidade: '',
  modo_produtos_compostos: 'produto_misturado' as 'produto_misturado' | 'componentes_separados',
  terminal_id: undefined as string | undefined,
  codigo: '',
  aditivo: false,
  tabela_alcool: false,
  venda_direta: false,
  composicao_ativa: false,
  composicao_id: null as string | null,
  produto_base_id: undefined as string | undefined,
  vigencia_inicio: new Date().toISOString().slice(0, 10),
  vigencia_fim: '',
  componentes: [] as Array<{ produto_id: string | undefined, percentual: string }>,
  ativo: true
})

const produtoComponenteItems = computed(() =>
  (produtos.value ?? [])
    .filter(produto => produto.ativo && produto.permite_transferencia && produto.id !== form.id)
    .map(produto => ({
      label: produto.nome_dois || produto.nome,
      value: produto.id
    }))
)

const produtoMisturaItems = computed(() =>
  produtoComponenteItems.value.filter(item => item.value !== form.produto_base_id)
)

const percentualMistura = computed(() => form.componentes.reduce(
  (total, item) => total + (Number(String(item.percentual).replace(',', '.')) || 0),
  0
))
const percentualBase = computed(() => Math.max(100 - percentualMistura.value, 0))

function adicionarComponente() {
  form.componentes.push({ produto_id: undefined, percentual: '' })
}

function removerComponente(indice: number) {
  form.componentes.splice(indice, 1)
}

watch(() => form.composicao_ativa, (ativa) => {
  if (ativa && form.componentes.length === 0) {
    adicionarComponente()
  }
  if (ativa) form.venda_direta = false
})

function limpar() {
  Object.assign(form, {
    id: '',
    nome: '',
    nome_dois: '',
    nome_abrev: '',
    cidade: '',
    modo_produtos_compostos: 'produto_misturado',
    terminal_id: undefined,
    codigo: '',
    aditivo: false,
    tabela_alcool: false,
    venda_direta: false,
    composicao_ativa: false,
    composicao_id: null,
    produto_base_id: undefined,
    vigencia_inicio: new Date().toISOString().slice(0, 10),
    vigencia_fim: '',
    componentes: [],
    ativo: true
  })
}

function novo() {
  limpar()
  open.value = true
}

function editar(id: string) {
  limpar()
  form.id = id

  if (aba.value === 'empresas') {
    const e = empresas.value?.find(x => x.id === id)
    if (!e) return
    Object.assign(form, {
      nome: e.nome,
      nome_dois: e.nome_dois || '',
      nome_abrev: e.nome_abrev || '',
      ativo: e.ativo
    })
  } else if (aba.value === 'terminais') {
    const t = terminais.value?.find(x => x.id === id)
    if (!t) return
    Object.assign(form, {
      nome: t.nome,
      nome_dois: t.nome_dois || '',
      cidade: t.cidade || '',
      modo_produtos_compostos: t.modo_produtos_compostos === 'componentes_separados'
        ? 'componentes_separados'
        : 'produto_misturado',
      ativo: t.ativo
    })
  } else if (aba.value === 'filiais') {
    const f = filiais.value?.find(x => x.id === id)
    if (!f) return
    Object.assign(form, {
      nome: f.nome,
      terminal_id: f.terminal_id || undefined,
      ativo: f.ativo
    })
  } else {
    const p = produtos.value?.find(x => x.id === id)
    if (!p) return
    Object.assign(form, {
      nome: p.nome,
      nome_dois: p.nome_dois || '',
      codigo: p.codigo || '',
      aditivo: p.aditivo,
      tabela_alcool: p.tabela_alcool,
      venda_direta: p.venda_direta,
      ativo: p.ativo
    })
    const composicao = composicoes.value
      ?.filter(item => item.produto_id === p.id)
      .sort((a, b) => b.vigencia_inicio.localeCompare(a.vigencia_inicio))[0]
    if (composicao) {
      const itensOrdenados = [...composicao.itens].sort((a, b) => a.ordem - b.ordem)
      const base = itensOrdenados[0]
      Object.assign(form, {
        composicao_ativa: composicao.ativo,
        composicao_id: composicao.id,
        vigencia_inicio: composicao.vigencia_inicio,
        vigencia_fim: composicao.vigencia_fim || '',
        produto_base_id: base?.componente_produto_id === p.id
          ? undefined
          : base?.componente_produto_id,
        componentes: itensOrdenados
          .slice(1)
          .map(item => ({
            produto_id: item.componente_produto_id,
            percentual: String(item.percentual)
          }))
      })
    }
  }

  open.value = true
}

const texto = (v: string) => v.trim() || null

async function gravar() {
  const nome = form.nome.trim()

  if (aba.value === 'empresas') {
    const payload = {
      nome,
      nome_dois: texto(form.nome_dois),
      nome_abrev: texto(form.nome_abrev),
      ativo: form.ativo
    }
    const { error } = form.id
      ? await client.from('empresas').update(payload).eq('id', form.id)
      : await client.from('empresas').insert(payload)
    if (error) throw error
    await refreshEmpresas()
    return
  }

  if (aba.value === 'terminais') {
    const payload = {
      nome,
      nome_dois: texto(form.nome_dois),
      cidade: texto(form.cidade),
      modo_produtos_compostos: form.modo_produtos_compostos,
      ativo: form.ativo
    }
    const { error } = form.id
      ? await client.from('terminais').update(payload).eq('id', form.id)
      : await client.from('terminais').insert(payload)
    if (error) throw error
    await refreshTerminais()
    return
  }

  if (aba.value === 'filiais') {
    const payload = {
      nome,
      terminal_id: form.terminal_id || null,
      ativo: form.ativo
    }
    const { error } = form.id
      ? await client.from('filiais').update(payload).eq('id', form.id)
      : await client.from('filiais').insert(payload)
    if (error) throw error
    await refreshFiliais()
    return
  }

  const payload = {
    nome,
    nome_dois: texto(form.nome_dois),
    codigo: texto(form.codigo),
    aditivo: form.aditivo,
    tabela_alcool: form.tabela_alcool,
    venda_direta: form.composicao_ativa ? false : form.venda_direta,
    ativo: form.ativo
  }
  let produtoId = form.id
  if (form.id) {
    const { error } = await client.from('produtos').update(payload).eq('id', form.id)
    if (error) throw error
  } else {
    const { data, error } = await client.from('produtos').insert(payload).select('id').single()
    if (error) throw error
    produtoId = data.id
  }

  if (form.composicao_ativa || form.composicao_id) {
    const { error } = await client.rpc('salvar_composicao_produto', {
      p_produto_id: produtoId,
      p_composicao_id: form.composicao_id,
      p_vigencia_inicio: form.vigencia_inicio,
      p_vigencia_fim: form.vigencia_fim || null,
      p_ativo: form.composicao_ativa,
      p_itens: form.composicao_ativa
        ? [
            {
              produto_id: form.produto_base_id,
              percentual: percentualBase.value,
              ordem: 1
            },
            ...form.componentes.map((item, ordem) => ({
              produto_id: item.produto_id,
              percentual: Number(String(item.percentual).replace(',', '.')),
              ordem: ordem + 2
            }))
          ]
        : []
    })
    if (error) throw error
  }
  await Promise.all([refreshProdutos(), refreshComposicoes()])
}

async function salvar() {
  if (!form.nome.trim()) {
    toast.add({ title: 'Informe o nome.', color: 'warning' })
    return
  }

  if (aba.value === 'produtos' && form.composicao_ativa) {
    if (!form.produto_base_id) {
      toast.add({ title: 'Informe o produto-base físico da composição.', color: 'warning' })
      return
    }
    const componentesValidos = form.componentes.filter(item => item.produto_id)
    if (!form.componentes.length || componentesValidos.length !== form.componentes.length) {
      toast.add({ title: 'Informe pelo menos um componente de mistura.', color: 'warning' })
      return
    }
    const produtosDaComposicao = [form.produto_base_id, ...componentesValidos.map(item => item.produto_id)]
    if (new Set(produtosDaComposicao).size !== produtosDaComposicao.length) {
      toast.add({ title: 'Não repita o mesmo produto na composição.', color: 'warning' })
      return
    }
    if (percentualMistura.value <= 0 || percentualMistura.value >= 100) {
      toast.add({ title: 'A mistura deve ser maior que 0% e menor que 100%.', color: 'warning' })
      return
    }
  }

  salvando.value = true
  try {
    await gravar()
    toast.add({ title: 'Cadastro salvo', color: 'success' })
    open.value = false
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao salvar',
      color: 'error'
    })
  } finally {
    salvando.value = false
  }
}

async function alternarAtivo(linha: Linha) {
  const ativo = !linha.ativo
  try {
    if (aba.value === 'empresas') {
      const { error } = await client.from('empresas').update({ ativo }).eq('id', linha.id)
      if (error) throw error
      await refreshEmpresas()
    } else if (aba.value === 'terminais') {
      const { error } = await client.from('terminais').update({ ativo }).eq('id', linha.id)
      if (error) throw error
      await refreshTerminais()
    } else if (aba.value === 'filiais') {
      const { error } = await client.from('filiais').update({ ativo }).eq('id', linha.id)
      if (error) throw error
      await refreshFiliais()
    } else {
      const { error } = await client.from('produtos').update({ ativo }).eq('id', linha.id)
      if (error) throw error
      await refreshProdutos()
    }
    toast.add({ title: ativo ? 'Cadastro reativado' : 'Cadastro desativado', color: 'success' })
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao alterar situação',
      color: 'error'
    })
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Cadastros
        </h1>
        <p class="text-sm text-muted mt-0.5">
          Empresas, terminais, filiais e produtos usados por todo o sistema.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          size="sm"
          icon="i-lucide-plus"
          @click="novo"
        >
          {{ abaAtual.novo }}
        </UButton>
        <UButton
          to="/sessoes/configuracoes"
          variant="ghost"
          color="neutral"
          size="sm"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
      </div>
    </div>

    <div class="flex items-center gap-2">
      <UButton
        v-for="item in ABAS"
        :key="item.id"
        :variant="aba === item.id ? 'solid' : 'ghost'"
        :color="aba === item.id ? 'primary' : 'neutral'"
        size="sm"
        @click="aba = item.id"
      >
        {{ item.label }}
      </UButton>
    </div>

    <div class="flex flex-wrap items-center gap-4">
      <UInput
        v-model="busca"
        icon="i-lucide-search"
        placeholder="Buscar…"
        class="max-w-xs"
      />
      <UCheckbox
        v-model="mostrarInativos"
        label="Mostrar inativos"
      />
      <p
        v-if="inativosOcultos"
        class="text-xs text-muted"
      >
        {{ inativosOcultos }} inativo(s) oculto(s)
      </p>
    </div>

    <UCard>
      <div
        v-if="carregando"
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
                {{ abaAtual.colunas[0] }}
              </th>
              <th class="py-2 pr-3 font-medium">
                {{ abaAtual.colunas[1] }}
              </th>
              <th
                v-if="abaAtual.colunas[2]"
                class="py-2 pr-3 font-medium"
              >
                {{ abaAtual.colunas[2] }}
              </th>
              <th class="py-2 pr-3 font-medium">
                Situação
              </th>
              <th class="py-2 font-medium" />
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="linha in linhasFiltradas"
              :key="linha.id"
              class="border-b border-default/60"
            >
              <td class="py-3 pr-3 font-medium">
                {{ linha.c1 }}
              </td>
              <td class="py-3 pr-3 text-muted">
                {{ linha.c2 }}
              </td>
              <td
                v-if="abaAtual.colunas[2]"
                class="py-3 pr-3 text-muted"
              >
                {{ linha.c3 }}
              </td>
              <td class="py-3 pr-3">
                <div class="flex flex-wrap items-center gap-2">
                  <UBadge
                    :color="linha.ativo ? 'success' : 'neutral'"
                    variant="subtle"
                  >
                    {{ linha.ativo ? 'ativo' : 'inativo' }}
                  </UBadge>
                  <UBadge
                    v-for="m in linha.marcadores"
                    :key="m"
                    color="primary"
                    variant="subtle"
                  >
                    {{ m }}
                  </UBadge>
                </div>
              </td>
              <td class="py-3 text-right whitespace-nowrap">
                <UButton
                  size="sm"
                  variant="ghost"
                  icon="i-lucide-pencil"
                  @click="editar(linha.id)"
                />
                <UButton
                  size="sm"
                  variant="ghost"
                  color="neutral"
                  :icon="linha.ativo ? 'i-lucide-circle-slash' : 'i-lucide-rotate-ccw'"
                  :title="linha.ativo ? 'Desativar' : 'Reativar'"
                  @click="alternarAtivo(linha)"
                />
              </td>
            </tr>
          </tbody>
        </table>
        <p
          v-if="!linhasFiltradas.length"
          class="text-sm text-muted py-4"
        >
          Nenhum registro encontrado.
        </p>
      </div>
    </UCard>

    <p class="text-xs text-muted">
      Cadastros não são excluídos: desativar mantém o histórico legível e evita
      registros órfãos. O item desativado deixa de aparecer nas seleções das
      outras telas.
    </p>

    <UModal
      v-model:open="open"
      :ui="{ content: 'sm:max-w-4xl' }"
      :title="form.id ? 'Editar cadastro' : abaAtual.novo"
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

          <UFormField
            v-if="aba !== 'filiais'"
            label="Nome alternativo"
            help="Usado nas telas e relatórios quando o nome completo é longo."
          >
            <UInput
              v-model="form.nome_dois"
              class="w-full"
            />
          </UFormField>

          <UFormField
            v-if="aba === 'empresas'"
            label="Abreviação"
          >
            <UInput
              v-model="form.nome_abrev"
              class="w-full"
            />
          </UFormField>

          <UFormField
            v-if="aba === 'terminais'"
            label="Cidade"
          >
            <UInput
              v-model="form.cidade"
              class="w-full"
            />
          </UFormField>

          <UFormField
            v-if="aba === 'terminais'"
            label="Estoque de produtos compostos"
            help="Define se a base armazena o produto final pronto ou forma a mistura durante o carregamento."
          >
            <USelect
              v-model="form.modo_produtos_compostos"
              :items="[
                { label: 'Componentes separados', value: 'componentes_separados' },
                { label: 'Produto já misturado', value: 'produto_misturado' }
              ]"
              value-key="value"
              label-key="label"
              class="w-full"
            />
          </UFormField>

          <UFormField
            v-if="aba === 'filiais'"
            label="Terminal"
          >
            <USelect
              v-model="form.terminal_id"
              :items="terminalItems"
              value-key="value"
              label-key="label"
              placeholder="Sem vínculo"
              class="w-full"
            />
          </UFormField>

          <template v-if="aba === 'produtos'">
            <UFormField label="Código">
              <UInput
                v-model="form.codigo"
                placeholder="GAS, ETH, DSL…"
                class="w-full"
              />
            </UFormField>
            <UCheckbox
              v-model="form.tabela_alcool"
              label="Usa tabela de álcool"
              help="Define a tabela de conversão aplicada em CACL, certificados e bombeios."
            />
            <UCheckbox
              v-model="form.aditivo"
              label="É aditivo"
              help="Aparece na tela de controle de aditivo."
            />

            <div class="rounded-lg border border-default bg-elevated/40 p-4">
              <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
                <div>
                  <p class="text-sm font-medium">
                    Tipo operacional automático
                  </p>
                  <p class="mt-1 text-xs text-muted">
                    Produto puro entra no estoque; produto composto representa a formulação comercial vendida.
                  </p>
                </div>
                <UBadge
                  :color="form.composicao_ativa ? 'primary' : 'neutral'"
                  variant="subtle"
                >
                  {{ form.composicao_ativa ? 'Composto · venda' : 'Puro · compra e transferência' }}
                </UBadge>
              </div>
              <UCheckbox
                v-model="form.composicao_ativa"
                label="É um produto composto"
                help="Ex.: Gasolina C e Diesel B. A saída baixa os respectivos produtos puros da formulação."
              />

              <UCheckbox
                v-if="!form.composicao_ativa"
                v-model="form.venda_direta"
                class="mt-3"
                label="Também é vendido diretamente"
                help="Use para produto puro comercializado sem composição, como Etanol Hidratado."
              />

              <div
                v-if="form.composicao_ativa"
                class="mt-4 flex flex-col gap-4"
              >
                <div class="grid gap-4 sm:grid-cols-2">
                  <UFormField
                    label="Início da vigência"
                    required
                    help="Ao informar uma data posterior, a versão atual será encerrada no dia anterior."
                  >
                    <UInput
                      v-model="form.vigencia_inicio"
                      type="date"
                      class="w-full"
                    />
                  </UFormField>
                  <UFormField label="Fim da vigência">
                    <UInput
                      v-model="form.vigencia_fim"
                      type="date"
                      class="w-full"
                    />
                  </UFormField>
                </div>

                <div class="flex items-center justify-between gap-3">
                  <div>
                    <p class="text-sm font-medium">
                      Formulação física
                    </p>
                    <p class="text-xs text-muted">
                      Informe somente o percentual misturado; o restante será atribuído ao produto-base.
                    </p>
                  </div>
                  <UBadge
                    :color="percentualMistura > 0 && percentualMistura < 100 ? 'success' : 'warning'"
                    variant="subtle"
                  >
                    Base {{ percentualBase.toLocaleString('pt-BR', { maximumFractionDigits: 6 }) }}%
                  </UBadge>
                </div>

                <div class="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-default bg-default/50 p-3">
                  <UFormField
                    label="Produto-base físico"
                    required
                    help="Ex.: Gasolina A para Gasolina C; Diesel A para Diesel B."
                    class="min-w-64 flex-1"
                  >
                    <USelect
                      v-model="form.produto_base_id"
                      :items="produtoComponenteItems"
                      value-key="value"
                      label-key="label"
                      placeholder="Selecione o produto-base"
                      class="w-full"
                    />
                  </UFormField>
                  <div class="text-right">
                    <p class="text-xs text-muted">
                      Percentual automático da base
                    </p>
                    <p class="font-medium tabular-nums">
                      {{ percentualBase.toLocaleString('pt-BR', { maximumFractionDigits: 6 }) }}%
                    </p>
                  </div>
                </div>

                <div
                  v-for="(componente, indice) in form.componentes"
                  :key="indice"
                  class="grid items-end gap-3 rounded-lg border border-default bg-default/50 p-3 sm:grid-cols-[minmax(0,1fr)_12rem_auto]"
                >
                  <UFormField
                    :label="form.componentes.length > 1 ? `Componente de mistura ${indice + 1}` : 'Componente de mistura'"
                    required
                  >
                    <USelect
                      v-model="componente.produto_id"
                      :items="produtoMisturaItems"
                      value-key="value"
                      label-key="label"
                      placeholder="Ex.: Etanol Anidro"
                      class="w-full"
                    />
                  </UFormField>
                  <UFormField
                    label="Percentual da mistura (%)"
                    required
                  >
                    <UInput
                      v-model="componente.percentual"
                      type="number"
                      min="0.000001"
                      max="100"
                      step="0.000001"
                      class="w-full"
                    />
                  </UFormField>
                  <UButton
                    icon="i-lucide-trash-2"
                    color="error"
                    variant="ghost"
                    title="Remover componente"
                    @click="removerComponente(indice)"
                  />
                </div>

                <UButton
                  class="self-start"
                  icon="i-lucide-plus"
                  color="neutral"
                  variant="soft"
                  @click="adicionarComponente"
                >
                  Adicionar outro componente
                </UButton>
              </div>
            </div>
          </template>

          <UCheckbox
            v-model="form.ativo"
            label="Ativo"
            help="Inativo some das seleções, mas continua sendo exibido no histórico."
          />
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
