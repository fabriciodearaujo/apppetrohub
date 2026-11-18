import net from 'node:net'
import { randomUUID } from 'node:crypto'
import { mkdir, readFile, writeFile, rename, readdir, unlink, appendFile, stat } from 'node:fs/promises'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

export function readInventory(host, port = 10001) {
  return new Promise((resolve, reject) => {
    let finished = false
    const chunks = []
    let size = 0
    const socket = new net.Socket()
    const timeout = setTimeout(() => done(new Error('TLS4 não respondeu em 10 segundos.')), 10000)
    function done(error, report) {
      if (finished) return
      finished = true
      clearTimeout(timeout)
      socket.destroy()
      if (error) reject(error)
      else resolve(report)
    }
    socket.on('error', () => done(new Error('Falha na conexão com TLS4.')))
    socket.on('end', () => done(new Error('TLS4 encerrou antes de concluir o relatório.')))
    socket.on('data', (chunk) => {
      size += chunk.length
      if (size > 65536) return done(new Error('Relatório acima do limite.'))
      chunks.push(chunk)
      if (chunk.includes(3)) {
        const bytes = Buffer.concat(chunks)
        done(null, bytes.subarray(0, bytes.indexOf(3) + 1).toString('latin1'))
      }
    })
    // Único comando permitido no coletor. Nenhuma operação de escrita/configuração.
    socket.connect(port, host, () => socket.write(Buffer.from('\x01I20100', 'ascii')))
  })
}

export async function deliver(file, config) {
  const body = await readFile(file, 'utf8')
  const payload = JSON.parse(body)
  const response = await fetch(config.endpoint, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
    headers: { 'Content-Type': 'application/json', 'Authorization': `Bearer ${config.token}` }, body
  })
  if (!response.ok) throw new Error(`Envio HTTP ${response.status}; leitura preservada.`)
  const result = await response.json()
  if (result.accepted !== true || result.id !== payload.id) throw new Error('Resposta sem confirmação; leitura preservada.')
  await unlink(file)
}

async function main() {
  const configPath = path.resolve(process.argv[2] || 'config.json')
  const root = path.dirname(configPath)
  const config = JSON.parse(await readFile(configPath, 'utf8'))
  const url = new URL(config.endpoint)
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash || url.pathname !== '/api/telemetria/leituras') throw new Error('Endpoint HTTPS inválido.')
  if (!/^phc_[a-f0-9]{64}$/.test(config.token)) throw new Error('Credencial inválida.')
  if (net.isIP(config.host) !== 4 || !/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(config.host)) throw new Error('Use o IP privado da central.')
  const queue = path.join(root, 'queue')
  await mkdir(queue, { recursive: true })
  async function log(message) {
    const file = path.join(root, 'collector.log')
    if ((await stat(file).catch(() => ({ size: 0 }))).size > 1048576) await rename(file, path.join(root, 'collector.previous.log'))
    await appendFile(file, `${new Date().toISOString()} ${message}\n`)
  }
  let stopping = false
  process.on('SIGINT', () => {
    stopping = true
  })
  process.on('SIGTERM', () => {
    stopping = true
  })
  await log('Coletor iniciado. Somente I20100; intervalo 60s.')
  while (!stopping) {
    const started = Date.now()
    try {
      const files = (await readdir(queue)).filter(f => f.endsWith('.json'))
      if (files.length >= 10000) {
        await log('Fila cheia (10000): coleta suspensa até reenvio; nenhum arquivo descartado.')
      } else {
        const report = await readInventory(config.host)
        const record = { id: randomUUID(), coletado_em: new Date().toISOString(), relatorio: report }
        const filename = path.join(queue, `${record.coletado_em.replace(/[:.]/g, '-')}-${record.id}.json`)
        await writeFile(`${filename}.tmp`, JSON.stringify(record), { flag: 'wx' })
        await rename(`${filename}.tmp`, filename)
      }
    } catch (error) { await log(`Coleta: ${error.message}`) }
    // Primeiro a leitura mais recente, depois o histórico. Replay não sobrescreve a atual.
    const pending = (await readdir(queue)).filter(f => f.endsWith('.json')).sort()
    const newest = pending.pop()
    const batch = newest ? [newest, ...pending.slice(0, 19)] : []
    for (const file of batch) {
      try {
        await deliver(path.join(queue, file), config)
      } catch (error) {
        // Erros de rede não incluem headers/credencial nos logs.
        await log(`Envio: ${error.message.startsWith('Envio HTTP') ? error.message : 'Sem confirmação; fila preservada.'}`)
        break
      }
    }
    if (batch.length) await log(`Fila pendente: ${(await readdir(queue)).filter(f => f.endsWith('.json')).length}`)
    if (!stopping) await new Promise(resolve => setTimeout(resolve, Math.max(1000, 60000 - (Date.now() - started))))
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch(() => {
    console.error('Coletor interrompido. Verifique configuração, permissões e collector.log.')
    process.exitCode = 1
  })
}
