import assert from 'node:assert/strict'
import test from 'node:test'
import { lerDadosLaboratoriais, numeroLaboratorial } from '../app/utils/medicaoCompartimentos.ts'

test('aceita as três médias já informadas, sem calcular outra média ou arredondar', () => {
  assert.deepEqual(lerDadosLaboratoriais({
    temp_amostra: '22,75', densid_obs: '0,8105', temp_ct: '23,25'
  }), {
    temp_amostra: 22.75,
    densid_obs: 810.5,
    temp_ct: 23.25
  })
})

test('campos vazios, parciais e densidade zero não viram análise', () => {
  for (const campo of ['temp_amostra', 'densid_obs', 'temp_ct']) {
    for (const valor of ['', ' ', 'abc']) {
      const entrada = { temp_amostra: '30', densid_obs: '832', temp_ct: '32', [campo]: valor }
      assert.equal(lerDadosLaboratoriais(entrada), null)
    }
  }
  assert.equal(lerDadosLaboratoriais({ temp_amostra: '0', densid_obs: '0', temp_ct: '0' }), null)
  assert.equal(numeroLaboratorial(null), null)
  assert.equal(numeroLaboratorial(Infinity), null)
})

test('zero é temperatura válida e densidade em kg/m³ mantém o valor informado', () => {
  assert.deepEqual(lerDadosLaboratoriais({ temp_amostra: '0', densid_obs: '832,25', temp_ct: '-2,5' }), {
    temp_amostra: 0, densid_obs: 832.25, temp_ct: -2.5
  })
})
