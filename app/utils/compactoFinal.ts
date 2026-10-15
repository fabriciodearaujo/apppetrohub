export interface LinhaCompacto {
  produto_id: string
  produto_nome: string
  estoque_inicial: number
  entradas: number
  saidas: number
  estoque_final: number
  capacidade: number
  transito: number
  finalDoDia: number
  espaco: number
}

export interface BaseCompacto {
  id: string
  nome: string
  linhas: LinhaCompacto[]
}

export interface RelatorioCompacto {
  data: string
  filtro: string
  bases: BaseCompacto[]
}

export function totaisPorProduto(bases: BaseCompacto[]) {
  const produtos = new Map<string, { id: string, nome: string, tanque: number, transito: number, total: number }>()
  for (const base of bases) {
    for (const linha of base.linhas) {
      const atual = produtos.get(linha.produto_id) ?? {
        id: linha.produto_id,
        nome: linha.produto_nome,
        tanque: 0,
        transito: 0,
        total: 0
      }
      atual.tanque += linha.estoque_final
      atual.transito += linha.transito
      atual.total += linha.finalDoDia
      produtos.set(linha.produto_id, atual)
    }
  }
  return [...produtos.values()].sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR'))
}
