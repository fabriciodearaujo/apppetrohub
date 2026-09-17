-- Calcula o resultado diário do primeiro CACL a partir do saldo do livro
-- anterior ao primeiro dia operacional. CACLs seguintes mantêm a abertura
-- física registrada no CACL anterior.

create or replace function public.emitir_cacl_reconciliado_impl(p_cacl_id uuid)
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
  v_anterior public.cacl%rowtype;
  v_ultima_data date;
  v_abertura_dia timestamptz;
  v_abertura_base_amb numeric := 0;
  v_abertura_base_20 numeric := 0;
  v_fechamento timestamptz;
  v_abertura_seguinte timestamptz;
  v_entradas_dia_amb numeric := 0;
  v_entradas_dia_20 numeric := 0;
  v_saidas_dia_amb numeric := 0;
  v_saidas_dia_20 numeric := 0;
  v_esperado_fechamento_amb numeric;
  v_esperado_fechamento_20 numeric;
  v_resultado_dia_amb numeric;
  v_resultado_dia_20 numeric;
  v_entradas_virada_amb numeric := 0;
  v_entradas_virada_20 numeric := 0;
  v_saidas_virada_amb numeric := 0;
  v_saidas_virada_20 numeric := 0;
  v_esperado_abertura_amb numeric;
  v_esperado_abertura_20 numeric;
  v_ajuste_amb numeric;
  v_ajuste_20 numeric;
begin
  if current_setting('petrohub.cacl', true) is distinct from p_cacl_id::text then
    raise exception 'Emita o CACL pela rotina de reconciliação.';
  end if;

  select * into v_cacl
  from public.cacl
  where id = p_cacl_id
  for update;

  if not found then
    raise exception 'CACL não encontrado.';
  end if;
  if v_cacl.status not in ('pendente', 'aguardando') then
    raise exception 'Somente um CACL pendente pode ser emitido.';
  end if;
  if v_cacl.data_abertura is null or v_cacl.data_abertura <> v_cacl.data + 1 then
    raise exception 'A abertura deve ser no dia seguinte ao fechamento.';
  end if;
  if v_cacl.horario_inicial is null or v_cacl.horario_final is null then
    raise exception 'Informe os horários de fechamento e da abertura seguinte.';
  end if;
  if v_cacl.tanque_id is null or v_cacl.terminal_id is null or v_cacl.produto_id is null then
    raise exception 'Informe terminal, tanque e produto antes de emitir o CACL.';
  end if;
  if v_cacl.volume_ambiente_inicial is null
    or v_cacl.volume_20_inicial is null
    or v_cacl.volume_ambiente_final is null
    or v_cacl.volume_20_final is null then
    raise exception 'Informe os volumes do fechamento e da abertura, ambiente e a 20 °C.';
  end if;

  select * into v_tanque
  from public.tanques
  where id = v_cacl.tanque_id
  for update;

  if not found or v_tanque.status <> 'Em operação' then
    raise exception 'O tanque precisa estar em operação para emitir o CACL.';
  end if;
  if v_tanque.terminal_id is distinct from v_cacl.terminal_id
    or v_tanque.produto_id is distinct from v_cacl.produto_id then
    raise exception 'Terminal ou produto do CACL não corresponde ao tanque.';
  end if;

  perform pg_advisory_xact_lock(hashtext('petrohub_cacl_' || v_cacl.tanque_id::text));

  if exists (
    select 1 from public.cacl c
    where c.tanque_id = v_cacl.tanque_id
      and c.data = v_cacl.data
      and c.status = 'emitido'
      and c.data_abertura is not null
      and c.id <> p_cacl_id
  ) then
    raise exception 'Já existe CACL emitido para este tanque e dia.';
  end if;
  if exists (
    select 1 from public.cacl c
    where c.tanque_id = v_cacl.tanque_id
      and c.data > v_cacl.data
      and c.status = 'emitido'
      and c.data_abertura is not null
  ) then
    raise exception 'Emita os CACLs deste tanque em ordem cronológica.';
  end if;
  if exists (
    select 1 from public.cacl c
    where c.tanque_id = v_cacl.tanque_id
      and c.data < v_cacl.data
      and c.status in ('pendente', 'aguardando')
      and c.data_abertura is not null
  ) then
    raise exception 'Emita ou cancele o CACL anterior deste tanque primeiro.';
  end if;

  select max(c.data) into v_ultima_data
  from public.cacl c
  where c.tanque_id = v_cacl.tanque_id
    and c.data < v_cacl.data
    and c.status = 'emitido'
    and c.data_abertura is not null;

  if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1 then
    raise exception 'Falta o CACL do dia anterior para calcular o resultado diário.';
  end if;

  v_fechamento := (v_cacl.data + v_cacl.horario_inicial)
    at time zone 'America/Sao_Paulo';
  v_abertura_seguinte := (v_cacl.data_abertura + v_cacl.horario_final)
    at time zone 'America/Sao_Paulo';

  if v_abertura_seguinte <= v_fechamento then
    raise exception 'A abertura seguinte deve ocorrer depois do fechamento.';
  end if;

  if v_ultima_data is not null then
    -- Regra existente: a abertura física vem do CACL do dia anterior.
    select * into v_anterior
    from public.cacl c
    where c.tanque_id = v_cacl.tanque_id
      and c.data = v_cacl.data - 1
      and c.data_abertura = v_cacl.data
      and c.status = 'emitido';

    v_abertura_dia := (v_cacl.data + v_anterior.horario_final)
      at time zone 'America/Sao_Paulo';
    v_abertura_base_amb := v_anterior.volume_ambiente_final;
    v_abertura_base_20 := v_anterior.volume_20_final;

    if v_fechamento <= v_abertura_dia then
      raise exception 'O fechamento do dia deve ocorrer depois da abertura anterior.';
    end if;
  else
    -- Primeiro CACL do tanque: tudo que já estava no livro antes do início
    -- deste dia forma a abertura. O saldo de implantação não volta a ser
    -- somado como entrada operacional do período.
    v_abertura_dia := (v_cacl.data + time '00:00:00')
      at time zone 'America/Sao_Paulo';

    select
      coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
      coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
    into v_abertura_base_amb, v_abertura_base_20
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_cacl.tanque_id
      and mt.data_mov < v_abertura_dia;

    if v_fechamento <= v_abertura_dia then
      raise exception 'O fechamento do primeiro CACL deve ocorrer depois do início do dia.';
    end if;
  end if;

  select
    coalesce(sum(mt.entrada_amb), 0),
    coalesce(sum(mt.entrada_vinte), 0),
    coalesce(sum(mt.saida_amb), 0),
    coalesce(sum(mt.saida_vinte), 0)
  into
    v_entradas_dia_amb, v_entradas_dia_20,
    v_saidas_dia_amb, v_saidas_dia_20
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and (
      (v_ultima_data is null and mt.data_mov >= v_abertura_dia)
      or (v_ultima_data is not null and mt.data_mov > v_abertura_dia)
    )
    and mt.data_mov <= v_fechamento
    and mt.cacl_id is null;

  v_esperado_fechamento_amb := v_abertura_base_amb
    + v_entradas_dia_amb - v_saidas_dia_amb;
  v_esperado_fechamento_20 := v_abertura_base_20
    + v_entradas_dia_20 - v_saidas_dia_20;
  v_resultado_dia_amb := v_cacl.volume_ambiente_inicial
    - v_esperado_fechamento_amb;
  v_resultado_dia_20 := v_cacl.volume_20_inicial
    - v_esperado_fechamento_20;

  if v_resultado_dia_amb <> 0 or v_resultado_dia_20 <> 0 then
    insert into public.movimentacoes_tanque (
      tanque_id, produto_id, empresa_id, terminal_id, cacl_id,
      data_mov, tipo_mov, descricao,
      entrada_amb, entrada_vinte, saida_amb, saida_vinte,
      estoque_final_calculado
    ) values (
      v_cacl.tanque_id, v_cacl.produto_id, v_cacl.empresa_id,
      v_cacl.terminal_id, p_cacl_id, v_fechamento,
      case when coalesce(nullif(v_resultado_dia_20, 0), v_resultado_dia_amb) >= 0
        then 'sobra' else 'perda' end,
      'Resultado do dia ' || to_char(v_cacl.data, 'DD/MM/YYYY')
        || ' - CACL #' || coalesce(v_cacl.numero_controle::text, p_cacl_id::text),
      greatest(v_resultado_dia_amb, 0), greatest(v_resultado_dia_20, 0),
      greatest(-v_resultado_dia_amb, 0), greatest(-v_resultado_dia_20, 0),
      v_esperado_fechamento_20
    );
  end if;

  -- A lógica da virada permanece inalterada.
  select
    coalesce(sum(mt.entrada_amb), 0),
    coalesce(sum(mt.entrada_vinte), 0),
    coalesce(sum(mt.saida_amb), 0),
    coalesce(sum(mt.saida_vinte), 0)
  into
    v_entradas_virada_amb, v_entradas_virada_20,
    v_saidas_virada_amb, v_saidas_virada_20
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and mt.data_mov > v_fechamento
    and mt.data_mov <= v_abertura_seguinte
    and mt.cacl_id is null;

  v_esperado_abertura_amb := v_cacl.volume_ambiente_inicial
    + v_entradas_virada_amb - v_saidas_virada_amb;
  v_esperado_abertura_20 := v_cacl.volume_20_inicial
    + v_entradas_virada_20 - v_saidas_virada_20;
  v_ajuste_amb := v_cacl.volume_ambiente_final - v_esperado_abertura_amb;
  v_ajuste_20 := v_cacl.volume_20_final - v_esperado_abertura_20;

  if v_ajuste_amb <> 0 or v_ajuste_20 <> 0 then
    insert into public.movimentacoes_tanque (
      tanque_id, produto_id, empresa_id, terminal_id, cacl_id,
      data_mov, tipo_mov, descricao,
      entrada_amb, entrada_vinte, saida_amb, saida_vinte,
      estoque_final_calculado
    ) values (
      v_cacl.tanque_id, v_cacl.produto_id, v_cacl.empresa_id,
      v_cacl.terminal_id, p_cacl_id, v_abertura_seguinte,
      case when coalesce(nullif(v_ajuste_20, 0), v_ajuste_amb) >= 0
        then 'sobra' else 'perda' end,
      'Virada ' || to_char(v_cacl.data, 'DD/MM/YYYY') || ' -> '
        || to_char(v_cacl.data_abertura, 'DD/MM/YYYY')
        || ' - CACL #' || coalesce(v_cacl.numero_controle::text, p_cacl_id::text),
      greatest(v_ajuste_amb, 0), greatest(v_ajuste_20, 0),
      greatest(-v_ajuste_amb, 0), greatest(-v_ajuste_20, 0),
      v_esperado_abertura_20
    );
  end if;

  update public.cacl
  set status = 'emitido',
      entrada_saida_ambiente = v_cacl.volume_ambiente_final - v_cacl.volume_ambiente_inicial,
      entrada_saida_20 = v_cacl.volume_20_final - v_cacl.volume_20_inicial,
      total_entradas = v_entradas_virada_20,
      total_saidas = v_saidas_virada_20,
      estoque_final_calculado = v_esperado_abertura_20,
      sobra_perda = v_ajuste_20,
      resultado_dia_ambiente = v_resultado_dia_amb,
      resultado_dia_20 = v_resultado_dia_20,
      estoque_fechamento_esperado_ambiente = v_esperado_fechamento_amb,
      estoque_fechamento_esperado_20 = v_esperado_fechamento_20,
      entradas_dia_20 = v_entradas_dia_20,
      saidas_dia_20 = v_saidas_dia_20
  where id = p_cacl_id;

  return query select v_ajuste_amb, v_ajuste_20,
    v_esperado_abertura_amb, v_esperado_abertura_20;
end;
$$;

revoke all on function public.emitir_cacl_reconciliado_impl(uuid) from public;
grant execute on function public.emitir_cacl_reconciliado_impl(uuid) to authenticated;

comment on function public.emitir_cacl_reconciliado_impl(uuid) is
  'Reconcilia fechamento e virada; no primeiro CACL usa o saldo do livro anterior ao primeiro dia como abertura.';
