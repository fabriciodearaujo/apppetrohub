export type ParcelaRodas = { movimentacao_id: string, compartimento: number, placa: string, volume_amb: number }
export type PosicaoRodas = { produto_id: string, produto_nome: string, capacidade_amb: number, sobre_rodas_20: number, tanques_20: number }
export type LoteRodas = { id: string, produto_id: string, produto_nome: string, placa: string, compartimento: number, nota_fiscal: string, recebido_em: string, saldo_20: number, saldo_amb_referencia: number, certificado: number }
export type DescargaRodas = { id: string, lote_id: string, data_mov: string, volume_amb: number, volume_20: number, observacoes: string }
export type ConsultaRodas = { posicoes: PosicaoRodas[], lotes: LoteRodas[], descargas: DescargaRodas[] }

export function validarParcelasRodas(parcelas: ParcelaRodas[], total: number) {
  if (!Number.isFinite(total) || total <= 0) return 'Apure primeiro o volume total recebido.'
  if (parcelas.some(p => !p.placa.trim() || !Number.isFinite(p.volume_amb) || p.volume_amb <= 0)) return 'Informe placa e volume positivo de cada parcela.'
  if (new Set(parcelas.map(p => p.compartimento)).size !== parcelas.length) return 'Compartimento repetido.'
  if (parcelas.reduce((s, p) => s + p.volume_amb, 0) > total) return 'O saldo sobre rodas ultrapassa o recebimento.'
  return null
}
