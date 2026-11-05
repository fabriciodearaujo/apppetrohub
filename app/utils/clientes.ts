export type Cliente = {
  id: string
  codigo: string
  nome: string
  nome_fantasia: string
  documento: string
  documento_valido: boolean
  inscricao_estadual: string
  tipo_pessoa_codigo: string
  tipo_pessoa_descricao: string
  uf: string
  cidade: string
  telefone: string
  agente_codigo: string
  agente_nome: string
  ativo: boolean
  origem_importacao: string | null
  created_at: string
}

/** Preserva a identidade do ERP mesmo quando duas pessoas possuem nomes iguais. */
export const referenciaCliente = (c: Pick<Cliente, 'codigo' | 'nome'>) => `${c.codigo} - ${c.nome}`
export function formatarDocumento(v: string) {
  if (v.length === 11) return v.replace(/^(\d{3})(\d{3})(\d{3})(\d{2})$/, '$1.$2.$3-$4')
  if (v.length === 14) return v.replace(/^(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})$/, '$1.$2.$3/$4-$5')
  return v
}
