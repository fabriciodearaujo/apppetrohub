-- Reverte a ampliação da medição horária feita na migração 052.
-- Venda simples usa medição horária; compra/descarga e grupos com vários
-- compartimentos exigem medição específica por caminhão.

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
declare
  v_ordem public.ordens%rowtype;
  v_movimentacao public.movimentacoes%rowtype;
  v_terminal_id uuid;
  v_escopo text;
begin
  if p_tipo_analise not in ('origem', 'destino') then
    raise exception 'Tipo de análise inválido para buscar a medição.';
  end if;

  select * into v_ordem
  from public.ordens
  where id = p_ordem_id;
  if not found then
    raise exception 'Ordem não encontrada para buscar a medição.';
  end if;

  select * into v_movimentacao
  from public.movimentacoes
  where id = p_movimentacao_id
    and ordem_id = p_ordem_id;
  if not found then
    raise exception 'Movimentação não encontrada para buscar a medição.';
  end if;

  v_terminal_id := case
    when p_tipo_analise = 'destino' then
      coalesce(v_movimentacao.terminal_dest_id, v_ordem.terminal_id_dest, v_ordem.terminal_id)
    else
      coalesce(v_movimentacao.terminal_orig_id, v_ordem.terminal_id_orig, v_ordem.terminal_id)
  end;

  v_escopo := case
    when jsonb_array_length(coalesce(v_movimentacao.compartimentos, '[]'::jsonb)) > 1
      then 'veiculo'
    when v_ordem.tipo = 'venda' and p_tipo_analise = 'origem'
      then 'horaria'
    else 'veiculo'
  end;

  return query
  select medicao.*
  from public.temp_e_dens medicao
  where medicao.status = 'aprovada'
    and medicao.escopo = v_escopo
    and medicao.etapa = p_tipo_analise
    and medicao.terminal_id = v_terminal_id
    and medicao.produto_id = v_movimentacao.produto_id
    and medicao.data_hora_medicao <= p_momento
    and medicao.validade_ate >= p_momento
    and (
      v_escopo = 'horaria'
      or medicao.movimentacao_id = v_movimentacao.id
      or medicao.ordem_id = v_ordem.id
      or exists (
        select 1
        from unnest(coalesce(v_movimentacao.placa, array[]::text[])) as placa_mov
        where regexp_replace(upper(placa_mov), '[^A-Z0-9]', '', 'g')
          = regexp_replace(upper(coalesce(medicao.placa, '')), '[^A-Z0-9]', '', 'g')
      )
    )
    and (
      v_escopo = 'horaria'
      or jsonb_array_length(coalesce(v_movimentacao.compartimentos, '[]'::jsonb)) <= 1
      or (
        medicao.movimentacao_id = v_movimentacao.id
        and medicao.ordem_id = v_ordem.id
        and jsonb_array_length(coalesce(medicao.medicoes_compartimentos, '[]'::jsonb))
          = jsonb_array_length(coalesce(v_movimentacao.compartimentos, '[]'::jsonb))
      )
    )
  order by
    case when medicao.movimentacao_id = v_movimentacao.id then 0 else 1 end,
    case when medicao.ordem_id = v_ordem.id then 0 else 1 end,
    medicao.data_hora_medicao desc
  limit 1;
end;
$$;

revoke all on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) from public;
grant execute on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) to authenticated;

comment on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) is
  'Usa medição horária em venda simples e medição por caminhão em compra/descarga ou múltiplos compartimentos.';

notify pgrst, 'reload schema';
