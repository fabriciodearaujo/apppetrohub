import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'
import ts from 'typescript'
import { parse, compileTemplate } from '@vue/compiler-sfc'

const ref = value => ({ value })
const fonte = path => readFileSync(new URL('../app/' + path, import.meta.url), 'utf8')

function carregarFuncao(path, nome, context) {
  const script = parse(fonte(path)).descriptor.scriptSetup.content
  const ast = ts.createSourceFile('page.ts', script, ts.ScriptTarget.Latest, true)
  const fn = ast.statements.find(node => ts.isFunctionDeclaration(node) && node.name?.text === nome)
  assert.ok(fn, nome)
  vm.createContext(context)
  vm.runInContext(ts.transpileModule(fn.getText(ast), {
    compilerOptions: { target: ts.ScriptTarget.ES2022 }
  }).outputText, context)
  return context[nome]
}

function contextoCriacao(rpc) {
  const c = { ativo: true, produto_id: 'produto', quantidade_amb: '100', capacidadeL: 1000, aditivado: false }
  const mensagens = []
  return {
    mensagens, salvando: ref(false), ordemCriada: ref(false),
    limparRetorno() {}, notificar: aviso => mensagens.push(aviso),
    form: { tipo_op: 'outro', sentido: 'entrada', terminal_id: 'terminal', valor_unit: '', valor_nf: '',
      origem: '', destino: '', nota_fiscal: '', data_ordem: '2026-11-21' },
    placaCavalo: ref('ABC1D23'), placasReboques: ref(['DEF4G56']),
    normalizarPlaca: value => value,
    placaReboqueUmAvulsa: ref(''), placaReboqueDoisAvulsa: ref(''),
    capacidadesReboqueUmAvulso: ref([]), capacidadesReboqueDoisAvulso: ref([]),
    reboquesSelecionados: ref([]), preenchidos: ref([{ c, i: 0 }]),
    compartimentos: ref([c]), gruposPorProduto: ref([{}]),
    placasSelecionadas: ref('ABC1D23'), conjuntoSelecionado: ref(null), veiculo: ref(null),
    placaReboqueUm: ref(''), placaReboqueDois: ref(''),
    client: { rpc }, navigateTo: async () => {}
  }
}

test('falha ao criar preserva preenchimento e libera nova tentativa', async () => {
  const context = contextoCriacao(async () => ({ error: { message: 'Sem conexão' } }))
  const antes = JSON.stringify(context.form)
  const salvar = carregarFuncao('pages/circuito/criar-ordem.vue', 'salvar', context)
  await salvar()
  assert.equal(JSON.stringify(context.form), antes)
  assert.equal(context.salvando.value, false)
  assert.equal(context.ordemCriada.value, false)
  assert.equal(context.mensagens.at(-1).title, 'Sem conexão')
})

test('clique repetido não cria duas ordens e navegação falha não permite recriar', async () => {
  let concluir
  let chamadas = 0
  const context = contextoCriacao(() => {
    chamadas++
    return new Promise(resolve => { concluir = resolve })
  })
  context.navigateTo = async () => { throw Error('Falha na navegação') }
  const salvar = carregarFuncao('pages/circuito/criar-ordem.vue', 'salvar', context)
  const primeira = salvar()
  await salvar()
  assert.equal(chamadas, 1)
  concluir({ data: [{ n_controle: 123 }], error: null })
  await primeira
  await salvar()
  assert.equal(chamadas, 1)
  assert.equal(context.ordemCriada.value, true)
  assert.match(context.mensagens.at(-1).title, /Ordem criada/)
})

test('falha em lote mantém seleção; operações concorrentes são bloqueadas', async () => {
  let concluir
  let chamadas = 0
  const mensagens = []
  const context = {
    selecionadas: ref(['a', 'b']), processandoLote: ref(false), avancando: ref(null),
    pending: ref(false), erroConsulta: ref(null), limparRetorno() {},
    notificar: aviso => mensagens.push(aviso), refresh: async () => {},
    client: { rpc: () => { chamadas++; return new Promise(resolve => { concluir = resolve }) } }
  }
  const atualizar = carregarFuncao('pages/circuito/visao-geral.vue', 'atualizarSelecionadas', context)
  const primeira = atualizar('avancar')
  await atualizar('programado')
  assert.equal(chamadas, 1)
  concluir({ error: { message: 'Falha' } })
  await primeira
  assert.deepEqual(context.selecionadas.value, ['a', 'b'])
  assert.equal(context.processandoLote.value, false)
  assert.equal(mensagens.at(-1).color, 'error')
})

test('templates do Circuito compilam', () => {
  for (const pagina of ['criar-ordem', 'visao-geral', 'radar', 'ordem/[id]', 'acompanhamento/[status]']) {
    const filename = 'pages/circuito/' + pagina + '.vue'
    const parsed = parse(fonte(filename))
    assert.deepEqual(parsed.errors, [])
    assert.deepEqual(compileTemplate({ source: parsed.descriptor.template.content, filename, id: pagina }).errors, [])
  }
})
