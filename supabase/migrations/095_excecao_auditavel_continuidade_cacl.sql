-- Permite uma lacuna documentada entre CACLs sem criar medições fictícias.
-- A autorização é por CACL, intervalo exato e última medição emitida.
create table if not exists public.cacl_excecoes_continuidade (
  cacl_id uuid primary key references public.cacl(id) on delete restrict,
  data_cacl_anterior date not null,
  data_inicio_lacuna date not null,
  data_fim_lacuna date not null,
  motivo text not null check (length(btrim(motivo)) > 0),
  autorizacao text not null check (length(btrim(autorizacao)) > 0),
  registrado_em timestamptz not null default now(),
  constraint cacl_excecao_intervalo_exato check (
    data_inicio_lacuna = data_cacl_anterior + 1
    and data_fim_lacuna >= data_inicio_lacuna
  )
);

alter table public.cacl_excecoes_continuidade enable row level security;
revoke all on public.cacl_excecoes_continuidade from public, anon, authenticated;

create or replace function public.cacl_tem_excecao_continuidade(
  p_cacl_id uuid, p_data_anterior date, p_data_atual date
)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.cacl_excecoes_continuidade e
    join public.cacl c on c.id = e.cacl_id
    where e.cacl_id = p_cacl_id
      and e.data_cacl_anterior = p_data_anterior
      and e.data_inicio_lacuna = p_data_anterior + 1
      and e.data_fim_lacuna = p_data_atual - 1
      and c.data = p_data_atual
  );
$$;
revoke all on function public.cacl_tem_excecao_continuidade(uuid, date, date) from public;
grant execute on function public.cacl_tem_excecao_continuidade(uuid, date, date) to authenticated;

-- Mantém a implementação de 075 integralmente; altera apenas a condição
-- de continuidade, com uma asserção para falhar se o corpo esperado mudar.
do $migration$
declare
  v_definition text;
  v_old constant text :=
    'if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1 then';
  v_new constant text :=
    'if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1 '
    || 'and not public.cacl_tem_excecao_continuidade(p_cacl_id, v_ultima_data, v_cacl.data) then';
begin
  select pg_get_functiondef('public.emitir_cacl_reconciliado_impl(uuid)'::regprocedure)
    into v_definition;
  if v_definition is null then
    raise exception 'Implementação do CACL ausente: revisão manual necessária.';
  elsif length(v_definition) - length(replace(v_definition, v_old, '')) = length(v_old) then
    execute replace(v_definition, v_old, v_new);
  elsif position(v_new in v_definition) = 0 then
    raise exception 'Corpo do CACL inesperado: revisão manual necessária.';
  end if;
end;
$migration$;

comment on table public.cacl_excecoes_continuidade is
  'Autorizações auditáveis para emitir CACL após dias sem leitura; não cria apuração nos dias ausentes.';
