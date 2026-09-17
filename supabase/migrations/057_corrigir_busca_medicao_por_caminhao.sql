-- A busca anterior podia retornar vazio mesmo com a medição explicitamente
-- vinculada à ordem e à movimentação. A consulta passa a resolver ordem,
-- movimento, terminal e escopo em uma única expressão, sem estado intermediário.

create or replace function public.buscar_medicao_laboratorio(
  p_ordem_id uuid,
  p_movimentacao_id uuid,
  p_tipo_analise text,
  p_momento timestamptz default now()
)
returns setof public.temp_e_dens
language plpgsql
stable
security invoker
set search_path = public
as $$
begin
  if p_tipo_analise not in ('origem', 'destino') then
    raise exception 'Tipo de análise inválido para buscar a medição.';
  end if;

  if not exists (
    select 1
    from public.movimentacoes m
    where m.id = p_movimentacao_id
      and m.ordem_id = p_ordem_id
  ) then
    raise exception 'Movimentação não encontrada para buscar a medição.';
  end if;

  return query
  select medicao.*
  from public.ordens o
  join public.movimentacoes m
    on m.ordem_id = o.id
   and m.id = p_movimentacao_id
  join public.temp_e_dens medicao
    on medicao.status = 'aprovada'
   and medicao.etapa = p_tipo_analise
   and medicao.produto_id = m.produto_id
   and medicao.terminal_id = case
     when p_tipo_analise = 'destino'
       then coalesce(m.terminal_dest_id, o.terminal_id_dest, o.terminal_id)
     else coalesce(m.terminal_orig_id, o.terminal_id_orig, o.terminal_id)
   end
   and medicao.escopo = case
     when o.tipo = 'venda' and p_tipo_analise = 'origem' then 'horaria'
     else 'veiculo'
   end
   and medicao.data_hora_medicao <= p_momento
   and medicao.validade_ate >= p_momento
   and (
     (medicao.escopo = 'horaria')
     or medicao.movimentacao_id = m.id
     or medicao.ordem_id = o.id
     or exists (
       select 1
       from unnest(coalesce(m.placa, array[]::text[])) as placa_mov
       where upper(regexp_replace(placa_mov, '[^A-Z0-9]', '', 'g'))
         = upper(regexp_replace(coalesce(medicao.placa, ''), '[^A-Z0-9]', '', 'g'))
     )
   )
  where o.id = p_ordem_id
  order by
    case when medicao.movimentacao_id = m.id then 0 else 1 end,
    case when medicao.ordem_id = o.id then 0 else 1 end,
    medicao.data_hora_medicao desc
  limit 1;
end;
$$;

revoke all on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) from public;
grant execute on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) to authenticated;
