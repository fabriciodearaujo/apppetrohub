import assert from 'node:assert/strict'
import test from 'node:test'
import {
  numerosCompartimentos,
  numerosCompartimentosMovimentos
} from '../app/utils/movimentacaoCompartimentos.ts'

test('uma movimentação agrupada apresenta todos os compartimentos em ordem', () => {
  assert.deepEqual(numerosCompartimentos({
    compartimentos: [{ numero: 2 }, { numero: 1 }, { numero: 2 }],
    n_compartimento: null
  }), [1, 2])
})

test('movimentações históricas conservam seu compartimento original', () => {
  assert.deepEqual(numerosCompartimentos({ compartimentos: [], n_compartimento: 3 }), [3])
  assert.deepEqual(numerosCompartimentos({ n_compartimento: 4 }), [4])
})

test('metadados inválidos não viram números de compartimentos', () => {
  assert.deepEqual(numerosCompartimentos({
    compartimentos: [null, { numero: -1 }, { numero: 1.5 }, { numero: '2' }],
    n_compartimento: 2
  }), [2])
  assert.deepEqual(numerosCompartimentos({ compartimentos: null }), [])
})

test('certificado reúne números de movimentações novas e históricas sem duplicar', () => {
  assert.deepEqual(numerosCompartimentosMovimentos([
    { compartimentos: [{ numero: 2 }, { numero: 1 }] },
    { n_compartimento: 3 },
    { n_compartimento: 1 }
  ]), [1, 2, 3])
})
