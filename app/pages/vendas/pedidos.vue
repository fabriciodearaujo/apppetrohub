<script setup lang="ts">
import type { Database, Json } from '~/types/database.types'
import type { PedidoVenda, ItemPedidoVenda, HistoricoPedido } from '~/utils/pedidosVenda'
import { saldoItemPedido, statusPedido } from '~/utils/pedidosVenda'
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import { buscarTodasPaginas } from '~/utils/supabasePaginacao'
import { mensagemDeErro } from '~/utils/erroApi'

definePageMeta({ middleware: ['auth'] })
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const terminalId = auth.usuario?.terminalId
if (!terminalId) throw createError({ statusCode: 403, statusMessage: 'Selecione um terminal.' })
const { ids: produtosPermitidos, error: erroProdutos } = await useProdutosOperacao(terminalId, 'venda')
const busca = ref('')
const filtro = ref('abertos')
const aberto = ref(false)
const salvando = ref(false)
const selecionado = ref<PedidoVenda | null>(null)
const historico = ref<HistoricoPedido[]>([])
const form = reactive({ id: '', revisao: 0, cliente: '', data_prevista: dataHojeSaoPaulo(), observacoes: '', motivo: '', status: 'rascunho' as PedidoVenda['status'], itens: [] as ItemPedidoVenda[] })
const { data: catalogos } = await useAsyncData('pedidos-catalogos', async () => {
  const [produtos, regras] = await Promise.all([
    client.from('produtos').select('id,nome,ativo,permite_venda').order('nome'),
    client.from('aditivo_regras').select('produto_id,padrao_aditivado').eq('ativo', true)
  ])
  if (produtos.error) throw produtos.error
  if (regras.error) throw regras.error
  return { produtos: produtos.data, regras: regras.data }
})
const { data, pending, error, refresh } = await useAsyncData(`pedidos-venda-${terminalId}`, async () => {
  const pedidos = await buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client.from('pedidos_venda').select('*').eq('terminal_id', terminalId).order('numero', { ascending: false }).range(inicio, fim)
    return { data, error }
  })
  const ids = new Set(pedidos.map(p => p.id))
  const programacoes = await buscarTodasPaginas(async (inicio, fim) => {
    const { data, error } = await client.from('pedidos_venda_programacoes').select('*').order('id').range(inicio, fim)
    return { data, error }
  })
  return { pedidos, programacoes: programacoes.filter(p => ids.has(p.pedido_id)) }
})
const produtosItems = computed(() => (catalogos.value?.produtos ?? []).filter(p => produtosPermitidos.value.has(p.id)).map(p => ({ label: p.nome, value: p.id })))
const produtoNome = (id: string) => catalogos.value?.produtos.find(p => p.id === id)?.nome || id
const regra = (id: string) => catalogos.value?.regras.find(r => r.produto_id === id)
const estado = (p: PedidoVenda) => statusPedido(p, data.value?.programacoes ?? [])
const saldo = (p: PedidoVenda, i: ItemPedidoVenda) => saldoItemPedido(p, i, data.value?.programacoes ?? [])
const filtrados = computed(() => (data.value?.pedidos ?? []).filter((p) => {
  const texto = `${p.numero} ${p.cliente} ${p.vendedor_nome}`.toLocaleLowerCase('pt-BR')
  return texto.includes(busca.value.toLocaleLowerCase('pt-BR')) && (filtro.value === 'todos' || !['Programado', 'Cancelado'].includes(estado(p)))
}))
const litros = (v: number) => Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 3 })
const quando = (v: string) => new Date(v).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
function editar(p?: PedidoVenda) {
  Object.assign(form, {
    id: p?.id ?? '', revisao: p?.revisao ?? 0, cliente: p?.cliente ?? '',
    data_prevista: p?.data_prevista ?? dataHojeSaoPaulo(), observacoes: p?.observacoes ?? '', motivo: '',
    status: p?.status ?? 'rascunho', itens: p ? p.itens.map(i => ({ ...i })) : [{ produto_id: '', quantidade: 0, aditivado: false }]
  })
  aberto.value = true
}
async function ver(p: PedidoVenda) {
  selecionado.value = p
  historico.value = []
  const { data: h, error } = await client.from('pedidos_venda_historico').select('*').eq('pedido_id', p.id).order('revisao', { ascending: false })
  if (error) toast.add({ title: mensagemDeErro(error, 'Erro ao consultar histórico'), color: 'error' })
  else historico.value = h ?? []
}
async function salvar(status: PedidoVenda['status']) {
  if (salvando.value) return
  if (!form.cliente.trim() || !form.data_prevista || !form.itens.length || form.itens.some(i => !i.produto_id || !Number.isFinite(Number(i.quantidade)) || Number(i.quantidade) <= 0)) {
    toast.add({ title: 'Preencha cliente, data, produto e quantidade positiva em cada item.', color: 'warning' })
    return
  }
  if ((form.status === 'confirmado' || status === 'cancelado') && !form.motivo.trim()) {
    toast.add({ title: 'Informe o motivo da revisão/cancelamento.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.rpc('salvar_pedido_venda', {
      p_id: form.id || undefined, p_revisao: form.id ? form.revisao : undefined,
      p_dados: { terminal_id: terminalId, cliente: form.cliente.trim(), data_prevista: form.data_prevista, observacoes: form.observacoes, motivo: form.motivo, status,
        itens: form.itens.map(i => ({ ...i, quantidade: Number(i.quantidade) })) } as Json
    })
    if (error) throw error
    aberto.value = false
    await refresh()
    toast.add({ title: 'Pedido salvo com histórico.', color: 'success' })
  } catch (e) {
    toast.add({ title: mensagemDeErro(e, 'Erro ao salvar pedido'), color: 'error' })
  } finally { salvando.value = false }
}
</script>

<template>
  <div class="space-y-5">
    <UAlert
      v-if="erroProdutos"
      color="error"
      title="Não foi possível carregar os produtos permitidos neste terminal. Atualize a página."
    />
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Pedidos de venda
        </h1><p class="text-sm text-muted">
          {{ auth.usuario?.terminalNome }} · O pedido registra a solicitação do cliente, sem movimentar estoque.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/vendas/clientes"
          variant="ghost"
        >
          Clientes
        </UButton>
        <UButton
          to="/vendas/programacao"
          variant="outline"
        >
          Programação
        </UButton><UButton
          icon="i-lucide-plus"
          @click="editar()"
        >
          Novo pedido
        </UButton>
      </div>
    </div>
    <UAlert
      v-if="error"
      color="error"
      title="Não foi possível carregar os pedidos. Confirme a migration 111 e suas permissões."
    />
    <div class="flex flex-wrap gap-3">
      <UInput
        v-model="busca"
        placeholder="Pedido, cliente ou vendedor"
      /><USelect
        v-model="filtro"
        :items="[{ label: 'Em aberto', value: 'abertos' }, { label: 'Todos', value: 'todos' }]"
      /><UButton
        variant="ghost"
        @click="refresh()"
      >
        Atualizar
      </UButton>
    </div>
    <p
      v-if="pending"
      class="text-muted"
    >
      Carregando…
    </p>
    <p
      v-else-if="!filtrados.length"
      class="text-muted"
    >
      Nenhum pedido neste filtro.
    </p>
    <UCard
      v-for="p in filtrados"
      :key="p.id"
    >
      <div class="flex flex-wrap justify-between gap-2">
        <h2 class="font-semibold">
          #{{ p.numero }} · {{ p.cliente }}
        </h2><UBadge variant="subtle">
          {{ estado(p) }}
        </UBadge>
      </div>
      <p class="text-sm text-muted">
        Previsto: {{ p.data_prevista.split('-').reverse().join('/') }} · {{ p.vendedor_nome }} · Revisão {{ p.revisao }}
      </p>
      <div class="overflow-x-auto my-3">
        <table class="w-full text-sm text-left">
          <thead><tr><th>Produto</th><th>Pedido (L)</th><th>Programado (L)</th><th>Saldo (L)</th></tr></thead><tbody>
            <tr
              v-for="i in p.itens"
              :key="`${i.produto_id}-${i.aditivado}`"
            >
              <td class="py-2">
                {{ produtoNome(i.produto_id) }} · {{ i.aditivado ? 'Aditivado' : 'Comum' }}
              </td><td>{{ litros(i.quantidade) }}</td><td>{{ litros(i.quantidade - saldo(p, i)) }}</td><td>{{ litros(saldo(p, i)) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="flex gap-2">
        <UButton
          size="sm"
          variant="outline"
          @click="ver(p)"
        >
          Histórico / vínculos
        </UButton><UButton
          v-if="p.status !== 'cancelado'"
          size="sm"
          variant="outline"
          @click="editar(p)"
        >
          {{ p.status === 'rascunho' ? 'Editar / confirmar' : 'Revisar / cancelar saldo' }}
        </UButton><UButton
          v-if="p.status === 'confirmado' && estado(p) !== 'Programado'"
          size="sm"
          :to="`/vendas/nova?pedido=${p.id}`"
        >
          Programar
        </UButton>
      </div>
    </UCard>
    <UModal
      v-model:open="aberto"
      :title="form.id ? 'Revisar pedido' : 'Novo pedido'"
      :ui="{ content: 'sm:max-w-4xl' }"
    >
      <template #body>
        <div class="space-y-4">
          <UAlert
            color="neutral"
            variant="subtle"
            title="Quantidades em litros ambiente"
            description="A NF, o veículo e as bocas serão informados na programação. Um pedido confirmado só pode ser revisado com motivo. Cancelar encerra o saldo pendente, sem cancelar ordens já criadas."
          />
          <div class="grid sm:grid-cols-2 gap-3">
            <UFormField
              label="Cliente"
              required
            >
              <ClienteBusca
                v-model="form.cliente"
                class="w-full"
              />
            </UFormField><UFormField
              label="Data prevista"
              required
            >
              <UInput
                v-model="form.data_prevista"
                type="date"
                class="w-full"
              />
            </UFormField>
          </div>
          <div
            v-for="(item, index) in form.itens"
            :key="index"
            class="grid sm:grid-cols-4 gap-3 border border-default rounded p-3"
          >
            <UFormField
              label="Produto"
              required
            >
              <USelect
                v-model="item.produto_id"
                :items="produtosItems"
                class="w-full"
                @update:model-value="item.aditivado = regra(item.produto_id)?.padrao_aditivado ?? false"
              />
            </UFormField>
            <UFormField
              label="Quantidade (L)"
              required
            >
              <UInput
                v-model.number="item.quantidade"
                type="number"
                min="0.001"
                step="0.001"
                class="w-full"
              />
            </UFormField>
            <UFormField label="Tipo">
              <UCheckbox
                v-model="item.aditivado"
                label="Aditivado"
                :disabled="!regra(item.produto_id) || regra(item.produto_id)?.padrao_aditivado"
              />
            </UFormField>
            <UButton
              variant="ghost"
              color="error"
              :disabled="form.itens.length === 1"
              @click="form.itens.splice(index, 1)"
            >
              Remover item
            </UButton>
          </div>
          <UButton
            variant="outline"
            @click="form.itens.push({ produto_id: '', quantidade: 0, aditivado: false })"
          >
            Adicionar produto
          </UButton>
          <UFormField label="Observações">
            <UTextarea
              v-model="form.observacoes"
              class="w-full"
            />
          </UFormField>
          <UFormField
            v-if="form.id"
            label="Motivo da revisão / cancelamento"
            :required="form.status === 'confirmado'"
          >
            <UTextarea
              v-model="form.motivo"
              class="w-full"
            />
          </UFormField>
          <div class="flex flex-wrap justify-end gap-2">
            <UButton
              v-if="form.id"
              color="error"
              variant="outline"
              :loading="salvando"
              @click="salvar('cancelado')"
            >
              Cancelar saldo pendente
            </UButton><UButton
              v-if="form.status === 'rascunho'"
              variant="outline"
              :loading="salvando"
              @click="salvar('rascunho')"
            >
              Salvar rascunho
            </UButton><UButton
              :loading="salvando"
              @click="salvar('confirmado')"
            >
              {{ form.status === 'confirmado' ? 'Salvar revisão' : 'Confirmar pedido' }}
            </UButton>
          </div>
        </div>
      </template>
    </UModal>
    <UModal
      :open="!!selecionado"
      title="Pedido, programação e revisões"
      :ui="{ content: 'sm:max-w-4xl' }"
      @update:open="(v) => { if (!v) selecionado = null }"
    >
      <template #body>
        <div
          v-if="selecionado"
          class="space-y-4"
        >
          <p class="font-semibold">
            #{{ selecionado.numero }} · {{ selecionado.cliente }}
          </p><p class="whitespace-pre-wrap">
            {{ selecionado.observacoes }}
          </p>
          <div
            v-for="a in data?.programacoes.filter(a => a.pedido_id === selecionado?.id)"
            :key="a.id"
            class="rounded border border-default p-3"
          >
            {{ produtoNome(a.produto_id) }} · {{ a.aditivado ? 'Aditivado' : 'Comum' }} · {{ litros(a.quantidade) }} L · Revisão {{ a.pedido_revisao }}
            <UButton
              :to="`/circuito/ordem/${a.ordem_id}`"
              variant="link"
            >
              Abrir ordem
            </UButton>
          </div>
          <details
            v-for="h in historico"
            :key="h.id"
            class="border border-default rounded p-3"
          >
            <summary>Revisão {{ h.revisao }} · {{ h.usuario_nome }} · {{ quando(h.created_at) }} · {{ h.motivo || 'Edição do rascunho' }}</summary>
            <div class="grid sm:grid-cols-2 gap-3 mt-3">
              <div>
                <h3 class="font-semibold">
                  Antes
                </h3><p>{{ h.antes?.cliente || 'Criação' }} · {{ h.antes?.status }}</p><p
                  v-for="(i, idx) in h.antes?.itens"
                  :key="idx"
                >
                  {{ produtoNome(i.produto_id) }} · {{ i.aditivado ? 'Aditivado' : 'Comum' }}: {{ litros(i.quantidade) }} L
                </p><p>{{ h.antes?.data_prevista }} · {{ h.antes?.observacoes }}</p>
              </div><div>
                <h3 class="font-semibold">
                  Depois
                </h3><p>{{ h.depois.cliente }} · {{ h.depois.status }}</p><p
                  v-for="(i, idx) in h.depois.itens"
                  :key="idx"
                >
                  {{ produtoNome(i.produto_id) }} · {{ i.aditivado ? 'Aditivado' : 'Comum' }}: {{ litros(i.quantidade) }} L
                </p><p>{{ h.depois.data_prevista }} · {{ h.depois.observacoes }}</p>
              </div>
            </div>
          </details>
        </div>
      </template>
    </UModal>
  </div>
</template>
