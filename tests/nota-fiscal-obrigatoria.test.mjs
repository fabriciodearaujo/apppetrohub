import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const ler = path => readFileSync(new URL(path, import.meta.url), 'utf8')
const circuito = ler('../app/pages/circuito/criar-ordem.vue')
const venda = ler('../app/pages/vendas/nova.vue')
const sql = ler('../supabase/migrations/106_nota_fiscal_obrigatoria.sql')

test('circuito bloqueia compras e vendas sem NF antes de chamar o banco', () => {
  assert.match(circuito, /\['compra', 'venda'\]\.includes\(form.tipo_op\) && !form.nota_fiscal.trim\(\)/)
  assert.ok(circuito.indexOf('Informe o número da Nota Fiscal.') < circuito.indexOf("client.rpc('criar_ordens_e_cadastrar_frota'"))
})

test('programação exige NF de cada grupo e envia a nota nos compartimentos', () => {
  assert.match(venda, /gruposPorProduto.value.some\(grupo => !notasPorGrupo.value\[grupo.chave\]\?\.trim\(\)\)/)
  assert.match(venda, /nota_fiscal: notasPorGrupo.value\[/)
  assert.match(venda, /v-model="notasPorGrupo\[grupo.chave\]"/)
})

test('proteção do banco cobre inserts e impede apagar NF sem bloquear atualizações legadas', () => {
  assert.match(sql, /before insert or update of nota_fiscal, tipo_op/)
  assert.match(sql, /new.nota_fiscal is not distinct from old.nota_fiscal/)
  assert.match(sql, /new.tipo_op in \('compra', 'venda'\)/)
  assert.match(sql, /\[\^\[:space:\]\]/)
  assert.doesNotMatch(sql, /update public.movimentacoes set/i)
})

test('programação separa NF e cliente e repassa NF à criação oficial', () => {
  assert.match(sql, /btrim\(c.item->>''nota_fiscal''\), lower\(btrim\(c.item->>''cliente''\)\)/)
  assert.match(sql, /jsonb_build_object\(''nota_fiscal'', v_grupo.nota_fiscal\)/)
})
