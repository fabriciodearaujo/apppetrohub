-- Petrohub — TCD álcool + alinhamento chave TCV álcool (temp × dens 20)

-- ---------------------------------------------------------------------------
-- Ajuste tcv_alcool (já aplicada via 012 em ambientes existentes)
-- ---------------------------------------------------------------------------

alter table public.tcv_alcool
  alter column densid_obs drop not null;

alter table public.tcv_alcool
  drop constraint if exists tcv_alcool_temp_obs_densid_obs_key;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'tcv_alcool_temp_obs_densid_vinte_key'
  ) then
    alter table public.tcv_alcool
      add constraint tcv_alcool_temp_obs_densid_vinte_key unique (temp_obs, densid_vinte);
  end if;
end $$;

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

-- ---------------------------------------------------------------------------
-- TCD álcool: temp × dens obs → dens 20
-- ---------------------------------------------------------------------------

create table if not exists public.tcd_alcool (
  id uuid primary key default gen_random_uuid(),
  temperatura_obs numeric not null,
  densid_obs numeric not null,
  densid_vinte numeric not null,
  unique (temperatura_obs, densid_obs)
);

create index if not exists tcd_alcool_temp_idx on public.tcd_alcool (temperatura_obs);

create or replace function public.lookup_tcd_alcool(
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
  from public.tcd_alcool t
  order by abs(t.temperatura_obs - p_temp) + abs(t.densid_obs - p_dens) * 0.01
  limit 1;
$$;

grant execute on function public.lookup_tcv_alcool(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcd_alcool(numeric, numeric) to authenticated;

alter table public.tcd_alcool enable row level security;

drop policy if exists "tcd_alcool_select" on public.tcd_alcool;
create policy "tcd_alcool_select" on public.tcd_alcool for select to authenticated using (true);

drop policy if exists "tcd_alcool_admin" on public.tcd_alcool;
create policy "tcd_alcool_admin" on public.tcd_alcool for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
