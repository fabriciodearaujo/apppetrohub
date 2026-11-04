import assert from 'node:assert/strict'
import test from 'node:test'
import { camposAlterados, linkAuditoria } from '../app/utils/auditoria.ts'

test('detalhes mostram somente campos alterados, incluindo remoções', () => {
  assert.deepEqual(camposAlterados({ antes: { status: 'pendente', volume: 10, numero: 3 }, depois: { status: 'emitido', numero: 3 } }), [
    { campo: 'status', antes: 'pendente', depois: 'emitido' },
    { campo: 'volume', antes: 10, depois: undefined }
  ])
})
test('criação e exclusão preservam seus lados da comparação', () => {
  assert.equal(camposAlterados({ antes: null, depois: { volume: 0 } })[0].depois, 0)
  assert.equal(camposAlterados({ antes: { volume: 0 }, depois: null })[0].antes, 0)
})
test('link de CACL usa apenas identificador válido e não inventa rota', () => {
  assert.equal(linkAuditoria({ tabela: 'cacl', registro_id: '00000000-0000-0000-0000-000000000001' }), '/operacao/cacl/00000000-0000-0000-0000-000000000001')
  assert.equal(linkAuditoria({ tabela: 'usuarios', registro_id: '00000000-0000-0000-0000-000000000001' }), undefined)
  assert.equal(linkAuditoria({ tabela: 'cacl', registro_id: '../usuarios' }), undefined)
})
