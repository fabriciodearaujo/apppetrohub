begin;
create table public.anp_consultas (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuarios(id),
  cliente_id uuid not null references public.clientes(id),
  cliente_referencia text not null,
  cnpj text not null check(cnpj ~ '^[0-9]{14}$'),
  consultado_em timestamptz not null default now(),
  movimentacao_id uuid references public.movimentacoes(id),
  resultado jsonb not null,
  resposta jsonb
);
create index anp_consultas_usuario_data on public.anp_consultas(usuario_id, consultado_em desc);
create index anp_consultas_mov on public.anp_consultas(movimentacao_id);
alter table public.anp_consultas enable row level security;
revoke all on public.anp_consultas from public, anon, authenticated;
grant select on public.anp_consultas to authenticated;
grant all on public.anp_consultas to service_role;
create policy anp_consultas_ler on public.anp_consultas for select to authenticated
using(public.usuario_ativo() and (usuario_id=auth.uid() or public.is_admin()));
alter table public.movimentacoes add column anp_consulta_id uuid references public.anp_consultas(id);
comment on column public.movimentacoes.anp_consulta_id is 'Consulta ANP recente efetuada pelo criador; não representa liberação automática.';
create function public.vincular_consulta_anp_venda() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if tg_op='UPDATE' then
    new.anp_consulta_id := case when new.cliente is distinct from old.cliente
      or new.tipo_op is distinct from old.tipo_op then null else old.anp_consulta_id end;
    return new;
  end if;
  new.anp_consulta_id := null;
  if new.tipo_op='venda' and auth.uid() is not null then
    select c.id into new.anp_consulta_id from public.anp_consultas c
    join public.clientes cl on cl.id=c.cliente_id
    where c.usuario_id=auth.uid() and c.cliente_referencia=new.cliente
      and c.cnpj=cl.documento
      and c.consultado_em between now()-interval '15 minutes' and now()
    order by c.consultado_em desc, c.id desc limit 1;
  end if;
  return new;
end;
$$;
revoke all on function public.vincular_consulta_anp_venda() from public,anon,authenticated;
create trigger vincular_consulta_anp_venda before insert or update of anp_consulta_id,cliente,tipo_op on public.movimentacoes
for each row execute function public.vincular_consulta_anp_venda();
notify pgrst,'reload schema';
commit;
