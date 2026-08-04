-- Petrohub — Tabelas TCV/TCD (formato longo) + RPC lookup
-- Dados oficiais: supabase/seed_tcv_tcd.sql (gerado a partir das planilhas)

-- ---------------------------------------------------------------------------
-- TCV álcool: temp × dens 20 → FCV (densid_obs opcional / legado)
-- ---------------------------------------------------------------------------

create table if not exists public.tcv_alcool (
  id uuid primary key default gen_random_uuid(),
  temp_obs numeric not null,
  densid_obs numeric,
  fcv numeric not null,
  densid_vinte numeric not null,
  grau_alcol_gl numeric,
  unique (temp_obs, densid_vinte)
);

create index if not exists tcv_alcool_temp_idx on public.tcv_alcool (temp_obs);

-- ---------------------------------------------------------------------------
-- TCD gasolina/diesel: temp × dens obs → dens 20 (formato longo)
-- ---------------------------------------------------------------------------

create table if not exists public.tcd_petroleo (
  id uuid primary key default gen_random_uuid(),
  temperatura_obs numeric not null,
  densid_obs numeric not null,
  densid_vinte numeric not null,
  unique (temperatura_obs, densid_obs)
);

create index if not exists tcd_petroleo_temp_idx on public.tcd_petroleo (temperatura_obs);

-- ---------------------------------------------------------------------------
-- TCV gasolina/diesel: temp × dens 20 → FCV
-- ---------------------------------------------------------------------------

create table if not exists public.tcv_petroleo (
  id uuid primary key default gen_random_uuid(),
  temperatura_obs numeric not null,
  densid_vinte numeric not null,
  fcv numeric not null,
  unique (temperatura_obs, densid_vinte)
);

create index if not exists tcv_petroleo_temp_idx on public.tcv_petroleo (temperatura_obs);

-- ---------------------------------------------------------------------------
-- RPCs de lookup (nearest neighbor)
-- ---------------------------------------------------------------------------

drop function if exists public.lookup_tcv_alcool(numeric, numeric);

create or replace function public.lookup_tcv_alcool(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, densid_vinte numeric, grau_alcol_gl numeric, fonte text)
language sql
stable
security invoker
set search_path = public
as $$
  select t.fcv, t.densid_vinte, t.grau_alcol_gl, 'tabela'::text as fonte
  from public.tcv_alcool t
  order by abs(t.temp_obs - p_temp) + abs(t.densid_vinte - p_dens20) * 0.01
  limit 1;
$$;

create or replace function public.lookup_tcd_petroleo(
  p_temp numeric,
  p_dens numeric
)
returns table (densid_vinte numeric, fonte text)
language sql
stable
security invoker
set search_path = public
as $$
  select t.densid_vinte, 'tabela'::text as fonte
  from public.tcd_petroleo t
  order by abs(t.temperatura_obs - p_temp) + abs(t.densid_obs - p_dens) * 0.01
  limit 1;
$$;

create or replace function public.lookup_tcv_petroleo(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, fonte text)
language sql
stable
security invoker
set search_path = public
as $$
  select t.fcv, 'tabela'::text as fonte
  from public.tcv_petroleo t
  order by abs(t.temperatura_obs - p_temp) + abs(t.densid_vinte - p_dens20) * 0.01
  limit 1;
$$;

grant execute on function public.lookup_tcv_alcool(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcd_petroleo(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcv_petroleo(numeric, numeric) to authenticated;

alter table public.tcv_alcool enable row level security;
alter table public.tcd_petroleo enable row level security;
alter table public.tcv_petroleo enable row level security;

drop policy if exists "tcv_alcool_select" on public.tcv_alcool;
create policy "tcv_alcool_select" on public.tcv_alcool for select to authenticated using (true);

drop policy if exists "tcd_petroleo_select" on public.tcd_petroleo;
create policy "tcd_petroleo_select" on public.tcd_petroleo for select to authenticated using (true);

drop policy if exists "tcv_petroleo_select" on public.tcv_petroleo;
create policy "tcv_petroleo_select" on public.tcv_petroleo for select to authenticated using (true);

-- Admin pode manter tabelas
drop policy if exists "tcv_alcool_admin" on public.tcv_alcool;
create policy "tcv_alcool_admin" on public.tcv_alcool for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "tcd_petroleo_admin" on public.tcd_petroleo;
create policy "tcd_petroleo_admin" on public.tcd_petroleo for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "tcv_petroleo_admin" on public.tcv_petroleo;
create policy "tcv_petroleo_admin" on public.tcv_petroleo for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Card radar no menu
insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo) values
  ('radar_circuito', 'Radar', 'Circuito', 'Acompanhamento por estágio', 'i-lucide-radar', 15, true)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;
