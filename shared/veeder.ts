/** Relatório ASCII I20100. Não infere unidades nem temperatura de referência. */
export interface VeederTank {
  number: number
  product: string
  volume: number
  compensatedVolume: number | null
  ullage: number
  height: number
  water: number
  temperature: number
}

export function parseVeederInventory(raw: string) {
  if (raw.length > 65536 || !raw.includes('\x03')) throw new Error('Relatório incompleto ou grande demais.')
  const text = raw.split('\x01').join('').split('\x02').join('').split('\x03').join('')
  if (!/^\s*I20100\s/m.test(text)) throw new Error('Resposta não corresponde a I20100.')
  const clock = text.match(/\b\d{2}\/\d{2}\/\d{2}\s+\d{2}:\d{2}\b/)?.[0]
  if (!clock) throw new Error('Relógio do equipamento ausente.')
  const tanks: VeederTank[] = []
  for (const line of text.split(/\r?\n/)) {
    if (!/^\s*\d+\s+/.test(line)) continue
    const match = line.match(/^\s*(\d+)\s+(.+?)\s+(-?\d+(?:[.,]\d+)?)\s+(-?\d+(?:[.,]\d+)?)\s+(-?\d+(?:[.,]\d+)?)\s+(-?\d+(?:[.,]\d+)?)\s+(-?\d+(?:[.,]\d+)?)\s+(-?\d+(?:[.,]\d+)?)\s*$/)
    if (!match) throw new Error('Linha de tanque inválida; relatório rejeitado.')
    const number = Number(match[1])
    const values = match.slice(3).map(v => Number(v.replace(',', '.')))
    if (number < 1 || number > 999 || tanks.some(t => t.number === number)
      || values.some(v => !Number.isFinite(v) || Math.abs(v) > 10000000)
      || values.slice(0, 5).some(v => v < 0) || values[5]! < -50 || values[5]! > 100) {
      throw new Error('Valores de tanque inválidos.')
    }
    tanks.push({ number, product: match[2]!.trim(), volume: values[0]!, compensatedVolume: values[1] === 0 ? null : values[1]!,
      ullage: values[2]!, height: values[3]!, water: values[4]!, temperature: values[5]! })
  }
  if (!tanks.length || tanks.length > 100) throw new Error('Nenhum tanque válido no relatório.')
  return { deviceClock: clock, tanks }
}
