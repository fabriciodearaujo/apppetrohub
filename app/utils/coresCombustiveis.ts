// Identidade visual dos produtos, compartilhada entre estoque e telemetria.
const paleta = {
  hidratado: { cor: '#009447', sombra: '#006b33' },
  s10: { cor: '#f5e600', sombra: '#b8a900' },
  gasolina: { cor: '#f4511e', sombra: '#b93812' },
  s500: { cor: '#d4145a', sombra: '#990d40' },
  neutro: { cor: '#94a3b8', sombra: '#64748b' }
} as const

export function coresCombustivel(produto?: string | null) {
  const nome = (produto ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase()
  const compacto = nome.replace(/[^A-Z0-9]/g, '')
  if (/\bHIDRATADO\b/.test(nome) || compacto === 'AEHC') return paleta.hidratado
  if (nome.includes('GASOLINA')) return paleta.gasolina
  if (compacto.includes('DIESEL') || /^S\d/.test(compacto)) {
    if (/S?500(?:\D|$)/.test(compacto)) return paleta.s500
    if (/S?10(?:\D|$)/.test(compacto)) return paleta.s10
  }
  return paleta.neutro
}
