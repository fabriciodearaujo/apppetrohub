import assert from 'node:assert/strict'
import test from 'node:test'
import { calcularMedicaoCompartimentos, lerDadosLaboratoriais, numeroLaboratorial } from '../app/utils/medicaoCompartimentos.ts'

test('mesmo produto utiliza médias simples das três medições, preservando as amostras', () => {
  const resultado = calcularMedicaoCompartimentos([
    { numero: 1, temp_amostra: '30', densid_obs: '0,8320', temp_ct: '32' },
    { numero: 2, temp_amostra: '32', densid_obs: '834', temp_ct: '34' }
  ])
  assert.deepEqual(resultado, {
    medias: { temp_amostra: 31, densid_obs: 833, temp_ct: 33 },
    medicoes: [
      { numero: 1, temp_amostra: 30, densid_obs: 832, temp_ct: 32 },
      { numero: 2, temp_amostra: 32, densid_obs: 834, temp_ct: 34 }
    ]
  })
})

test('campos vazios, parciais e densidade zero nunca entram na média', () => {
  for (const campo of ['temp_amostra', 'densid_obs', 'temp_ct']) {
    for (const valor of ['', ' ', 'abc']) {
      const entrada = { numero: 1, temp_amostra: '30', densid_obs: '832', temp_ct: '32', [campo]: valor }
      assert.equal(calcularMedicaoCompartimentos([entrada]), null)
      assert.equal(lerDadosLaboratoriais(entrada), null)
    }
  }
  assert.equal(lerDadosLaboratoriais({ temp_amostra: '0', densid_obs: '0', temp_ct: '0' }), null)
  assert.equal(numeroLaboratorial(null), null)
  assert.equal(numeroLaboratorial(undefined), null)
  assert.equal(numeroLaboratorial(Infinity), null)
})

test('zero é temperatura válida; um compartimento mantém sua própria medição normalizada', () => {
  assert.deepEqual(lerDadosLaboratoriais({ temp_amostra: '0', densid_obs: '0.8320', temp_ct: '-2,5' }), {
    temp_amostra: 0, densid_obs: 832, temp_ct: -2.5
  })
})

test('médias não são arredondadas antes da consulta à conversão', () => {
  const resultado = calcularMedicaoCompartimentos([
    { numero: 1, temp_amostra: '30,001', densid_obs: '832,001', temp_ct: '32,001' },
    { numero: 2, temp_amostra: '30,002', densid_obs: '832,002', temp_ct: '32,002' }
  ])
  assert.ok(resultado)
  assert.ok(Math.abs(resultado.medias.temp_amostra - 30.0015) < 1e-10)
  assert.ok(Math.abs(resultado.medias.densid_obs - 832.0015) < 1e-10)
  assert.ok(Math.abs(resultado.medias.temp_ct - 32.0015) < 1e-10)
})

test('rejeita lista vazia e compartimentos duplicados', () => {
  assert.equal(calcularMedicaoCompartimentos([]), null)
  const entrada = { numero: 1, temp_amostra: '30', densid_obs: '832', temp_ct: '32' }
  assert.equal(calcularMedicaoCompartimentos([entrada, entrada]), null)
})
