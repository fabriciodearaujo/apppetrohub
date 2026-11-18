export type ValidacaoTanque = {
  coletor_id: string
  terminal_id: string
  numero_tanque: number
  tanque_id: string
  referencia: string
  capacidade_litros: number
  validado: boolean
  validado_por: string
  atualizado_em: string
}
export interface PontoTelemetria { coletado_em: string, volume: number, temperatura: number }

export function ocupacaoTanque(volume: number, config?: Pick<ValidacaoTanque, 'validado' | 'capacidade_litros'>) {
  const capacity = Number(config?.capacidade_litros)
  if (!config?.validado || !Number.isFinite(capacity) || capacity <= 0 || !Number.isFinite(volume) || volume < 0) return null
  const percent = volume / capacity * 100
  return { percent, visual: Math.min(100, percent), free: Math.max(0, capacity - volume), overflow: volume > capacity }
}
export function estadoColetor(active: boolean, time?: string, now = Date.now()) {
  if (!active) return 'Desativado'
  if (!time) return 'Aguardando leitura'
  const age = now - Date.parse(time)
  if (!Number.isFinite(age) || age < -120000) return 'Conferir relógio do PC'
  return age > 180000 ? 'Sem leitura recente' : 'Leitura recente'
}
export function graficoTelemetria(points: PontoTelemetria[], start: number, end: number, gapMs: number) {
  const valid = points.filter(p => Number.isFinite(Number(p.volume)) && Number.isFinite(Date.parse(p.coletado_em)))
    .filter(p => Date.parse(p.coletado_em) >= start && Date.parse(p.coletado_em) <= end)
    .sort((a, b) => Date.parse(a.coletado_em) - Date.parse(b.coletado_em))
  if (!valid.length || end <= start) return null
  const min = Math.min(...valid.map(p => Number(p.volume)))
  const max = Math.max(...valid.map(p => Number(p.volume)))
  const pad = Math.max((max - min) * 0.12, 1)
  const bottom = Math.max(0, min - pad)
  const top = max + pad
  let previous = -Infinity
  const dots = valid.map((p) => {
    const time = Date.parse(p.coletado_em)
    const x = 70 + ((time - start) / (end - start)) * 890
    const y = 190 - ((Number(p.volume) - bottom) / (top - bottom)) * 160
    const move = time - previous > gapMs
    previous = time
    return { x, y, move, ...p }
  })
  return { min, max, bottom, top, dots, path: dots.map(p => `${p.move ? 'M' : 'L'}${p.x.toFixed(2)},${p.y.toFixed(2)}`).join(' ') }
}
