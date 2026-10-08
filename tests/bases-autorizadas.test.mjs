import assert from 'node:assert/strict'
import test from 'node:test'
import { escolherBaseAtiva } from '../app/utils/basesAutorizadas.ts'

const bases = [{ id: 'janauba', nome: 'Janaúba' }, { id: 'montes-claros', nome: 'Montes Claros' }]

test('restaura somente uma base ainda autorizada', () => {
  assert.equal(escolherBaseAtiva(bases, 'montes-claros', 'janauba')?.id, 'montes-claros')
  assert.equal(escolherBaseAtiva(bases, 'revogada', 'janauba')?.id, 'janauba')
})

test('usa a primeira base permitida se a principal não estiver disponível', () => {
  assert.equal(escolherBaseAtiva(bases, 'revogada', 'inativa')?.id, 'janauba')
  assert.equal(escolherBaseAtiva([], 'janauba', 'janauba'), undefined)
})
