-- Amplia seed de cards e libera escrita de ACL para admin

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo) values
  ('usuarios', 'Usuários', 'Configurações', 'Gestão de usuários', 'i-lucide-users', 10, true),
  ('controle_acesso', 'Controle de acesso', 'Configurações', 'Permissões por módulo', 'i-lucide-shield', 20, true),
  ('ordens_analise', 'Ordens / Análises', 'Operação', 'Ordens de análise', 'i-lucide-clipboard-list', 10, true),
  ('historico_cacl', 'Histórico CACL', 'Operação', 'Histórico de CACLs', 'i-lucide-history', 20, true),
  ('tabelas_conversao', 'Tabelas de conversão', 'Operação', 'TCV / TCD', 'i-lucide-table', 30, true),
  ('tanques', 'Tanques', 'Operação', 'Gestão de tanques', 'i-lucide-cylinder', 40, true),
  ('estoque_por_tanque', 'Estoque por tanque', 'Operação', 'Saldo por tanque', 'i-lucide-layers', 50, true),
  ('estoque_produto', 'Estoque por produto', 'Operação', 'Saldo por produto', 'i-lucide-droplets', 60, true),
  ('resultados', 'Resultados', 'Operação', 'Resultados operacionais', 'i-lucide-chart-line', 70, true),
  ('registro_preset', 'Registro de preset', 'Operação', 'Presets diários', 'i-lucide-sliders-horizontal', 80, true),
  ('gestao_bombeios', 'Gestão de bombeios', 'Operação', 'Bombeios e rateio', 'i-lucide-waves', 90, true),
  ('calculadora_arqueacao', 'Calculadora de arqueação', 'Operação', 'Cálculo volumétrico', 'i-lucide-calculator', 100, true),
  ('controle_aditivo', 'Controle de aditivo', 'Operação', 'Aditivos', 'i-lucide-flask-round', 110, true),
  ('alocacao', 'Alocação', 'Operação', 'Alocação de tanques', 'i-lucide-map-pinned', 120, true),
  ('estoque_geral', 'Estoque geral', 'Estoques', 'Visão geral de estoque', 'i-lucide-boxes', 10, true),
  ('compacto_final', 'Compacto final', 'Estoques', 'Compacto do dia', 'i-lucide-file-stack', 20, true),
  ('transferencias', 'Transferências', 'Estoques', 'Transferências entre pontos', 'i-lucide-arrow-left-right', 30, true),
  ('controle_descargas', 'Controle de descargas', 'Estoques', 'Descargas', 'i-lucide-download', 40, true),
  ('estoque_fiscal', 'Contábil × físico', 'Estoques', 'Conciliação fiscal', 'i-lucide-scale', 50, true),
  ('movimentacao_por_empresa', 'Movimentação por empresa', 'Estoques', 'Movimentações', 'i-lucide-building-2', 60, true),
  ('visao_geral_circuito', 'Visão geral', 'Circuito', 'Painel do circuito', 'i-lucide-radar', 10, true),
  ('criar_ordem', 'Criar ordem', 'Circuito', 'Nova ordem', 'i-lucide-plus-circle', 20, true),
  ('programacao', 'Programação', 'Vendas', 'Programação de carregamentos', 'i-lucide-calendar-clock', 10, true),
  ('movimentacoes', 'Relatório de saídas', 'Vendas', 'Saídas / vendas', 'i-lucide-file-bar-chart', 20, true),
  ('veiculos', 'Veículos', 'Gestão de Frota', 'Veículos e conjuntos', 'i-lucide-truck', 10, true),
  ('transportadoras', 'Transportadoras', 'Gestão de Frota', 'Cadastro de transportadoras', 'i-lucide-building', 20, true),
  ('motoristas', 'Motoristas', 'Gestão de Frota', 'Cadastro de motoristas', 'i-lucide-id-card', 30, true),
  ('documentacao', 'Documentação', 'Gestão de Frota', 'Controle de documentos', 'i-lucide-folder-open', 40, true),
  ('bombeios', 'Bombeios', 'Suprimentos', 'Gestão de bombeios', 'i-lucide-droplet', 10, true),
  ('tabela_precos_refinaria', 'Tabela de preços', 'Suprimentos', 'Preços refinaria', 'i-lucide-badge-dollar-sign', 20, true),
  ('ordem_bombeio', 'Ordem de bombeio', 'Suprimentos', 'Ordens de bombeio', 'i-lucide-list-ordered', 30, true),
  ('temp_dens_media', 'Temp. / dens. média', 'Laboratório', 'Médias de temperatura e densidade', 'i-lucide-thermometer', 10, true),
  ('analise_conformidade', 'Análise de conformidade', 'Laboratório', 'Conformidade de amostras', 'i-lucide-badge-check', 20, true),
  ('conta_corrente_refinarias', 'Conta-corrente refinarias', 'Financeiro', 'Conta-corrente', 'i-lucide-landmark', 10, true),
  ('frascos_amostra', 'Frascos de amostra', 'Almoxarifado', 'Controle de frascos', 'i-lucide-test-tube', 10, true),
  ('contratos_etanol', 'Contratos etanol', 'Gestão de contratos', 'Contratos de etanol', 'i-lucide-file-text', 10, true),
  ('contratos_particulares', 'Contratos particulares', 'Gestão de contratos', 'Contratos particulares', 'i-lucide-file-text', 20, true),
  ('contratos_refinarias', 'Contratos refinarias', 'Gestão de contratos', 'Contratos com refinarias', 'i-lucide-file-text', 30, true),
  ('downloads', 'Downloads', 'Relatórios', 'Arquivos e tabelas', 'i-lucide-download', 10, true),
  ('suporte', 'Central de suporte', 'Suporte', 'Ajuda e solicitações', 'i-lucide-message-circle', 10, true),
  ('fila_solicitacoes', 'Fila de solicitações', 'Suporte', 'Fila de ajuda', 'i-lucide-inbox', 20, true)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;

-- remove card legado "perfil" do menu (perfil fica no avatar)
delete from public.cards where tipo = 'perfil';

-- Admin gerencia permissões
drop policy if exists "permissoes_admin_write" on public.permissoes;
create policy "permissoes_admin_write"
  on public.permissoes for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- Admin atualiza qualquer perfil
drop policy if exists "usuarios_admin_update" on public.usuarios;
create policy "usuarios_admin_update"
  on public.usuarios for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());


-- Admin lê todos os cards (ativos ou não) — política adicional
drop policy if exists "cards_select_admin_all" on public.cards;
create policy "cards_select_admin_all"
  on public.cards for select to authenticated
  using (public.is_admin());
