import test from 'node:test'
import assert from 'node:assert/strict'
import { coresCombustivel } from '../app/utils/coresCombustiveis.ts'

test('mesmas cores para nomes do cadastro e da central', () => {
  for (const [nomes, cor] of [
    [['HIDRATADO', 'Etanol Hidratado', 'AEHC'], '#009447'],
    [['DIESEL -10', 'Diesel B S-10', 'Óleo Diesel S10 A', 'S-10'], '#f5e600'],
    [['GASOLINA', 'Gasolina C', 'Gasolina A'], '#f4511e'],
    [['DIESEL S-500', 'Diesel B S500', 'S-500'], '#d4145a']
  ]) {
    for (const nome of nomes) assert.equal(coresCombustivel(nome).cor, cor, nome)
  }
})

test('produto desconhecido não recebe identidade de outro combustível', () => {
  for (const nome of [null, undefined, '', 'Anidro', 'B-100', 'Diesel S100']) {
    assert.equal(coresCombustivel(nome).cor, '#94a3b8')
  }
})
