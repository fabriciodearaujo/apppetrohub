-- O certificado registra a movimentação física real. O CACL não deve repetir
-- a variação total do tanque: ele registra somente a diferença entre a medição
-- final e o estoque esperado pelas movimentações ocorridas no intervalo.

create or replace function public.emitir_cacl_reconciliado(p_cacl_id uuid)
returns table (
  ajuste_ambiente numeric,
  ajuste_vinte numeric,
  estoque_esperado_ambiente numeric,
  estoque_esperado_vinte numeric
)
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_cacl public.cacl%rowtype;
  v_tanque public.tanques%rowtype;
  v_inicio timestamptz;
  v_fim timestamptz;
  v_entradas_amb numeric := 0;
  v_entradas_vinte numeric := 0;
  v_saidas_amb numeric := 0;
  v_saidas_vinte numeric := 0;
  v_esperado_amb numeric := 0;
  v_esperado_vinte numeric := 0;
  v_ajuste_amb numeric := 0;
  v_ajuste_vinte numeric := 0;
  v_tipo_mov text;
begin
  select * into v_cacl
  from public.cacl
  where id = p_cacl_id
  for update;

  if not found then
    raise exception 'CACL não encontrado.';
  end if;

  if v_cacl.tanque_id is null or v_cacl.terminal_id is null or v_cacl.produto_id is null then
    raise exception 'Informe terminal, tanque e produto antes de emitir o CACL.';
  end if;

  if v_cacl.volume_ambiente_inicial is null
    or v_cacl.volume_ambiente_final is null
    or v_cacl.volume_20_inicial is null
    or v_cacl.volume_20_final is null then
    raise exception 'Informe os volumes inicial e final, ambiente e a 20 °C.';
  end if;

  select * into v_tanque
  from public.tanques
  where id = v_cacl.tanque_id;

  if not found then
    raise exception 'Tanque do CACL não encontrado.';
  end if;

  if v_tanque.terminal_id is distinct from v_cacl.terminal_id then
    raise exception 'O tanque não pertence ao terminal informado.';
  end if;

  if v_tanque.produto_id is distinct from v_cacl.produto_id then
    raise exception 'O produto do tanque é diferente do produto do CACL.';
  end if;

  if v_tanque.status <> 'Em operação' then
    raise exception 'O tanque precisa estar em operação para emitir o CACL.';
  end if;

  v_inicio := (
    v_cacl.data + coalesce(v_cacl.horario_inicial, time '00:00:00')
  ) at time zone 'America/Sao_Paulo';
  v_fim := (
    v_cacl.data + coalesce(v_cacl.horario_final, time '23:59:59.999999')
  ) at time zone 'America/Sao_Paulo';

  if v_fim <= v_inicio then
    raise exception 'O horário final precisa ser posterior ao horário inicial.';
  end if;

  select
    coalesce(sum(mt.entrada_amb), 0),
    coalesce(sum(mt.entrada_vinte), 0),
    coalesce(sum(mt.saida_amb), 0),
    coalesce(sum(mt.saida_vinte), 0)
  into
    v_entradas_amb,
    v_entradas_vinte,
    v_saidas_amb,
    v_saidas_vinte
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and mt.data_mov >= v_inicio
    and mt.data_mov <= v_fim
    and mt.cacl_id is distinct from p_cacl_id;

  v_esperado_amb := v_cacl.volume_ambiente_inicial + v_entradas_amb - v_saidas_amb;
  v_esperado_vinte := v_cacl.volume_20_inicial + v_entradas_vinte - v_saidas_vinte;
  v_ajuste_amb := v_cacl.volume_ambiente_final - v_esperado_amb;
  v_ajuste_vinte := v_cacl.volume_20_final - v_esperado_vinte;
  v_tipo_mov := case when v_ajuste_vinte >= 0 then 'sobra' else 'perda' end;

  delete from public.movimentacoes_tanque
  where cacl_id = p_cacl_id;

  insert into public.movimentacoes_tanque (
    tanque_id,
    produto_id,
    empresa_id,
    terminal_id,
    cacl_id,
    data_mov,
    tipo_mov,
    descricao,
    entrada_amb,
    entrada_vinte,
    saida_amb,
    saida_vinte,
    estoque_final_calculado
  ) values (
    v_cacl.tanque_id,
    v_cacl.produto_id,
    v_cacl.empresa_id,
    v_cacl.terminal_id,
    p_cacl_id,
    v_fim,
    v_tipo_mov,
    'Ajuste de reconciliação CACL #' || coalesce(v_cacl.numero_controle::text, p_cacl_id::text),
    greatest(v_ajuste_amb, 0),
    greatest(v_ajuste_vinte, 0),
    greatest(-v_ajuste_amb, 0),
    greatest(-v_ajuste_vinte, 0),
    v_esperado_vinte
  );

  update public.cacl
  set status = 'emitido',
      entrada_saida_ambiente = v_cacl.volume_ambiente_final - v_cacl.volume_ambiente_inicial,
      entrada_saida_20 = v_cacl.volume_20_final - v_cacl.volume_20_inicial,
      total_entradas = v_entradas_vinte,
      total_saidas = v_saidas_vinte,
      estoque_final_calculado = v_esperado_vinte,
      sobra_perda = v_ajuste_vinte
  where id = p_cacl_id;

  return query
  select v_ajuste_amb, v_ajuste_vinte, v_esperado_amb, v_esperado_vinte;
end;
$$;

create or replace function public.cancelar_cacl_reconciliado(p_cacl_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if not exists (select 1 from public.cacl where id = p_cacl_id) then
    raise exception 'CACL não encontrado.';
  end if;

  delete from public.movimentacoes_tanque
  where cacl_id = p_cacl_id;

  update public.cacl
  set status = 'cancelado'
  where id = p_cacl_id;
end;
$$;

revoke all on function public.emitir_cacl_reconciliado(uuid) from public;
revoke all on function public.cancelar_cacl_reconciliado(uuid) from public;
grant execute on function public.emitir_cacl_reconciliado(uuid) to authenticated;
grant execute on function public.cancelar_cacl_reconciliado(uuid) to authenticated;
