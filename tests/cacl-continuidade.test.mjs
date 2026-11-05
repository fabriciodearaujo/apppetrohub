import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const page = readFileSync(new URL('../app/pages/operacao/cacl/index.vue', import.meta.url), 'utf8')
const migration = readFileSync(new URL('../supabase/migrations/104_cacl_continuidade_sem_movimentacao.sql', import.meta.url), 'utf8')

test('abertura procura o último emitido anterior, não somente ontem', () => {
  const loading = page.slice(page.indexOf('async function carregarAberturaAnterior'), page.indexOf('function payload'))
  assert.match(loading, /\.lt\('data', form.data\)/)
  assert.match(loading, /\.order\('data', \{ ascending: false \}\)/)
  assert.doesNotMatch(loading, /\.eq\('data', dataAnterior\)/)
  assert.match(loading, /if \(movimentos\?\.length\)/)
})

test('uma falha na emissão reaproveita o registro persistido', () => {
  const saving = page.slice(page.indexOf('async function salvar'), page.indexOf('async function cancelar'))
  assert.ok(saving.indexOf('editId.value = created.id') > saving.indexOf('caclId = created.id'))
  assert.ok(saving.indexOf('editId.value = created.id') < saving.indexOf('client.rpc(\'emitir_cacl_reconciliado\''))
})

test('exceção automática mantém tanque, terminal, produto e janela sem movimento', () => {
  for (const required of [
    'anterior.tanque_id = v_cacl.tanque_id',
    'anterior.terminal_id = v_cacl.terminal_id',
    'anterior.produto_id = v_cacl.produto_id',
    'anterior.status = \'emitido\'',
    'anterior.volume_20_final is not null',
    'mt.data_mov >', 'mt.data_mov <=',
    'at time zone \'America/Sao_Paulo\'',
    'raise exception', 'cacl_tem_excecao_continuidade'
  ]) assert.ok(migration.includes(required), required)
  assert.doesNotMatch(migration, /grant |disable row level security/i)
})
