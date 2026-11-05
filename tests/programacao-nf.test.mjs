import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import { parse, compileTemplate } from '@vue/compiler-sfc'

const source = readFileSync(new URL('../app/pages/vendas/nova.vue', import.meta.url), 'utf8')

test('programação compila o campo de NF de cada boca', () => {
  const { descriptor, errors } = parse(source)
  assert.deepEqual(errors, [])
  assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: 'nova.vue', id: 'programacao' }).errors, [])
  assert.match(descriptor.template.content, /v-model="c.nota_fiscal"/)
  assert.doesNotMatch(source, /notasPorGrupo/)
})

test('NF da boca é obrigatória antes da RPC e enviada como texto', () => {
  assert.match(source, /findIndex\(c => c.ativo && !c.nota_fiscal.trim\(\)\)/)
  assert.ok(source.indexOf('if (semNota >= 0)') < source.indexOf('client.rpc(\'criar_ordens_e_cadastrar_frota\''))
  assert.match(source, /nota_fiscal: c.nota_fiscal.trim\(\)/)
  assert.match(source, /JSON.stringify\(\[produtoId, cliente.toLocaleLowerCase\('pt-BR'\), pagamento, c.aditivado, notaFiscal\]\)/)
})

test('RPC existente encaminha compartimentos à rotina que agrupa por NF', () => {
  const programacao = readFileSync(new URL('../supabase/migrations/098_controle_aditivacao_carregamentos.sql', import.meta.url), 'utf8')
  const notas = readFileSync(new URL('../supabase/migrations/109_nf_por_compartimento_venda.sql', import.meta.url), 'utf8')
  assert.match(programacao, /criar_ordens_por_alocacao\(p_ordem, v_grupo.itens\)/)
  assert.match(programacao, /perform public.cadastrar_frota_da_ordem\(p_frota\)/)
  assert.match(notas, /group by produto, lower\(cliente\), pagamento, nf/)
  assert.match(notas, /Informe a Nota Fiscal de cada compartimento da venda/)
})
