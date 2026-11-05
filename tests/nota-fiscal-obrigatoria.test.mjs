import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const ler = path => readFileSync(new URL(path, import.meta.url), 'utf8')
const circuito = ler('../app/pages/circuito/criar-ordem.vue')
const venda = ler('../app/pages/vendas/nova.vue')
const sql = ler('../supabase/migrations/106_nota_fiscal_obrigatoria.sql')

test('circuito bloqueia compras e vendas sem NF antes de chamar o banco', () => {
  assert.match(circuito, /form.tipo_op === 'compra' && !form.nota_fiscal.trim\(\)/)
  assert.match(circuito, /c.ativo && !c.nota_fiscal.trim\(\)/)
  assert.match(circuito, /nota_fiscal: form.tipo_op === 'venda' \? c.nota_fiscal.trim\(\) : null/)
  assert.ok(circuito.indexOf('Informe o número da Nota Fiscal.') < circuito.indexOf('client.rpc(\'criar_ordens_e_cadastrar_frota\''))
})

test('circuito separa NF na prévia e não usa a NF geral em vendas', () => {
  assert.match(circuito, /JSON.stringify\(\[produtoId, cliente.toLocaleLowerCase\('pt-BR'\), c.aditivado, c.nota_fiscal.trim\(\)\]\)/)
  assert.match(circuito, /v-model="c.nota_fiscal"/)
  assert.match(circuito, /nota_fiscal: form.tipo_op === 'venda' \? null : form.nota_fiscal.trim\(\)/)
  const migracao = ler('../supabase/migrations/109_nf_por_compartimento_venda.sql')
  assert.match(migracao, /group by produto, lower\(cliente\), pagamento, nf/)
  assert.match(migracao, /'nota_fiscal', v_grupo.nf/)
  assert.match(migracao, /Informe a Nota Fiscal de cada compartimento/)
})

test('programação exige NF de cada boca e envia a nota nos compartimentos', () => {
  assert.match(venda, /findIndex\(c => c.ativo && !c.nota_fiscal.trim\(\)\)/)
  assert.match(venda, /nota_fiscal: c.nota_fiscal.trim\(\)/)
  assert.match(venda, /v-model="c.nota_fiscal"/)
  assert.ok(venda.indexOf('if (semNota >= 0)') < venda.indexOf('client.rpc(\'criar_vendas_programadas_com_aditivacao\''))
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
