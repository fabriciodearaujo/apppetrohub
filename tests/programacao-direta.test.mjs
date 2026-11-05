import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'

const ler = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8')
test('programação direta sem consulta, seleção ou exigência de pedido', () => {
  const source = ler('app/pages/vendas/nova.vue')
  assert.doesNotMatch(source, /pedido_id|pedidos_venda|conferirProgramacaoPedido|Pedido confirmado/)
  assert.match(source, /<ClienteBusca[\s\S]*?v-model="c.cliente"/)
  assert.match(source, /nota_fiscal: c.nota_fiscal.trim\(\)/)
  assert.match(source, /useProdutosOperacao/)
  assert.match(source, /Number.isFinite/)
  assert.match(ler('app/pages/vendas/pedidos.vue'), /navigateTo\('\/vendas\/programacao'/)
  assert.doesNotMatch(ler('app/utils/modulos.ts'), /tipo: 'pedidos_venda'/)
})
