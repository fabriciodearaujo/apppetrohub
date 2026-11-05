export type ItemPedidoVenda = { produto_id: string, aditivado: boolean, quantidade: number }
export type PedidoVenda = {
  id: string
  numero: number
  terminal_id: string
  cliente: string
  data_prevista: string
  observacoes: string
  status: 'rascunho' | 'confirmado' | 'cancelado'
  itens: ItemPedidoVenda[]
  revisao: number
  motivo_revisao: string
  criado_por: string
  vendedor_nome: string
  atualizado_por: string
  created_at: string
  updated_at: string
}
export type ProgramacaoPedido = {
  id: string
  pedido_id: string
  movimentacao_id: string
  ordem_id: string
  produto_id: string
  aditivado: boolean
  quantidade: number
  pedido_revisao: number
  pedido_snapshot: PedidoVenda
  created_at: string
}
export type HistoricoPedido = {
  id: string
  pedido_id: string
  revisao: number
  usuario_id: string
  usuario_nome: string
  motivo: string
  antes: PedidoVenda | null
  depois: PedidoVenda
  created_at: string
}

export function saldoItemPedido(pedido: PedidoVenda, item: ItemPedidoVenda, programacoes: ProgramacaoPedido[]) {
  const programado = programacoes.filter(p => p.pedido_id === pedido.id && p.produto_id === item.produto_id && p.aditivado === item.aditivado)
    .reduce((s, p) => s + Number(p.quantidade), 0)
  return Math.round((Number(item.quantidade) - programado) * 1000) / 1000
}

export function statusPedido(pedido: PedidoVenda, programacoes: ProgramacaoPedido[]) {
  if (pedido.status === 'rascunho') return 'Rascunho'
  if (pedido.status === 'cancelado') return 'Cancelado'
  if (pedido.itens.every(i => saldoItemPedido(pedido, i, programacoes) <= 0)) return 'Programado'
  if (pedido.itens.some(i => saldoItemPedido(pedido, i, programacoes) < Number(i.quantidade))) return 'Parcialmente programado'
  return 'Confirmado'
}

export type BocaPedido = { pedido_id?: string, produto_id?: string, aditivado: boolean, cliente: string, quantidade_amb: number }
export function conferirProgramacaoPedido(bocas: BocaPedido[], pedidos: PedidoVenda[], programacoes: ProgramacaoPedido[], terminalId?: string) {
  const usados = new Map<string, number>()
  for (const [i, boca] of bocas.entries()) {
    const pedido = pedidos.find(p => p.id === boca.pedido_id)
    if (!pedido || pedido.status !== 'confirmado' || pedido.terminal_id !== terminalId) return `Selecione um pedido confirmado do terminal para a boca ${i + 1}.`
    if (pedido.cliente.trim().toLocaleLowerCase('pt-BR') !== boca.cliente.trim().toLocaleLowerCase('pt-BR')) return `Cliente diverge do pedido #${pedido.numero}.`
    const item = pedido.itens.find(it => it.produto_id === boca.produto_id && it.aditivado === boca.aditivado)
    if (!item) return `Produto ou aditivação diverge do pedido #${pedido.numero}.`
    if (!Number.isFinite(boca.quantidade_amb) || boca.quantidade_amb <= 0) return 'Informe uma quantidade positiva.'
    const chave = JSON.stringify([pedido.id, item.produto_id, item.aditivado])
    const quantidade = (usados.get(chave) ?? 0) + boca.quantidade_amb
    usados.set(chave, quantidade)
    if (Math.round(quantidade * 1000) > Math.round(saldoItemPedido(pedido, item, programacoes) * 1000)) return `Quantidade excede o saldo do pedido #${pedido.numero}.`
  }
  return null
}
