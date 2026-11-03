import type { Json } from '~/types/database.types'

export interface EventoSobraPerda {
  analise_id: string | null
  cacl_id: string | null
  data_operacional: string
  detalhes: Json
  empresa_id: string | null
  empresa_nome: string | null
  evento_id: string
  movimentacao_base_litros: number | null
  movimentacao_id: string | null
  ordem_id: string | null
  produto_id: string | null
  produto_nome: string | null
  percentual: number | null
  referencia: string | null
  resultado_litros: number | null
  status: string
  tanque_id: string | null
  tanque_referencia: string | null
  terminal_id: string | null
  terminal_nome: string | null
  tipo_resultado: string
}
export type TipoResultado = 'descarga' | 'devolucao_armazenagem' | 'tanque'
export type DimensaoResultado = 'tipo' | 'mes' | 'base' | 'produto' | 'tanque'

export interface ResumoSobraPerda {
  chave: string
  tipo: string
  grupo: string
  movimentacaoBase: number
  sobra: number
  perda: number
  liquido: number
  percentual: number | null
  eventos: number
  pendentes: number
}

export const TIPOS_RESULTADO: Array<{ label: string, value: TipoResultado }> = [
  { label: 'Descarga', value: 'descarga' },
  { label: 'Devolução de armazenagem', value: 'devolucao_armazenagem' },
  { label: 'Tanque', value: 'tanque' }
]

export function nomeTipoResultado(tipo: string) {
  return TIPOS_RESULTADO.find(item => item.value === tipo)?.label ?? tipo
}

/** Documento de origem, sem confundir ajustes de tanque com notas fiscais. */
export function documentoSobraPerda(evento: EventoSobraPerda): string {
  if (evento.tipo_resultado === 'tanque') return `CACL ${evento.referencia || 'não informado'}`
  const d = evento.detalhes
  if (!d || typeof d !== 'object' || Array.isArray(d)) return 'Não informada'
  const valores = Array.isArray(d.notas_fiscais) ? d.notas_fiscais : [d.nota_fiscal]
  const notas = [...new Set(valores.filter((v): v is string => typeof v === 'string')
    .map(v => v.trim()).filter(Boolean))]
    .sort((a, b) => a.localeCompare(b, 'pt-BR', { numeric: true }))
  if (!notas.length) return 'Não informada'
  return notas.join('; ') + (d.nf_pendente === true ? '; Não informada (parte do grupo)' : '')
}

export function percentualDasSomas(resultado: number, base: number) {
  return base > 0 ? resultado / base * 100 : null
}

/** Um CACL cancelado permanece na auditoria, mas não é uma apuração vigente. */
export function eventosOperacionais(eventos: EventoSobraPerda[]) {
  return eventos.filter(evento => !(evento.tipo_resultado === 'tanque' && evento.status === 'cancelado'))
}

function valorGrupo(evento: EventoSobraPerda, dimensao: DimensaoResultado) {
  switch (dimensao) {
    case 'mes': return evento.data_operacional.slice(0, 7)
    case 'base': return evento.terminal_nome || 'Sem base'
    case 'produto': return evento.produto_nome || 'Sem produto'
    case 'tanque': return evento.tanque_referencia || 'Sem tanque'
    default: return nomeTipoResultado(evento.tipo_resultado)
  }
}

/**
 * Consolida eventos sem calcular média de percentuais.
 * O tipo sempre faz parte da chave para impedir a mistura de bases distintas.
 */
export function resumirSobrasPerdas(
  eventos: EventoSobraPerda[],
  dimensao: DimensaoResultado
): ResumoSobraPerda[] {
  const grupos = new Map<string, ResumoSobraPerda>()

  for (const evento of eventos) {
    const grupo = valorGrupo(evento, dimensao)
    const chave = dimensao === 'tipo' ? evento.tipo_resultado : `${evento.tipo_resultado}|${grupo}`
    const atual = grupos.get(chave) || {
      chave,
      tipo: evento.tipo_resultado,
      grupo,
      movimentacaoBase: 0,
      sobra: 0,
      perda: 0,
      liquido: 0,
      percentual: null,
      eventos: 0,
      pendentes: 0
    }

    atual.eventos++
    if (evento.resultado_litros == null || evento.movimentacao_base_litros == null) {
      atual.pendentes++
    } else {
      const resultado = Number(evento.resultado_litros)
      atual.movimentacaoBase += Number(evento.movimentacao_base_litros)
      atual.liquido += resultado
      if (resultado >= 0) atual.sobra += resultado
      else atual.perda += Math.abs(resultado)
    }
    grupos.set(chave, atual)
  }

  return [...grupos.values()]
    .map(item => ({
      ...item,
      percentual: percentualDasSomas(item.liquido, item.movimentacaoBase)
    }))
    .sort((a, b) => a.tipo.localeCompare(b.tipo) || a.grupo.localeCompare(b.grupo))
}
