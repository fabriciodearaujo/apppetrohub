import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { parse, compileTemplate } from '@vue/compiler-sfc'
import { ocupacaoTanque, estadoColetor, graficoTelemetria } from '../app/utils/tanquesAoVivo.ts'

test('ocupação exige validação explícita; nunca infere capacidade do ullage', () => {
  assert.equal(ocupacaoTanque(48000), null)
  assert.equal(ocupacaoTanque(48000, { validado: false, capacidade_litros: 60000 }), null)
  assert.equal(ocupacaoTanque(48000, { validado: true, capacidade_litros: 0 }), null)
  assert.equal(ocupacaoTanque(NaN, { validado: true, capacidade_litros: 60000 }), null)
  assert.deepEqual(ocupacaoTanque(48000, { validado: true, capacidade_litros: 60000 }), { percent: 80, visual: 80, free: 12000, overflow: false })
  assert.deepEqual(ocupacaoTanque(66000, { validado: true, capacidade_litros: 60000 }), { percent: 110.00000000000001, visual: 100, free: 0, overflow: true })
})
test('estado distingue atraso, ausência, desativação e relógio futuro', () => {
  const now = Date.parse('2026-11-18T20:00:00Z')
  assert.equal(estadoColetor(true, '2026-11-18T19:59:00Z', now), 'Leitura recente')
  assert.equal(estadoColetor(true, '2026-11-18T19:56:59Z', now), 'Sem leitura recente')
  assert.equal(estadoColetor(false, '2026-11-18T19:59:00Z', now), 'Desativado')
  assert.equal(estadoColetor(true, undefined, now), 'Aguardando leitura')
  assert.equal(estadoColetor(true, '2026-11-18T20:05:00Z', now), 'Conferir relógio do PC')
})
test('histórico corta linha nas lacunas, usa tempo real no eixo e trata volume constante', () => {
  const start = Date.parse('2026-11-18T19:00:00Z')
  const points = [0, 1, 10].map(min => ({ coletado_em: new Date(start + min * 60000).toISOString(), volume: 48000, temperatura: 30 }))
  const plot = graficoTelemetria(points, start, start + 3600000, 180000)
  assert.equal((plot.path.match(/M/g) || []).length, 2)
  assert.equal(plot.min, 48000)
  assert.equal(plot.max, 48000)
  assert.ok(plot.dots.every(p => Number.isFinite(p.x) && Number.isFinite(p.y)))
  assert.equal(graficoTelemetria([], start, start + 3600000, 180000), null)
  assert.equal(graficoTelemetria(points, start + 7200000, start + 10800000, 180000), null)
})
test('telas compilam; endereço antigo continua disponível sem duplicar rotina', async () => {
  for (const filename of ['app/pages/estoques/tanques-ao-vivo.vue', 'app/components/TanqueAoVivoCard.vue', 'app/components/HistoricoTanqueGrafico.vue', 'app/components/estoque/TankGauge.vue', 'app/pages/estoques/por-tanque.vue']) {
    const source = await readFile(new URL('../' + filename, import.meta.url), 'utf8')
    const { descriptor, errors } = parse(source)
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename, id: filename }).errors, [])
  }
  const page = await readFile(new URL('../app/pages/estoques/tanques-ao-vivo.vue', import.meta.url), 'utf8')
  assert.match(page, /alias: \['\/estoques\/medicao-automatica'\]/)
  assert.match(page, /result.value\?\.base === terminal.value/)
  assert.match(page, /history.value\?\.key === selectionKey.value/)
  assert.doesNotMatch(page, /\.from\('(cacl|movimentacoes|movimentacoes_tanque)'\)/)
})

test('telemetria reutiliza desenho do estoque sem preencher nível não validado', async () => {
  const card = await readFile(new URL('../app/components/TanqueAoVivoCard.vue', import.meta.url), 'utf8')
  const gauge = await readFile(new URL('../app/components/estoque/TankGauge.vue', import.meta.url), 'utf8')
  assert.match(card, /<EstoqueTankGauge/)
  assert.doesNotMatch(card, /<svg/)
  assert.match(card, /:volume="tank.volume"/)
  assert.match(card, /:produto="tank.product"/)
  assert.match(card, /:nivel-disponivel="!!fill"/)
  assert.match(card, /fill.overflow/)
  assert.match(card, /Sem leitura recente/)
  assert.match(gauge, /nivelDisponivel: true/)
  assert.match(gauge, /v-if="nivelDisponivel"/)
  assert.match(gauge, /prefers-reduced-motion/)
})
