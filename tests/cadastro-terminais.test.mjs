import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const ler = caminho => readFileSync(new URL(caminho, import.meta.url), 'utf8')

test('cadastro operacional não oferece filiais nem escreve na tabela legada', () => {
  const tela = ler('../app/pages/configuracoes/cadastros.vue')
  assert.match(tela, /id: 'terminais', label: 'Terminais'/)
  assert.doesNotMatch(tela, /id: 'filiais'|from\('filiais'\)/)
})

test('usuários mantêm acesso por terminais sem substituir vínculos legados', () => {
  const tela = ler('../app/pages/configuracoes/usuarios.vue')
  const servidor = ler('../server/utils/criarUsuario.ts')
  assert.match(tela, /rpc\('salvar_bases_usuario'/)
  assert.match(tela, /label="Terminais autorizados"/)
  assert.doesNotMatch(tela, /^\s*filial_id\s*:/m)
  assert.doesNotMatch(servidor, /filial_id/)
  assert.match(servidor, /from\('terminais'\)[\s\S]*?eq\('ativo', true\)/)
})
