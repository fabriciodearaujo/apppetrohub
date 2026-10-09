import assert from 'node:assert/strict'
import test from 'node:test'
import { acessoNegadoNoPerfil, PerfilAcessoNegado } from '../app/utils/perfilAcesso.ts'

test('distingue recusa real de acesso de falha transitória', () => {
  assert.equal(acessoNegadoNoPerfil(new PerfilAcessoNegado('Usuário bloqueado.')), true)
  assert.equal(acessoNegadoNoPerfil(new Error('Falha de rede.')), false)
  assert.equal(acessoNegadoNoPerfil({ code: 'PGRST301' }), false)
})
