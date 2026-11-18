export interface SessaoMenu {
  slug: string
  label: string
  icon: string
  emBreve?: boolean
  /** Sessão visível e acessível somente para nível 3 (admin). */
  somenteAdmin?: boolean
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
  { slug: 'juridico', label: 'Jurídico', icon: 'i-lucide-scale' },
  { slug: 'contratos', label: 'Gestão de contratos', icon: 'i-lucide-file-signature' },
  { slug: 'rh', label: 'Recursos Humanos', icon: 'i-lucide-users-round' },
  { slug: 'almoxarifado', label: 'Almoxarifado', icon: 'i-lucide-warehouse' },
  { slug: 'manutencao', label: 'Manutenção e ativos', icon: 'i-lucide-wrench' },
  { slug: 'compliance', label: 'Segurança & Compliance', icon: 'i-lucide-shield-alert' },
  { slug: 'relatorios', label: 'Relatórios', icon: 'i-lucide-bar-chart-3' },
  { slug: 'configuracoes', label: 'Configurações', icon: 'i-lucide-settings', somenteAdmin: true },
  { slug: 'suporte', label: 'Suporte', icon: 'i-lucide-life-buoy' }
]

/** Catálogo local (fonte de rotas/ícones). Seed do DB alinha por `tipo`. */
export const CARDS_CATALOGO: CardCatalogo[] = [
  // Configurações
  { tipo: 'auditoria', titulo: 'Auditoria', sessao: 'Configurações', descricao: 'Histórico de ações dos usuários', icone: 'i-lucide-scan-eye', ordem: 40, rota: '/configuracoes/auditoria' },
  { tipo: 'usuarios', titulo: 'Usuários', sessao: 'Configurações', descricao: 'Gestão de usuários', icone: 'i-lucide-users', ordem: 10, rota: '/configuracoes/usuarios' },
  { tipo: 'controle_acesso', titulo: 'Controle de acesso', sessao: 'Configurações', descricao: 'Permissões por módulo', icone: 'i-lucide-shield', ordem: 20, rota: '/configuracoes/controle-acesso' },
  { tipo: 'cadastros_base', titulo: 'Cadastros', sessao: 'Configurações', descricao: 'Empresas, terminais e produtos', icone: 'i-lucide-library', ordem: 30, rota: '/configuracoes/cadastros' },

  // Operação
  { tipo: 'ordens_analise', titulo: 'Ordens / Análises', sessao: 'Operação', descricao: 'Certificados / análises', icone: 'i-lucide-clipboard-list', ordem: 10, rota: '/operacao/certificados' },
  { tipo: 'historico_cacl', titulo: 'Histórico CACL', sessao: 'Operação', descricao: 'Histórico de CACLs', icone: 'i-lucide-history', ordem: 20, rota: '/operacao/cacl' },
  { tipo: 'variacao_noturna', titulo: 'Variação noturna', sessao: 'Operação', descricao: 'Leituras e comportamento dos tanques durante a noite', icone: 'i-lucide-moon', ordem: 25, rota: '/operacao/variacao-noturna' },
  { tipo: 'tabelas_conversao', titulo: 'Tabelas de conversão', sessao: 'Operação', descricao: 'TCV / TCD', icone: 'i-lucide-table', ordem: 30, rota: '/relatorios/downloads' },
  { tipo: 'tanques', titulo: 'Tanques', sessao: 'Operação', descricao: 'Gestão de tanques', icone: 'i-lucide-cylinder', ordem: 40, rota: '/estoques/tanques' },
  { tipo: 'tabelas_arqueacao', titulo: 'Tabelas de arqueação', sessao: 'Operação', descricao: 'Curvas oficiais dos tanques', icone: 'i-lucide-ruler', ordem: 45, rota: '/estoques/arqueacao' },
  { tipo: 'estoque_por_tanque', titulo: 'Estoque por tanque', sessao: 'Operação', descricao: 'Saldo por tanque', icone: 'i-lucide-layers', ordem: 50, rota: '/estoques/por-tanque' },
  { tipo: 'estoque_produto', titulo: 'Estoque por produto', sessao: 'Operação', descricao: 'Saldo por produto', icone: 'i-lucide-droplets', ordem: 60, rota: '/estoques/geral' },
  { tipo: 'resultados', titulo: 'Sobras e perdas', sessao: 'Operação', descricao: 'Indicadores e relatórios operacionais', icone: 'i-lucide-chart-no-axes-combined', ordem: 70, rota: '/relatorios/sobras-perdas' },
  { tipo: 'registro_preset', titulo: 'Registro de preset', sessao: 'Operação', descricao: 'Presets diários', icone: 'i-lucide-sliders-horizontal', ordem: 80, rota: '/operacao/presets' },
  { tipo: 'gestao_bombeios', titulo: 'Gestão de bombeios', sessao: 'Operação', descricao: 'Bombeios e rateio', icone: 'i-lucide-waves', ordem: 90, rota: '/operacao/bombeios' },
  { tipo: 'calculadora_arqueacao', titulo: 'Calculadora de arqueação', sessao: 'Operação', descricao: 'Cálculo volumétrico', icone: 'i-lucide-calculator', ordem: 100, rota: '/operacao/calculadora' },
  { tipo: 'controle_aditivo', titulo: 'Controle de aditivo', sessao: 'Operação', descricao: 'Aditivos', icone: 'i-lucide-flask-round', ordem: 110, rota: '/operacao/aditivo' },
  { tipo: 'alocacao', titulo: 'Alocação', sessao: 'Operação', descricao: 'Alocação de tanques', icone: 'i-lucide-map-pinned', ordem: 120, rota: '/operacao/alocacao' },

  // Estoques
  { tipo: 'tanques_ao_vivo', titulo: 'Tanques ao vivo', sessao: 'Estoques', descricao: 'Medições automáticas e histórico dos tanques', icone: 'i-lucide-radio', ordem: 15, rota: '/estoques/tanques-ao-vivo' },
  { tipo: 'estoque_geral', titulo: 'Estoque geral', sessao: 'Estoques', descricao: 'Visão geral de estoque', icone: 'i-lucide-boxes', ordem: 10, rota: '/estoques/geral' },
  { tipo: 'compacto_final', titulo: 'Compacto final', sessao: 'Estoques', descricao: 'Fechamento diário', icone: 'i-lucide-file-stack', ordem: 20, rota: '/estoques/compacto' },
  { tipo: 'transferencias', titulo: 'Transferências', sessao: 'Estoques', descricao: 'Transferências entre pontos', icone: 'i-lucide-arrow-left-right', ordem: 30, rota: '/estoques/transferencias' },
  { tipo: 'controle_descargas', titulo: 'Controle de descargas', sessao: 'Estoques', descricao: 'Entradas / descargas', icone: 'i-lucide-download', ordem: 40, rota: '/estoques/descargas' },
  { tipo: 'estoque_fiscal', titulo: 'Contábil × físico', sessao: 'Estoques', descricao: 'Razão contábil', icone: 'i-lucide-scale', ordem: 50, rota: '/estoques/contabil-fisico' },
  { tipo: 'movimentacao_por_empresa', titulo: 'Movimentação por empresa', sessao: 'Estoques', descricao: 'Razão por empresa', icone: 'i-lucide-building-2', ordem: 60, rota: '/estoques/por-empresa' },

  // Circuito
  { tipo: 'visao_geral_circuito', titulo: 'Visão geral', sessao: 'Circuito', descricao: 'Painel do circuito', icone: 'i-lucide-layout-grid', ordem: 10, rota: '/circuito/visao-geral' },
  { tipo: 'radar_circuito', titulo: 'Radar', sessao: 'Circuito', descricao: 'Acompanhamento por estágio', icone: 'i-lucide-radar', ordem: 15, rota: '/circuito/radar' },
  { tipo: 'criar_ordem', titulo: 'Criar ordem', sessao: 'Circuito', descricao: 'Nova ordem', icone: 'i-lucide-plus-circle', ordem: 20, rota: '/circuito/criar-ordem' },

  // Vendas
  { tipo: 'clientes', titulo: 'Clientes', sessao: 'Vendas', descricao: 'Busca por código ERP, nome e CPF/CNPJ', icone: 'i-lucide-contact-round', ordem: 3, rota: '/vendas/clientes' },
  { tipo: 'programacao', titulo: 'Programação', sessao: 'Vendas', descricao: 'Programação de carregamentos', icone: 'i-lucide-calendar-clock', ordem: 10, rota: '/vendas/programacao' },
  { tipo: 'movimentacoes', titulo: 'Relatório de saídas', sessao: 'Vendas', descricao: 'Saídas / vendas', icone: 'i-lucide-file-bar-chart', ordem: 20, rota: '/vendas/saidas' },

  // Frota
  { tipo: 'veiculos', titulo: 'Veículos', sessao: 'Gestão de Frota', descricao: 'Veículos e conjuntos', icone: 'i-lucide-truck', ordem: 10, rota: '/frota/veiculos' },
  { tipo: 'transportadoras', titulo: 'Transportadoras', sessao: 'Gestão de Frota', descricao: 'Cadastro de transportadoras', icone: 'i-lucide-building', ordem: 20, rota: '/frota/transportadoras' },
  { tipo: 'motoristas', titulo: 'Motoristas', sessao: 'Gestão de Frota', descricao: 'Cadastro de motoristas', icone: 'i-lucide-id-card', ordem: 30, rota: '/frota/motoristas' },
  { tipo: 'documentacao', titulo: 'Documentação', sessao: 'Gestão de Frota', descricao: 'Controle de documentos', icone: 'i-lucide-folder-open', ordem: 40, rota: '/frota/documentacao' },

  // Suprimentos
  { tipo: 'bombeios', titulo: 'Bombeios', sessao: 'Suprimentos', descricao: 'Gestão de bombeios', icone: 'i-lucide-droplet', ordem: 10, rota: '/operacao/bombeios' },
  { tipo: 'tabela_precos_refinaria', titulo: 'Tabela de preços', sessao: 'Suprimentos', descricao: 'Preços refinaria', icone: 'i-lucide-badge-dollar-sign', ordem: 20, rota: '/suprimentos/precos' },
  { tipo: 'ordem_bombeio', titulo: 'Ordem de bombeio', sessao: 'Suprimentos', descricao: 'Ordens de bombeio', icone: 'i-lucide-list-ordered', ordem: 30, rota: '/operacao/bombeios' },

  // Lab / Fin / Almox
  { tipo: 'temp_dens_media', titulo: 'Temp. / dens. média', sessao: 'Laboratório', descricao: 'Médias de temperatura e densidade', icone: 'i-lucide-thermometer', ordem: 10, rota: '/laboratorio/temp-densidade' },
  { tipo: 'calculadora_correcao', titulo: 'Calculadora de Correção', sessao: 'Laboratório', descricao: 'Consulta rápida de densidade e FCV a 20 °C', icone: 'i-lucide-calculator', ordem: 15, rota: '/laboratorio/calculadora-correcao' },
  { tipo: 'analise_conformidade', titulo: 'Análise de conformidade', sessao: 'Laboratório', descricao: 'Conformidade de amostras', icone: 'i-lucide-badge-check', ordem: 20, rota: '/laboratorio/conformidade' },
  { tipo: 'conta_corrente_refinarias', titulo: 'Conta-corrente refinarias', sessao: 'Financeiro', descricao: 'Lançamentos e saldo', icone: 'i-lucide-landmark', ordem: 10, rota: '/financeiro/conta-corrente' },
  { tipo: 'frascos_amostra', titulo: 'Frascos de amostra', sessao: 'Almoxarifado', descricao: 'Controle de frascos', icone: 'i-lucide-test-tube', ordem: 10, rota: '/almoxarifado/frascos' },

  // Contratos
  { tipo: 'contratos_etanol', titulo: 'Contratos etanol', sessao: 'Gestão de contratos', descricao: 'Contratos de etanol', icone: 'i-lucide-file-text', ordem: 10, rota: '/contratos/etanol' },
  { tipo: 'contratos_particulares', titulo: 'Contratos particulares', sessao: 'Gestão de contratos', descricao: 'Contratos particulares', icone: 'i-lucide-file-text', ordem: 20, rota: '/contratos/particulares' },
  { tipo: 'contratos_refinarias', titulo: 'Contratos refinarias', sessao: 'Gestão de contratos', descricao: 'Contratos com refinarias', icone: 'i-lucide-file-text', ordem: 30, rota: '/contratos/refinarias' },

  // Jurídico
  { tipo: 'processos_juridicos', titulo: 'Processos', sessao: 'Jurídico', descricao: 'Processos e prazos', icone: 'i-lucide-gavel', ordem: 10, rota: '/juridico/processos' },
  { tipo: 'docs_juridicos', titulo: 'Documentos jurídicos', sessao: 'Jurídico', descricao: 'Licenças e pareceres', icone: 'i-lucide-file-badge', ordem: 20, rota: '/juridico/documentos' },

  // RH
  { tipo: 'colaboradores', titulo: 'Colaboradores', sessao: 'Recursos Humanos', descricao: 'Cadastro de pessoas', icone: 'i-lucide-users', ordem: 10, rota: '/rh/colaboradores' },
  { tipo: 'treinamentos_rh', titulo: 'Treinamentos', sessao: 'Recursos Humanos', descricao: 'NRs e validade', icone: 'i-lucide-graduation-cap', ordem: 20, rota: '/rh/treinamentos' },

  // Manutenção
  { tipo: 'ativos', titulo: 'Ativos', sessao: 'Manutenção e ativos', descricao: 'Cadastro de equipamentos', icone: 'i-lucide-cog', ordem: 10, rota: '/manutencao/ativos' },
  { tipo: 'os_manutencao', titulo: 'Ordens de serviço', sessao: 'Manutenção e ativos', descricao: 'OS de manutenção', icone: 'i-lucide-clipboard-check', ordem: 20, rota: '/manutencao/ordens' },

  // Compliance
  { tipo: 'checklists_compliance', titulo: 'Checklists', sessao: 'Segurança & Compliance', descricao: 'Inspeções e portarias', icone: 'i-lucide-list-checks', ordem: 10, rota: '/compliance/checklists' },
  { tipo: 'nao_conformidades', titulo: 'Não conformidades', sessao: 'Segurança & Compliance', descricao: 'Tratamento de NCs', icone: 'i-lucide-triangle-alert', ordem: 20, rota: '/compliance/nao-conformidades' },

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

/** Sessão restrita a admin, identificada pelo label usado nos cards. */
export function sessaoSomenteAdmin(label: string) {
  const found = SESSOES_MENU.find(s => s.label.toLowerCase() === label.toLowerCase())
  return !!found?.somenteAdmin
}

export function catalogoPorTipo(tipo: string) {
  return CARDS_CATALOGO.find(c => c.tipo === tipo)
}

export function rotaDoCard(tipo: string) {
  return catalogoPorTipo(tipo)?.rota ?? `/modulos/${tipo}`
}
