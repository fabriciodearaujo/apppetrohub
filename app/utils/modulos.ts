export interface SessaoMenu {
  slug: string
  label: string
  icon: string
  emBreve?: boolean
}

export interface CardCatalogo {
  tipo: string
  titulo: string
  sessao: string
  descricao: string
  icone: string
  ordem: number
  rota: string
  emBreve?: boolean
}

/** Ordem do menu lateral (inspirado no Base-X home1). */
export const SESSOES_MENU: SessaoMenu[] = [
  { slug: 'inicio', label: 'Início', icon: 'i-lucide-house' },
  { slug: 'estoques', label: 'Estoques', icon: 'i-lucide-package' },
  { slug: 'operacao', label: 'Operação', icon: 'i-lucide-gauge' },
  { slug: 'circuito', label: 'Circuito', icon: 'i-lucide-git-branch' },
  { slug: 'vendas', label: 'Vendas', icon: 'i-lucide-shopping-cart' },
  { slug: 'frota', label: 'Gestão de Frota', icon: 'i-lucide-truck' },
  { slug: 'suprimentos', label: 'Suprimentos', icon: 'i-lucide-boxes' },
  { slug: 'laboratorio', label: 'Laboratório', icon: 'i-lucide-flask-conical' },
  { slug: 'financeiro', label: 'Financeiro', icon: 'i-lucide-wallet' },
  { slug: 'juridico', label: 'Jurídico', icon: 'i-lucide-scale', emBreve: true },
  { slug: 'contratos', label: 'Gestão de contratos', icon: 'i-lucide-file-signature' },
  { slug: 'rh', label: 'Recursos Humanos', icon: 'i-lucide-users-round', emBreve: true },
  { slug: 'almoxarifado', label: 'Almoxarifado', icon: 'i-lucide-warehouse' },
  { slug: 'manutencao', label: 'Manutenção e ativos', icon: 'i-lucide-wrench', emBreve: true },
  { slug: 'compliance', label: 'Segurança & Compliance', icon: 'i-lucide-shield-alert', emBreve: true },
  { slug: 'relatorios', label: 'Relatórios', icon: 'i-lucide-bar-chart-3' },
  { slug: 'configuracoes', label: 'Configurações', icon: 'i-lucide-settings' },
  { slug: 'suporte', label: 'Suporte', icon: 'i-lucide-life-buoy' }
]

/** Catálogo local (fonte de rotas/ícones). Seed do DB alinha por `tipo`. */
export const CARDS_CATALOGO: CardCatalogo[] = [
  // Configurações
  { tipo: 'usuarios', titulo: 'Usuários', sessao: 'Configurações', descricao: 'Gestão de usuários', icone: 'i-lucide-users', ordem: 10, rota: '/configuracoes/usuarios' },
  { tipo: 'controle_acesso', titulo: 'Controle de acesso', sessao: 'Configurações', descricao: 'Permissões por módulo', icone: 'i-lucide-shield', ordem: 20, rota: '/configuracoes/controle-acesso' },

  // Operação
  { tipo: 'ordens_analise', titulo: 'Ordens / Análises', sessao: 'Operação', descricao: 'Ordens de análise', icone: 'i-lucide-clipboard-list', ordem: 10, rota: '/modulos/ordens_analise' },
  { tipo: 'historico_cacl', titulo: 'Histórico CACL', sessao: 'Operação', descricao: 'Histórico de CACLs', icone: 'i-lucide-history', ordem: 20, rota: '/modulos/historico_cacl' },
  { tipo: 'tabelas_conversao', titulo: 'Tabelas de conversão', sessao: 'Operação', descricao: 'TCV / TCD', icone: 'i-lucide-table', ordem: 30, rota: '/modulos/tabelas_conversao' },
  { tipo: 'tanques', titulo: 'Tanques', sessao: 'Operação', descricao: 'Gestão de tanques', icone: 'i-lucide-cylinder', ordem: 40, rota: '/estoques/tanques' },
  { tipo: 'estoque_por_tanque', titulo: 'Estoque por tanque', sessao: 'Operação', descricao: 'Saldo por tanque', icone: 'i-lucide-layers', ordem: 50, rota: '/estoques/por-tanque' },
  { tipo: 'estoque_produto', titulo: 'Estoque por produto', sessao: 'Operação', descricao: 'Saldo por produto', icone: 'i-lucide-droplets', ordem: 60, rota: '/estoques/geral' },
  { tipo: 'resultados', titulo: 'Resultados', sessao: 'Operação', descricao: 'Resultados operacionais', icone: 'i-lucide-chart-line', ordem: 70, rota: '/modulos/resultados' },
  { tipo: 'registro_preset', titulo: 'Registro de preset', sessao: 'Operação', descricao: 'Presets diários', icone: 'i-lucide-sliders-horizontal', ordem: 80, rota: '/modulos/registro_preset' },
  { tipo: 'gestao_bombeios', titulo: 'Gestão de bombeios', sessao: 'Operação', descricao: 'Bombeios e rateio', icone: 'i-lucide-waves', ordem: 90, rota: '/modulos/gestao_bombeios' },
  { tipo: 'calculadora_arqueacao', titulo: 'Calculadora de arqueação', sessao: 'Operação', descricao: 'Cálculo volumétrico', icone: 'i-lucide-calculator', ordem: 100, rota: '/modulos/calculadora_arqueacao' },
  { tipo: 'controle_aditivo', titulo: 'Controle de aditivo', sessao: 'Operação', descricao: 'Aditivos', icone: 'i-lucide-flask-round', ordem: 110, rota: '/modulos/controle_aditivo' },
  { tipo: 'alocacao', titulo: 'Alocação', sessao: 'Operação', descricao: 'Alocação de tanques', icone: 'i-lucide-map-pinned', ordem: 120, rota: '/modulos/alocacao' },

  // Estoques
  { tipo: 'estoque_geral', titulo: 'Estoque geral', sessao: 'Estoques', descricao: 'Visão geral de estoque', icone: 'i-lucide-boxes', ordem: 10, rota: '/estoques/geral' },
  { tipo: 'compacto_final', titulo: 'Compacto final', sessao: 'Estoques', descricao: 'Em breve', icone: 'i-lucide-file-stack', ordem: 20, rota: '/modulos/compacto_final', emBreve: true },
  { tipo: 'transferencias', titulo: 'Transferências', sessao: 'Estoques', descricao: 'Transferências entre pontos', icone: 'i-lucide-arrow-left-right', ordem: 30, rota: '/estoques/transferencias' },
  { tipo: 'controle_descargas', titulo: 'Controle de descargas', sessao: 'Estoques', descricao: 'Em breve', icone: 'i-lucide-download', ordem: 40, rota: '/modulos/controle_descargas', emBreve: true },
  { tipo: 'estoque_fiscal', titulo: 'Contábil × físico', sessao: 'Estoques', descricao: 'Em breve', icone: 'i-lucide-scale', ordem: 50, rota: '/modulos/estoque_fiscal', emBreve: true },
  { tipo: 'movimentacao_por_empresa', titulo: 'Movimentação por empresa', sessao: 'Estoques', descricao: 'Em breve', icone: 'i-lucide-building-2', ordem: 60, rota: '/modulos/movimentacao_por_empresa', emBreve: true },

  // Circuito
  { tipo: 'visao_geral_circuito', titulo: 'Visão geral', sessao: 'Circuito', descricao: 'Painel do circuito', icone: 'i-lucide-radar', ordem: 10, rota: '/modulos/visao_geral_circuito' },
  { tipo: 'criar_ordem', titulo: 'Criar ordem', sessao: 'Circuito', descricao: 'Nova ordem', icone: 'i-lucide-plus-circle', ordem: 20, rota: '/modulos/criar_ordem' },

  // Vendas
  { tipo: 'programacao', titulo: 'Programação', sessao: 'Vendas', descricao: 'Programação de carregamentos', icone: 'i-lucide-calendar-clock', ordem: 10, rota: '/modulos/programacao' },
  { tipo: 'movimentacoes', titulo: 'Relatório de saídas', sessao: 'Vendas', descricao: 'Saídas / vendas', icone: 'i-lucide-file-bar-chart', ordem: 20, rota: '/modulos/movimentacoes' },

  // Frota
  { tipo: 'veiculos', titulo: 'Veículos', sessao: 'Gestão de Frota', descricao: 'Veículos e conjuntos', icone: 'i-lucide-truck', ordem: 10, rota: '/frota/veiculos' },
  { tipo: 'transportadoras', titulo: 'Transportadoras', sessao: 'Gestão de Frota', descricao: 'Cadastro de transportadoras', icone: 'i-lucide-building', ordem: 20, rota: '/frota/transportadoras' },
  { tipo: 'motoristas', titulo: 'Motoristas', sessao: 'Gestão de Frota', descricao: 'Cadastro de motoristas', icone: 'i-lucide-id-card', ordem: 30, rota: '/frota/motoristas' },
  { tipo: 'documentacao', titulo: 'Documentação', sessao: 'Gestão de Frota', descricao: 'Controle de documentos', icone: 'i-lucide-folder-open', ordem: 40, rota: '/frota/documentacao' },

  // Suprimentos
  { tipo: 'bombeios', titulo: 'Bombeios', sessao: 'Suprimentos', descricao: 'Em breve', icone: 'i-lucide-droplet', ordem: 10, rota: '/modulos/bombeios', emBreve: true },
  { tipo: 'tabela_precos_refinaria', titulo: 'Tabela de preços', sessao: 'Suprimentos', descricao: 'Preços refinaria', icone: 'i-lucide-badge-dollar-sign', ordem: 20, rota: '/modulos/tabela_precos_refinaria' },
  { tipo: 'ordem_bombeio', titulo: 'Ordem de bombeio', sessao: 'Suprimentos', descricao: 'Ordens de bombeio', icone: 'i-lucide-list-ordered', ordem: 30, rota: '/modulos/ordem_bombeio' },

  // Lab / Fin / Almox
  { tipo: 'temp_dens_media', titulo: 'Temp. / dens. média', sessao: 'Laboratório', descricao: 'Médias de temperatura e densidade', icone: 'i-lucide-thermometer', ordem: 10, rota: '/laboratorio/temp-densidade' },
  { tipo: 'analise_conformidade', titulo: 'Análise de conformidade', sessao: 'Laboratório', descricao: 'Em breve', icone: 'i-lucide-badge-check', ordem: 20, rota: '/modulos/analise_conformidade', emBreve: true },
  { tipo: 'conta_corrente_refinarias', titulo: 'Conta-corrente refinarias', sessao: 'Financeiro', descricao: 'Em breve — stub no legado', icone: 'i-lucide-landmark', ordem: 10, rota: '/modulos/conta_corrente_refinarias', emBreve: true },
  { tipo: 'frascos_amostra', titulo: 'Frascos de amostra', sessao: 'Almoxarifado', descricao: 'Controle de frascos', icone: 'i-lucide-test-tube', ordem: 10, rota: '/modulos/frascos_amostra' },

  // Contratos (placeholders)
  { tipo: 'contratos_etanol', titulo: 'Contratos etanol', sessao: 'Gestão de contratos', descricao: 'Em breve', icone: 'i-lucide-file-text', ordem: 10, rota: '/modulos/contratos_etanol', emBreve: true },
  { tipo: 'contratos_particulares', titulo: 'Contratos particulares', sessao: 'Gestão de contratos', descricao: 'Em breve', icone: 'i-lucide-file-text', ordem: 20, rota: '/modulos/contratos_particulares', emBreve: true },
  { tipo: 'contratos_refinarias', titulo: 'Contratos refinarias', sessao: 'Gestão de contratos', descricao: 'Em breve', icone: 'i-lucide-file-text', ordem: 30, rota: '/modulos/contratos_refinarias', emBreve: true },

  // Relatórios / Suporte
  { tipo: 'downloads', titulo: 'Downloads', sessao: 'Relatórios', descricao: 'Arquivos e tabelas', icone: 'i-lucide-download', ordem: 10, rota: '/relatorios/downloads' },
  { tipo: 'suporte', titulo: 'Central de suporte', sessao: 'Suporte', descricao: 'Ajuda e solicitações', icone: 'i-lucide-message-circle', ordem: 10, rota: '/suporte' },
  { tipo: 'fila_solicitacoes', titulo: 'Fila de solicitações', sessao: 'Suporte', descricao: 'Fila de ajuda', icone: 'i-lucide-inbox', ordem: 20, rota: '/suporte/fila' }
]

export function sessaoPorSlug(slug: string) {
  return SESSOES_MENU.find(s => s.slug === slug)
}

export function slugDaSessao(label: string) {
  const found = SESSOES_MENU.find(s => s.label.toLowerCase() === label.toLowerCase())
  return found?.slug
}

export function catalogoPorTipo(tipo: string) {
  return CARDS_CATALOGO.find(c => c.tipo === tipo)
}

export function rotaDoCard(tipo: string) {
  return catalogoPorTipo(tipo)?.rota ?? `/modulos/${tipo}`
}
