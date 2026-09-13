-- A equipe de laboratório calcula as médias fora do sistema e informa os três
-- valores finais. Os compartimentos continuam agrupados numa movimentação;
-- leituras individuais já gravadas historicamente permanecem preservadas.
drop trigger if exists temp_e_dens_calcular_compartimentos on public.temp_e_dens;
drop function if exists public.calcular_medicao_compartimentos();

create or replace function public.validar_medias_informadas()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_mov public.movimentacoes%rowtype;
  v_ordem public.ordens%rowtype;
  v_terminal_id uuid;
  v_alcool boolean;
begin
  if new.medicoes_compartimentos is null
    or jsonb_typeof(new.medicoes_compartimentos) <> 'array'
    or jsonb_array_length(new.medicoes_compartimentos) > 0 then
    raise exception 'Informe apenas as médias finais da análise, sem leituras individuais.';
  end if;
  if new.movimentacao_id is null then return new; end if;
  select * into v_mov from public.movimentacoes where id = new.movimentacao_id;
  if not found then raise exception 'Movimentação não encontrada para registrar a medição.'; end if;
  if jsonb_array_length(v_mov.compartimentos) <= 1 then return new; end if;

  if new.escopo <> 'veiculo' or new.ordem_id is distinct from v_mov.ordem_id
    or new.produto_id is distinct from v_mov.produto_id then
    raise exception 'As médias dos compartimentos devem ser vinculadas à movimentação e ao produto corretos.';
  end if;
  select * into v_ordem from public.ordens where id = v_mov.ordem_id;
  if not found then raise exception 'Ordem não encontrada para registrar a medição.'; end if;
  if new.etapa = 'destino' then
    v_terminal_id := coalesce(v_mov.terminal_dest_id, v_ordem.terminal_id_dest);
  elsif new.etapa = 'origem' then
    v_terminal_id := coalesce(v_mov.terminal_orig_id, v_ordem.terminal_id_orig);
  else
    raise exception 'Etapa da medição inválida.';
  end if;
  if v_terminal_id is null or new.terminal_id is distinct from v_terminal_id then
    raise exception 'O terminal e a etapa da medição devem corresponder à movimentação.';
  end if;
  if new.temp_amostra is null or new.densid_obs is null or new.densid_obs <= 0
    or new.temp_ct is null then
    raise exception 'Informe as médias da temperatura da amostra, densidade e temperatura CT.';
  end if;
  if new.densid_obs < 10 then new.densid_obs := new.densid_obs * 1000; end if;

  -- Apenas a conversão oficial é calculada pelo sistema a partir das médias
  -- informadas; as três médias nunca são calculadas ou substituídas aqui.
  select coalesce(p.tabela_alcool, false) into v_alcool
  from public.produtos p where p.id = new.produto_id;
  if v_alcool then
    select t.densid_vinte into new.densidade_20c
    from public.lookup_tcd_alcool(new.temp_amostra, new.densid_obs) t;
    select t.fcv into new.fator_correcao
    from public.lookup_tcv_alcool(new.temp_ct, new.densidade_20c) t;
  else
    select t.densid_vinte into new.densidade_20c
    from public.lookup_tcd_petroleo(new.temp_amostra, new.densid_obs) t;
    select t.fcv into new.fator_correcao
    from public.lookup_tcv_petroleo(new.temp_ct, new.densidade_20c) t;
  end if;
  if new.densidade_20c is null or new.fator_correcao is null or new.fator_correcao <= 0 then
    raise exception 'As tabelas de conversão não estão disponíveis para esta medição.';
  end if;
  new.placa := v_mov.placa[1];
  return new;
end;
$$;

revoke all on function public.validar_medias_informadas() from public;
create trigger temp_e_dens_validar_medias_informadas
before insert on public.temp_e_dens
for each row execute function public.validar_medias_informadas();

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
  select * into v_ordem from public.ordens where id = p_ordem_id;
  if not found then raise exception 'Ordem não encontrada para buscar a medição.'; end if;
  select * into v_movimentacao from public.movimentacoes
  where id = p_movimentacao_id and movimentacoes.ordem_id = p_ordem_id;
  if not found then raise exception 'Movimentação não encontrada para buscar a medição.'; end if;
  v_terminal_id := case when p_tipo_analise = 'destino'
    then coalesce(v_movimentacao.terminal_dest_id, v_ordem.terminal_id_dest, v_ordem.terminal_id)
    else coalesce(v_movimentacao.terminal_orig_id, v_ordem.terminal_id_orig, v_ordem.terminal_id) end;
  v_escopo := case
    when jsonb_array_length(v_movimentacao.compartimentos) > 1 then 'veiculo'
    when v_ordem.tipo = 'venda' and p_tipo_analise = 'origem' then 'horaria'
    else 'veiculo'
  end;
  return query
  select medicao.* from public.temp_e_dens medicao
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
        select 1 from unnest(coalesce(v_movimentacao.placa, array[]::text[])) as placa_mov
        where regexp_replace(upper(placa_mov), '[^A-Z0-9]', '', 'g')
          = regexp_replace(upper(coalesce(medicao.placa, '')), '[^A-Z0-9]', '', 'g')
      )
    )
    and (
      v_escopo = 'horaria'
      or jsonb_array_length(v_movimentacao.compartimentos) <= 1
      or (medicao.movimentacao_id = v_movimentacao.id and medicao.ordem_id = v_ordem.id)
    )
  order by case when medicao.movimentacao_id = v_movimentacao.id then 0 else 1 end,
    case when medicao.ordem_id = v_ordem.id then 0 else 1 end,
    medicao.data_hora_medicao desc
  limit 1;
end;
$$;

notify pgrst, 'reload schema';
