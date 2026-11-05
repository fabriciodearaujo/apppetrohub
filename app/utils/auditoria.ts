export type EventoAuditoria = {
  id: string
  ocorrido_em: string
  transacao_id: number
  usuario_id: string | null
  usuario_nome: string
  origem: string
  ip_informado: string | null
  sessao_id: string | null
  terminal_id: string | null
  terminal_nome: string | null
  tabela: string
  registro_id: string
  numero: string | null
  acao: string
  data_operacional: string | null
  antes: Record<string, unknown> | null
  depois: Record<string, unknown> | null
}

export const entidadesAuditoria: Record<string, string> = {
  pedidos_venda: 'Pedido de venda', pedidos_venda_programacoes: 'Programação vinculada ao pedido',
  cacl: 'CACL', ordens_analises: 'Certificado', ordens: 'Ordem',
  movimentacoes: 'Movimentação', movimentacoes_tanque: 'Estoque do tanque',
  notas_fiscais: 'Nota fiscal', bombeios: 'Bombeio', medicoes: 'Medição',
  temp_e_dens: 'Amostra de laboratório', tanques: 'Tanque', terminais: 'Terminal',
  usuarios: 'Usuário', permissoes: 'Permissão', usuario_terminais: 'Acesso a terminal'
}

export function camposAlterados(evento: Pick<EventoAuditoria, 'antes' | 'depois'>) {
  return [...new Set([...Object.keys(evento.antes ?? {}), ...Object.keys(evento.depois ?? {})])]
    .filter(campo => JSON.stringify(evento.antes?.[campo]) !== JSON.stringify(evento.depois?.[campo]))
    .map(campo => ({ campo, antes: evento.antes?.[campo], depois: evento.depois?.[campo] }))
}

export function linkAuditoria(evento: Pick<EventoAuditoria, 'tabela' | 'registro_id'>) {
  if (!/^[\da-f-]{36}$/i.test(evento.registro_id)) return undefined
  if (evento.tabela === 'cacl') return `/operacao/cacl/${evento.registro_id}`
  return undefined
}
