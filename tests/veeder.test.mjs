import test from 'node:test'
import assert from 'node:assert/strict'
import net from 'node:net'
import { mkdtemp, writeFile, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { parseVeederInventory } from '../shared/veeder.ts'
import { readInventory, deliver } from '../scripts/veeder/collector.mjs'

const report = '\x01I20100\r\n18/11/26 19:09\r\nPETRONOL\r\n09.371.943/0005-29\r\nINVENTÁRIO NO TANQUE\r\n'
  + ' 3 HIDRATADO 48881 0 12334 1897.95 0.00 30.45\r\n'
  + ' 4 DIESEL -10 25077 0 36138 1093.00 0.00 30.32\r\n'
  + ' 5 GASOLINA 20848 0 40367 951.84 0.00 29.89\r\n'
  + ' 6 DIESEL S-500 20977 0 40238 956.21 0.00 30.14\r\n\x03'

test('relatório real Petronol: quatro tanques, TC zero indisponível e relógio separado', () => {
  const result = parseVeederInventory(report)
  assert.equal(result.deviceClock, '18/11/26 19:09')
  assert.equal(result.tanks.length, 4)
  assert.deepEqual(result.tanks.map(t => t.volume), [48881, 25077, 20848, 20977])
  assert.equal(result.tanks[0].temperature, 30.45)
  assert.ok(result.tanks.every(t => t.compensatedVolume === null))
})
test('não interpreta TC não-zero como temperatura de referência', () => {
  const result = parseVeederInventory(report.replace('48881 0', '48881 48200'))
  assert.equal(result.tanks[0].compensatedVolume, 48200)
  assert.equal(result.tanks[0].volume20, undefined)
})
test('rejeita truncamento, tanque duplicado, protocolo errado e linha corrompida', () => {
  for (const invalid of [report.slice(0, -1), report.replace(' 4 DIESEL', ' 3 DIESEL'), report.replace('I20100', 'I10100'), report.replace('30.45', 'abc'), report.replace('48881', '-1'), 'x'.repeat(65537)]) {
    assert.throws(() => parseVeederInventory(invalid))
  }
})
test('aceita decimais com vírgula', () => {
  assert.equal(parseVeederInventory(report.replace('1897.95', '1897,95')).tanks[0].height, 1897.95)
})
test('coletor envia somente SOH I20100 e acumula resposta fragmentada', async () => {
  let command = ''
  const server = net.createServer((socket) => {
    socket.once('data', (chunk) => {
      command = chunk.toString('ascii')
      socket.write(Buffer.from(report.slice(0, 80), 'latin1'))
      setTimeout(() => socket.end(Buffer.from(report.slice(80), 'latin1')), 10)
    })
  })
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve))
  try {
    const raw = await readInventory('127.0.0.1', server.address().port)
    assert.equal(command, '\x01I20100')
    assert.equal(raw, report)
  } finally { await new Promise(resolve => server.close(resolve)) }
})
test('conexão encerrada antes de ETX é rejeitada', async () => {
  const server = net.createServer(socket => socket.once('data', () => socket.end('I20100\nparcial')))
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve))
  try {
    await assert.rejects(readInventory('127.0.0.1', server.address().port), /concluir/)
  } finally {
    await new Promise(resolve => server.close(resolve))
  }
})
test('fila só remove arquivo após confirmação do UUID; falha/replay preservam payload', async (t) => {
  const directory = await mkdtemp(path.join(tmpdir(), 'petrohub-veeder-test-'))
  const file = path.join(directory, 'reading.json')
  const body = JSON.stringify({ id: 'stable-id', relatorio: report })
  await writeFile(file, body)
  const config = { endpoint: 'https://example.invalid/api/telemetria/leituras', token: 'test' }
  try {
    t.mock.method(globalThis, 'fetch', async (_url, options) => {
      assert.equal(options.body, body)
      assert.equal(options.redirect, 'error')
      return { ok: false, status: 503 }
    })
    await assert.rejects(deliver(file, config), /503/)
    assert.equal(await readFile(file, 'utf8'), body)
    globalThis.fetch.mock.mockImplementation(async () => ({ ok: true, json: async () => ({ accepted: true, id: 'wrong' }) }))
    await assert.rejects(deliver(file, config), /confirmação/)
    assert.equal(await readFile(file, 'utf8'), body)
    globalThis.fetch.mock.mockImplementation(async () => ({ ok: true, json: async () => ({ accepted: true, id: 'stable-id' }) }))
    await deliver(file, config)
    await assert.rejects(readFile(file), { code: 'ENOENT' })
  } finally { await rm(directory, { recursive: true }) }
})
