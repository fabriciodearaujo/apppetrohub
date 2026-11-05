<script setup lang="ts">
import type { Database } from '~/types/database.types'

const props = defineProps<{ ordemId: string }>()
const client = useSupabaseClient<Database>()
const { data, error } = await useAsyncData(`pedido-ordem-${props.ordemId}`, async () => {
  const { data, error } = await client.from('pedidos_venda_programacoes').select('*').eq('ordem_id', props.ordemId)
  if (error) throw error
  const { data: produtos, error: produtoErro } = await client.from('produtos').select('id,nome')
  if (produtoErro) throw produtoErro
  return (data ?? []).map(p => ({ ...p, produtoNome: produtos?.find(i => i.id === p.produto_id)?.nome ?? p.produto_id }))
})
const litros = (v: number) => Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 3 })
</script>

<template>
  <UAlert
    v-if="error"
    color="warning"
    title="Não foi possível consultar a conferência do pedido comercial."
  />
  <UCard v-else-if="data?.length">
    <h2 class="font-semibold mb-3">
      Conferência com o pedido comercial
    </h2>
    <div
      v-for="p in data"
      :key="p.id"
      class="border-t border-default py-3 text-sm space-y-1"
    >
      <p>Pedido #{{ p.pedido_snapshot.numero }} · revisão {{ p.pedido_revisao }} · {{ p.pedido_snapshot.cliente }}</p>
      <p>{{ p.produtoNome }} · {{ p.aditivado ? 'Aditivado' : 'Comum' }}</p>
      <p>Solicitado no pedido: {{ litros(p.pedido_snapshot.itens.find(i => i.produto_id === p.produto_id && i.aditivado === p.aditivado)?.quantidade ?? 0) }} L · Nesta movimentação: {{ litros(p.quantidade) }} L ambiente</p>
      <p class="text-muted">
        Solicitação preservada no momento da programação. Entregas parciais são permitidas.
      </p>
    </div>
  </UCard>
</template>
