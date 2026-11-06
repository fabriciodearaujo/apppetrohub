begin;
-- Preserva a tabela e os vínculos históricos, sem associar novas consultas a vendas.
create or replace function public.vincular_consulta_anp_venda() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if tg_op='UPDATE' then
    new.anp_consulta_id := case when new.cliente is distinct from old.cliente
      or new.tipo_op is distinct from old.tipo_op then null else old.anp_consulta_id end;
  else
    new.anp_consulta_id := null;
  end if;
  return new;
end;
$$;
revoke all on function public.vincular_consulta_anp_venda() from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
