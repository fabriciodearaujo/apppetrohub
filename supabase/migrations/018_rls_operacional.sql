-- Petrohub — RLS das tabelas operacionais
--
-- Até aqui as 28 tabelas de operação usavam
--   for all to authenticated using (true) with check (true)
-- ou seja, qualquer usuário autenticado podia inserir, alterar e apagar
-- qualquer linha de qualquer terminal, independentemente dos cards liberados.
--
-- Modelo novo:
--   SELECT  -> usuario_ativo() e escopo de terminal
--   ESCRITA -> usuario_ativo(), card liberado para a tabela e escopo de terminal
--
-- O mapeamento card -> tabela fica em dados (public.card_tabela) para poder
-- ser ajustado sem reescrever policy.

-- ---------------------------------------------------------------------------
-- Bloco 1 — Cards que existiam apenas no catálogo do frontend
-- ---------------------------------------------------------------------------

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo) values
  ('radar_circuito', 'Radar', 'Circuito', 'Acompanhamento por estágio', 'i-lucide-radar', 15, true),
  ('processos_juridicos', 'Processos', 'Jurídico', 'Processos e prazos', 'i-lucide-gavel', 10, true),
  ('docs_juridicos', 'Documentos jurídicos', 'Jurídico', 'Licenças e pareceres', 'i-lucide-file-badge', 20, true),
  ('colaboradores', 'Colaboradores', 'Recursos Humanos', 'Cadastro de pessoas', 'i-lucide-users', 10, true),
  ('treinamentos_rh', 'Treinamentos', 'Recursos Humanos', 'NRs e validade', 'i-lucide-graduation-cap', 20, true),
  ('ativos', 'Ativos', 'Manutenção e ativos', 'Cadastro de equipamentos', 'i-lucide-cog', 10, true),
  ('os_manutencao', 'Ordens de serviço', 'Manutenção e ativos', 'OS de manutenção', 'i-lucide-clipboard-check', 20, true),
  ('checklists_compliance', 'Checklists', 'Segurança & Compliance', 'Inspeções e portarias', 'i-lucide-list-checks', 10, true),
  ('nao_conformidades', 'Não conformidades', 'Segurança & Compliance', 'Tratamento de NCs', 'i-lucide-triangle-alert', 20, true)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;

-- ---------------------------------------------------------------------------
-- Bloco 2 — Funções de autorização e mapa card -> tabela
-- ---------------------------------------------------------------------------

-- Neutraliza no banco o token de quem foi bloqueado ou inativado.
create or replace function public.usuario_ativo()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.usuarios
    where id = auth.uid() and status = 'ativo'
  );
$$;

create or replace function public.current_user_terminal()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select terminal_id from public.usuarios where id = auth.uid();
$$;

-- Usuário sem terminal definido enxerga todos os terminais; linha sem terminal
-- é visível a todos (dado corporativo, não territorial).
create or replace function public.escopo_terminal(p_terminal_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_admin()
    or p_terminal_id is null
    or public.current_user_terminal() is null
    or p_terminal_id = public.current_user_terminal();
$$;

create table if not exists public.card_tabela (
  card_tipo text not null references public.cards (tipo) on delete cascade,
  tabela text not null,
  primary key (card_tipo, tabela)
);

create index if not exists card_tabela_tabela_idx on public.card_tabela (tabela);

alter table public.card_tabela enable row level security;

drop policy if exists "card_tabela_select" on public.card_tabela;
create policy "card_tabela_select"
  on public.card_tabela for select to authenticated using (true);

drop policy if exists "card_tabela_admin_write" on public.card_tabela;
create policy "card_tabela_admin_write"
  on public.card_tabela for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

insert into public.card_tabela (card_tipo, tabela) values
  -- Frota
  ('transportadoras', 'transportadoras'),
  ('veiculos', 'veiculos'),
  ('veiculos', 'conjuntos'),
  ('documentacao', 'veiculos'),
  ('motoristas', 'motoristas'),

  -- Estoques
  ('tanques', 'tanques'),
  ('tanques', 'movimentacoes_tanque'),
  ('estoque_por_tanque', 'tanques'),
  ('estoque_por_tanque', 'movimentacoes_tanque'),
  ('transferencias', 'ordens'),
  ('transferencias', 'movimentacoes'),
  ('transferencias', 'movimentacoes_tanque'),
  ('controle_descargas', 'ordens'),
  ('controle_descargas', 'movimentacoes'),
  ('controle_descargas', 'movimentacoes_tanque'),

  -- Operação
  ('registro_preset', 'presets'),
  ('registro_preset', 'preset_registro'),
  -- Bombeio e CACL fecham o movimento físico do tanque na mesma tela.
  ('gestao_bombeios', 'bombeios'),
  ('gestao_bombeios', 'medicoes'),
  ('gestao_bombeios', 'movimentacoes_tanque'),
  ('bombeios', 'bombeios'),
  ('bombeios', 'medicoes'),
  ('bombeios', 'movimentacoes_tanque'),
  ('ordem_bombeio', 'bombeios'),
  ('ordem_bombeio', 'medicoes'),
  ('ordem_bombeio', 'movimentacoes_tanque'),
  ('historico_cacl', 'cacl'),
  ('historico_cacl', 'movimentacoes_tanque'),
  -- A tela de certificados atualiza a movimentação de origem da análise.
  ('ordens_analise', 'ordens_analises'),
  ('ordens_analise', 'movimentacoes'),
  ('controle_aditivo', 'movimentacoes'),

  -- Circuito e vendas
  ('criar_ordem', 'ordens'),
  ('criar_ordem', 'movimentacoes'),
  ('criar_ordem', 'notas_fiscais'),
  ('visao_geral_circuito', 'ordens'),
  ('visao_geral_circuito', 'movimentacoes'),
  ('visao_geral_circuito', 'notas_fiscais'),
  ('radar_circuito', 'ordens'),
  ('radar_circuito', 'movimentacoes'),
  ('radar_circuito', 'notas_fiscais'),
  ('programacao', 'ordens'),
  ('programacao', 'movimentacoes'),
  ('programacao', 'notas_fiscais'),
  ('movimentacoes', 'ordens'),
  ('movimentacoes', 'movimentacoes'),
  ('movimentacoes', 'notas_fiscais'),

  -- Laboratório e almoxarifado
  ('temp_dens_media', 'temp_e_dens'),
  ('analise_conformidade', 'analises_conformidade'),
  -- A baixa de frascos é lançada como movimentação.
  ('frascos_amostra', 'movimentacoes'),

  -- Financeiro e contratos
  ('conta_corrente_refinarias', 'conta_corrente_lancamentos'),
  ('tabela_precos_refinaria', 'tabela_precos_refinaria'),
  ('contratos_etanol', 'contratos'),
  ('contratos_particulares', 'contratos'),
  ('contratos_refinarias', 'contratos'),

  -- Corporativo
  ('processos_juridicos', 'processos_juridicos'),
  ('docs_juridicos', 'docs_juridicos'),
  ('colaboradores', 'colaboradores'),
  ('treinamentos_rh', 'treinamentos_rh'),
  ('ativos', 'ativos'),
  ('os_manutencao', 'os_manutencao'),
  ('checklists_compliance', 'checklists_compliance'),
  ('nao_conformidades', 'nao_conformidades')
on conflict (card_tipo, tabela) do nothing;

create or replace function public.pode_escrever_tabela(p_tabela text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_admin()
    or exists (
      select 1
      from public.permissoes p
      join public.cards c on c.id = p.id_sessao
      join public.card_tabela ct on ct.card_tipo = c.tipo
      where p.id_usuario = auth.uid()
        and p.permitido
        and ct.tabela = p_tabela
    );
$$;

grant execute on function public.usuario_ativo() to authenticated;
grant execute on function public.current_user_terminal() to authenticated;
grant execute on function public.escopo_terminal(uuid) to authenticated;
grant execute on function public.pode_escrever_tabela(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Limpeza: remove as policies antigas (e as desta migration, se reexecutada)
-- das 28 tabelas operacionais, para que os blocos abaixo sejam a única fonte
-- de verdade.
-- ---------------------------------------------------------------------------

do $$
declare
  alvo text;
  politica text;
begin
  foreach alvo in array array[
    'transportadoras', 'veiculos', 'motoristas', 'conjuntos',
    'tanques', 'movimentacoes_tanque', 'ordens', 'movimentacoes',
    'notas_fiscais', 'cacl', 'ordens_analises', 'bombeios', 'medicoes',
    'presets', 'preset_registro', 'temp_e_dens', 'contratos',
    'tabela_precos_refinaria', 'conta_corrente_lancamentos',
    'analises_conformidade', 'processos_juridicos', 'docs_juridicos',
    'colaboradores', 'treinamentos_rh', 'ativos', 'os_manutencao',
    'checklists_compliance', 'nao_conformidades'
  ]
  loop
    for politica in
      select policyname from pg_policies
      where schemaname = 'public' and tablename = alvo
    loop
      execute format('drop policy if exists %I on public.%I', politica, alvo);
    end loop;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bloco 3 — Frota: sem coluna de terminal, portanto só autorização por card
-- ---------------------------------------------------------------------------

create policy "transportadoras_select" on public.transportadoras
  for select to authenticated using (public.usuario_ativo());
create policy "transportadoras_write" on public.transportadoras
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('transportadoras'))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('transportadoras'));

create policy "veiculos_select" on public.veiculos
  for select to authenticated using (public.usuario_ativo());
create policy "veiculos_write" on public.veiculos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('veiculos'))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('veiculos'));

create policy "motoristas_select" on public.motoristas
  for select to authenticated using (public.usuario_ativo());
create policy "motoristas_write" on public.motoristas
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('motoristas'))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('motoristas'));

create policy "conjuntos_select" on public.conjuntos
  for select to authenticated using (public.usuario_ativo());
create policy "conjuntos_write" on public.conjuntos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('conjuntos'))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('conjuntos'));

-- ---------------------------------------------------------------------------
-- Bloco 4 — Tabelas com terminal_id próprio
-- ---------------------------------------------------------------------------

create policy "tanques_select" on public.tanques
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "tanques_write" on public.tanques
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('tanques') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('tanques') and public.escopo_terminal(terminal_id));

create policy "movimentacoes_tanque_select" on public.movimentacoes_tanque
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "movimentacoes_tanque_write" on public.movimentacoes_tanque
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('movimentacoes_tanque') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('movimentacoes_tanque') and public.escopo_terminal(terminal_id));

create policy "cacl_select" on public.cacl
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "cacl_write" on public.cacl
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('cacl') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('cacl') and public.escopo_terminal(terminal_id));

create policy "ordens_analises_select" on public.ordens_analises
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "ordens_analises_write" on public.ordens_analises
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('ordens_analises') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('ordens_analises') and public.escopo_terminal(terminal_id));

create policy "bombeios_select" on public.bombeios
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "bombeios_write" on public.bombeios
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('bombeios') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('bombeios') and public.escopo_terminal(terminal_id));

create policy "medicoes_select" on public.medicoes
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "medicoes_write" on public.medicoes
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('medicoes') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('medicoes') and public.escopo_terminal(terminal_id));

create policy "presets_select" on public.presets
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "presets_write" on public.presets
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('presets') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('presets') and public.escopo_terminal(terminal_id));

create policy "preset_registro_select" on public.preset_registro
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "preset_registro_write" on public.preset_registro
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('preset_registro') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('preset_registro') and public.escopo_terminal(terminal_id));

create policy "temp_e_dens_select" on public.temp_e_dens
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "temp_e_dens_write" on public.temp_e_dens
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('temp_e_dens') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('temp_e_dens') and public.escopo_terminal(terminal_id));

create policy "contratos_select" on public.contratos
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "contratos_write" on public.contratos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('contratos') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('contratos') and public.escopo_terminal(terminal_id));

create policy "tabela_precos_select" on public.tabela_precos_refinaria
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "tabela_precos_write" on public.tabela_precos_refinaria
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('tabela_precos_refinaria') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('tabela_precos_refinaria') and public.escopo_terminal(terminal_id));

create policy "conta_corrente_select" on public.conta_corrente_lancamentos
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "conta_corrente_write" on public.conta_corrente_lancamentos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('conta_corrente_lancamentos') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('conta_corrente_lancamentos') and public.escopo_terminal(terminal_id));

create policy "analises_conformidade_select" on public.analises_conformidade
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "analises_conformidade_write" on public.analises_conformidade
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('analises_conformidade') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('analises_conformidade') and public.escopo_terminal(terminal_id));

create policy "processos_juridicos_select" on public.processos_juridicos
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "processos_juridicos_write" on public.processos_juridicos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('processos_juridicos') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('processos_juridicos') and public.escopo_terminal(terminal_id));

create policy "colaboradores_select" on public.colaboradores
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "colaboradores_write" on public.colaboradores
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('colaboradores') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('colaboradores') and public.escopo_terminal(terminal_id));

create policy "ativos_select" on public.ativos
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "ativos_write" on public.ativos
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('ativos') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('ativos') and public.escopo_terminal(terminal_id));

create policy "checklists_compliance_select" on public.checklists_compliance
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "checklists_compliance_write" on public.checklists_compliance
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('checklists_compliance') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('checklists_compliance') and public.escopo_terminal(terminal_id));

create policy "nao_conformidades_select" on public.nao_conformidades
  for select to authenticated
  using (public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy "nao_conformidades_write" on public.nao_conformidades
  for all to authenticated
  using (public.usuario_ativo() and public.pode_escrever_tabela('nao_conformidades') and public.escopo_terminal(terminal_id))
  with check (public.usuario_ativo() and public.pode_escrever_tabela('nao_conformidades') and public.escopo_terminal(terminal_id));

-- ---------------------------------------------------------------------------
-- Bloco 5 — Pares origem/destino
-- Uma transferência interessa aos dois terminais envolvidos, então basta que
-- um dos lados caia no escopo do usuário.
-- ---------------------------------------------------------------------------

create policy "ordens_select" on public.ordens
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      public.escopo_terminal(terminal_id)
      or public.escopo_terminal(terminal_id_orig)
      or public.escopo_terminal(terminal_id_dest)
    )
  );
create policy "ordens_write" on public.ordens
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('ordens')
    and (
      public.escopo_terminal(terminal_id)
      or public.escopo_terminal(terminal_id_orig)
      or public.escopo_terminal(terminal_id_dest)
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('ordens')
    and (
      public.escopo_terminal(terminal_id)
      or public.escopo_terminal(terminal_id_orig)
      or public.escopo_terminal(terminal_id_dest)
    )
  );

create policy "movimentacoes_select" on public.movimentacoes
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      public.escopo_terminal(terminal_orig_id)
      or public.escopo_terminal(terminal_dest_id)
    )
  );
create policy "movimentacoes_write" on public.movimentacoes
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('movimentacoes')
    and (
      public.escopo_terminal(terminal_orig_id)
      or public.escopo_terminal(terminal_dest_id)
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('movimentacoes')
    and (
      public.escopo_terminal(terminal_orig_id)
      or public.escopo_terminal(terminal_dest_id)
    )
  );

-- ---------------------------------------------------------------------------
-- Bloco 6 — Escopo herdado da tabela pai (filhas sem terminal próprio)
-- ---------------------------------------------------------------------------

create policy "notas_fiscais_select" on public.notas_fiscais
  for select to authenticated
  using (
    public.usuario_ativo()
    and exists (
      select 1 from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.escopo_terminal(o.terminal_id)
          or public.escopo_terminal(o.terminal_id_orig)
          or public.escopo_terminal(o.terminal_id_dest)
        )
    )
  );
create policy "notas_fiscais_write" on public.notas_fiscais
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('notas_fiscais')
    and exists (
      select 1 from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.escopo_terminal(o.terminal_id)
          or public.escopo_terminal(o.terminal_id_orig)
          or public.escopo_terminal(o.terminal_id_dest)
        )
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('notas_fiscais')
    and exists (
      select 1 from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.escopo_terminal(o.terminal_id)
          or public.escopo_terminal(o.terminal_id_orig)
          or public.escopo_terminal(o.terminal_id_dest)
        )
    )
  );

-- Documento jurídico pode existir sem processo vinculado: nesse caso não há
-- terminal a herdar e a linha vale para todos.
create policy "docs_juridicos_select" on public.docs_juridicos
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      processo_id is null
      or exists (
        select 1 from public.processos_juridicos p
        where p.id = docs_juridicos.processo_id
          and public.escopo_terminal(p.terminal_id)
      )
    )
  );
create policy "docs_juridicos_write" on public.docs_juridicos
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('docs_juridicos')
    and (
      processo_id is null
      or exists (
        select 1 from public.processos_juridicos p
        where p.id = docs_juridicos.processo_id
          and public.escopo_terminal(p.terminal_id)
      )
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('docs_juridicos')
    and (
      processo_id is null
      or exists (
        select 1 from public.processos_juridicos p
        where p.id = docs_juridicos.processo_id
          and public.escopo_terminal(p.terminal_id)
      )
    )
  );

create policy "treinamentos_rh_select" on public.treinamentos_rh
  for select to authenticated
  using (
    public.usuario_ativo()
    and exists (
      select 1 from public.colaboradores c
      where c.id = treinamentos_rh.colaborador_id
        and public.escopo_terminal(c.terminal_id)
    )
  );
create policy "treinamentos_rh_write" on public.treinamentos_rh
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('treinamentos_rh')
    and exists (
      select 1 from public.colaboradores c
      where c.id = treinamentos_rh.colaborador_id
        and public.escopo_terminal(c.terminal_id)
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('treinamentos_rh')
    and exists (
      select 1 from public.colaboradores c
      where c.id = treinamentos_rh.colaborador_id
        and public.escopo_terminal(c.terminal_id)
    )
  );

-- OS sem ativo vinculado não tem terminal a herdar.
create policy "os_manutencao_select" on public.os_manutencao
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      ativo_id is null
      or exists (
        select 1 from public.ativos a
        where a.id = os_manutencao.ativo_id
          and public.escopo_terminal(a.terminal_id)
      )
    )
  );
create policy "os_manutencao_write" on public.os_manutencao
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('os_manutencao')
    and (
      ativo_id is null
      or exists (
        select 1 from public.ativos a
        where a.id = os_manutencao.ativo_id
          and public.escopo_terminal(a.terminal_id)
      )
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('os_manutencao')
    and (
      ativo_id is null
      or exists (
        select 1 from public.ativos a
        where a.id = os_manutencao.ativo_id
          and public.escopo_terminal(a.terminal_id)
      )
    )
  );
