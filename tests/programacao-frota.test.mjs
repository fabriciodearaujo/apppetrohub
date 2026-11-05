import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import ts from 'typescript'
import { ref, computed, watch, nextTick } from 'vue'

const source = readFileSync(new URL('../app/pages/vendas/nova.vue', import.meta.url), 'utf8')
const trecho = (inicio, fim) => source.slice(source.indexOf(inicio), source.indexOf(fim, source.indexOf(inicio)))

function montar() {
  const avisos = []
  const veiculos = ref([
    { id: 'cavalo', placa: 'ABC1D23', tipo: 'terceiro', tanques: [] },
    { id: 'reboque', placa: 'DEF4G56', tipo: 'reboque_terceiro', tanques: [5, 10] }
  ])
  const codigo = trecho('const veiculoId =', 'const form =')
    + 'const compartimentos = ref([]);\n'
    + trecho('const ehReboque =', 'const terminalItems =')
    + trecho('const veiculoCadastradoId =', 'const preenchidos =')
    + '\nreturn { usarPlacaNaoCadastrada, usarPlacaReboqueUm, usarPlacaReboqueDois, selecionarReboqueUm, veiculoId, reboqueUmId, reboqueDoisId, capacidadesReboqueUmAvulso, capacidadesReboqueDoisAvulso, compartimentos, placasSelecionadas, capacidadesDoReboque };'
  const js = ts.transpileModule(codigo, { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText
  const executar = new Function('ref', 'computed', 'watch', 'veiculos', 'conjuntos', 'toast', 'normalizarPlaca', 'cadastroEhReboque', 'm3ParaLitros', js)
  const estado = executar(ref, computed, watch, veiculos, ref([]), { add: aviso => avisos.push(aviso) },
    valor => valor.toUpperCase().replace(/[^A-Z0-9]/g, ''),
    veiculo => veiculo.tipo.startsWith('reboque_'), valores => valores.map(n => n * 1000))
  return { ...estado, avisos }
}

test('programação oferece criar placa nos três campos e usa cadastro atômico do circuito', () => {
  assert.equal((source.match(/\screate-item\s/g) ?? []).length, 3)
  assert.match(source, /client.rpc\('criar_ordens_e_cadastrar_frota'/)
  assert.match(source, /p_frota: \{/)
  assert.match(source, /forma_pagamento: c.forma_pagamento!/)
  assert.match(source, /capacidadesAvulsas.some/)
})

test('normaliza placa, reutiliza cadastro e bloqueia reboque duplicado', async () => {
  const e = montar()
  e.usarPlacaNaoCadastrada('abc-1d23')
  await nextTick()
  assert.equal(e.veiculoId.value, 'cavalo')
  e.usarPlacaReboqueUm('def-4g56')
  await nextTick()
  assert.equal(e.reboqueUmId.value, 'reboque')
  assert.deepEqual(e.compartimentos.value.map(c => c.capacidadeL), [5000, 10000])
  e.usarPlacaReboqueDois('DEF4G56')
  assert.equal(e.reboqueDoisId.value, undefined)
  assert.equal(e.avisos.at(-1).title, 'Este reboque já foi selecionado.')
})

test('placas novas geram bocas e caminhão rígido não duplica placa', async () => {
  const e = montar()
  e.usarPlacaNaoCadastrada('ghi-7j89')
  await nextTick()
  e.usarPlacaReboqueUm('GHI7J89')
  e.capacidadesReboqueUmAvulso.value = ['5000', '3000']
  await nextTick()
  assert.deepEqual(e.placasSelecionadas.value, ['GHI7J89'])
  assert.deepEqual(e.capacidadesDoReboque(1), [5000, 3000])
  assert.deepEqual(e.compartimentos.value.map(c => c.quantidadeL), [5000, 3000])
  e.selecionarReboqueUm(null)
  await nextTick()
  assert.deepEqual(e.compartimentos.value, [])
  assert.deepEqual(e.capacidadesReboqueUmAvulso.value, [])
})
