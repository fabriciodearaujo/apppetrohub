import type { Database } from '~/types/database.types'

export type MovFiscal = Pick<
  Database['public']['Tables']['movimentacoes']['Row'],
  | 'id'
  | 'tipo_op'
  | 'tipo_mov_orig'
  | 'tipo_mov_dest'
  | 'entrada_amb'
  | 'entrada_vinte'
  | 'saida_amb'
  | 'saida_vinte'
  | 'data_mov'
  | 'data_descarga'
  | 'produto_id'
  | 'cliente'
  | 'nota_fiscal'
  | 'placa'
  | 'empresa_id'
  | 'filial_id'
  | 'filial_origem_id'
  | 'filial_destino_id'
  | 'terminal_orig_id'
  | 'terminal_dest_id'
> & {
  produtos?: { nome: string; nome_dois: string | null } | null
}

export type LinhaFiscal = {
  id: string
  data: string
  tipo: string
  sentido: 'entrada' | 'saida' | 'neutro'
  produto: string
  cliente: string
  nota: string
  placa: string
  entrada_amb: number
  saida_amb: number
  entrada_vinte: number
  saida_vinte: number
  saldo_amb: number
  saldo_vinte: number
}

function dataEfetivaEntrada(m: MovFiscal) {
  return (m.data_descarga || m.data_mov).slice(0, 10)
}

function dataEfetivaSaida(m: MovFiscal) {
  return m.data_mov.slice(0, 10)
}

/** Classifica e normaliza volumes contábeis (paridade Flutter ContabilFisico). */
export function normalizarMovFiscal(m: MovFiscal): {
  sentido: 'entrada' | 'saida' | 'neutro'
  data: string
  entrada_amb: number
  entrada_vinte: number
  saida_amb: number
  saida_vinte: number
} | null {
  const ea = Number(m.entrada_amb || 0)
  const ev = Number(m.entrada_vinte || 0)
  const sa = Number(m.saida_amb || 0)
  const sv = Number(m.saida_vinte || 0)

  if (m.tipo_op === 'venda' || m.tipo_mov_orig === 'saida') {
    if (sa === 0 && sv === 0 && ea === 0 && ev === 0) return null
    return {
      sentido: 'saida',
      data: dataEfetivaSaida(m),
      entrada_amb: 0,
      entrada_vinte: 0,
      saida_amb: sa || ea,
      saida_vinte: sv || ev
    }
  }

  if (m.tipo_op === 'transf') {
    if (m.tipo_mov_dest === 'entrada' && (ea || ev)) {
      return {
        sentido: 'entrada',
        data: dataEfetivaEntrada(m),
        entrada_amb: ea,
        entrada_vinte: ev,
        saida_amb: 0,
        saida_vinte: 0
      }
    }
    if (m.tipo_mov_orig === 'saida' && (sa || sv)) {
      return {
        sentido: 'saida',
        data: dataEfetivaSaida(m),
        entrada_amb: 0,
        entrada_vinte: 0,
        saida_amb: sa,
        saida_vinte: sv
      }
    }
  }

  if (m.tipo_mov_dest === 'entrada' || ea || ev) {
    return {
      sentido: 'entrada',
      data: dataEfetivaEntrada(m),
      entrada_amb: ea,
      entrada_vinte: ev,
      saida_amb: 0,
      saida_vinte: 0
    }
  }

  if (sa || sv) {
    return {
      sentido: 'saida',
      data: dataEfetivaSaida(m),
      entrada_amb: 0,
      entrada_vinte: 0,
      saida_amb: sa,
      saida_vinte: sv
    }
  }

  return null
}

export function montarLinhasFiscais(
  movs: MovFiscal[],
  dataIni: string,
  dataFim: string
): { saldoInicialAmb: number, saldoInicialVinte: number, linhas: LinhaFiscal[] } {
  let saldoInicialAmb = 0
  let saldoInicialVinte = 0
  const noPeriodo: LinhaFiscal[] = []

  const ordenados = [...movs].sort((a, b) => {
    const da = (a.data_descarga || a.data_mov).localeCompare(b.data_descarga || b.data_mov)
    return da !== 0 ? da : a.id.localeCompare(b.id)
  })

  for (const m of ordenados) {
    const n = normalizarMovFiscal(m)
    if (!n) continue

    if (n.data < dataIni) {
      saldoInicialAmb += n.entrada_amb - n.saida_amb
      saldoInicialVinte += n.entrada_vinte - n.saida_vinte
      continue
    }
    if (n.data > dataFim) continue

    noPeriodo.push({
      id: m.id,
      data: n.data,
      tipo: m.tipo_op,
      sentido: n.sentido,
      produto: m.produtos?.nome_dois || m.produtos?.nome || '—',
      cliente: m.cliente || '—',
      nota: m.nota_fiscal || '—',
      placa: (m.placa || []).join(' / ') || '—',
      entrada_amb: n.entrada_amb,
      saida_amb: n.saida_amb,
      entrada_vinte: n.entrada_vinte,
      saida_vinte: n.saida_vinte,
      saldo_amb: 0,
      saldo_vinte: 0
    })
  }

  let amb = saldoInicialAmb
  let vinte = saldoInicialVinte
  for (const l of noPeriodo) {
    amb += l.entrada_amb - l.saida_amb
    vinte += l.entrada_vinte - l.saida_vinte
    l.saldo_amb = amb
    l.saldo_vinte = vinte
  }

  return { saldoInicialAmb, saldoInicialVinte, linhas: noPeriodo }
}
