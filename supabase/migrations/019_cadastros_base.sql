-- Petrohub — Cadastros base pela aplicação
--
-- Empresas, terminais, filiais e produtos só existiam via SQL Editor: as três
-- primeiras nunca tiveram policy de escrita e produtos tinha a policy, mas
-- nenhuma tela. Isso travava o onboarding de um terminal novo.
--
-- Exclusão continua indisponível de propósito. As FKs usam `on delete set null`,
-- então apagar um terminal zeraria silenciosamente o vínculo de usuários,
-- tanques e lançamentos — e, com a migration 018, linha sem terminal fica
-- visível para todo mundo (`escopo_terminal(null)` é verdadeiro). Em vez disso,
-- o cadastro é desativado.

-- ---------------------------------------------------------------------------
-- 1. Status nos catálogos base (produtos já tinha `ativo`)
-- ---------------------------------------------------------------------------

alter table public.empresas add column if not exists ativo boolean not null default true;
alter table public.terminais add column if not exists ativo boolean not null default true;
alter table public.filiais add column if not exists ativo boolean not null default true;

-- ---------------------------------------------------------------------------
-- 2. Escrita restrita a administradores
--
-- A leitura segue aberta a qualquer autenticado (policies da migration 001):
-- quem consulta um registro antigo precisa enxergar o nome do terminal mesmo
-- depois de ele ser desativado.
-- ---------------------------------------------------------------------------

drop policy if exists "empresas_admin_insert" on public.empresas;
create policy "empresas_admin_insert"
  on public.empresas for insert to authenticated
  with check (public.is_admin());

drop policy if exists "empresas_admin_update" on public.empresas;
create policy "empresas_admin_update"
  on public.empresas for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "terminais_admin_insert" on public.terminais;
create policy "terminais_admin_insert"
  on public.terminais for insert to authenticated
  with check (public.is_admin());

drop policy if exists "terminais_admin_update" on public.terminais;
create policy "terminais_admin_update"
  on public.terminais for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "filiais_admin_insert" on public.filiais;
create policy "filiais_admin_insert"
  on public.filiais for insert to authenticated
  with check (public.is_admin());

drop policy if exists "filiais_admin_update" on public.filiais;
create policy "filiais_admin_update"
  on public.filiais for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- 3. Card da tela nova (sessão Configurações, já restrita a admin)
-- ---------------------------------------------------------------------------

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo) values
  ('cadastros_base', 'Cadastros', 'Configurações', 'Empresas, terminais, filiais e produtos', 'i-lucide-library', 30, true)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;
