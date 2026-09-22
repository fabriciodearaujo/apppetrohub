-- O CACL operacional registra a abertura e o fechamento físico do mesmo dia.
-- O fechamento passa a ser a referência de abertura do dia seguinte.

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
  v_ultima_data date;
  v_abertura timestamptz;
  v_fechamento timestamptz;
  v_livro_abertura_amb numeric := 0;
  v_livro_abertura_20 numeric := 0;
  v_ajuste_abertura_amb numeric := 0;
  v_ajuste_abertura_20 numeric := 0;
  v_entradas_amb numeric := 0;
  v_entradas_20 numeric := 0;
  v_saidas_amb numeric := 0;
  v_saidas_20 numeric := 0;
  v_esperado_amb numeric;
  v_esperado_20 numeric;
  v_resultado_amb numeric;
  v_resultado_20 numeric;
begin
  if current_setting('petrohub.cacl', true) is distinct from p_cacl_id::text then
    raise exception 'Emita o CACL pela rotina de reconciliação.';
  end if;

  select * into v_cacl
  from public.cacl
  where id = p_cacl_id
  for update;

  if not found then raise exception 'CACL não encontrado.'; end if;
  if v_cacl.status not in ('pendente', 'aguardando') then
    raise exception 'Somente um CACL pendente pode ser emitido.';
  end if;
  if v_cacl.data_abertura is null or v_cacl.data_abertura <> v_cacl.data + 1 then
    raise exception 'A referência seguinte deve ser o dia posterior ao CACL.';
  end if;
  if v_cacl.horario_inicial is null or v_cacl.horario_final is null then
    raise exception 'Informe os horários da abertura e do fechamento.';
  end if;
  if v_cacl.horario_final <= v_cacl.horario_inicial then
    raise exception 'O fechamento deve ocorrer depois da abertura do mesmo dia.';
  end if;
  if v_cacl.tanque_id is null or v_cacl.terminal_id is null or v_cacl.produto_id is null then
    raise exception 'Informe terminal, tanque e produto antes de emitir o CACL.';
  end if;
  if v_cacl.volume_ambiente_inicial is null or v_cacl.volume_20_inicial is null
    or v_cacl.volume_ambiente_final is null or v_cacl.volume_20_final is null then
    raise exception 'Informe os volumes da abertura e do fechamento, ambiente e a 20 °C.';
  end if;

  select * into v_tanque from public.tanques where id = v_cacl.tanque_id for update;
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
    where c.tanque_id = v_cacl.tanque_id and c.data = v_cacl.data
      and c.status = 'emitido' and c.id <> p_cacl_id
  ) then
    raise exception 'Já existe CACL emitido para este tanque e dia.';
  end if;
  if exists (
    select 1 from public.cacl c
    where c.tanque_id = v_cacl.tanque_id and c.data > v_cacl.data
      and c.status = 'emitido'
  ) then
    raise exception 'Emita os CACLs deste tanque em ordem cronológica.';
  end if;
  if exists (
    select 1 from public.cacl c
    where c.tanque_id = v_cacl.tanque_id and c.data < v_cacl.data
      and c.status in ('pendente', 'aguardando')
  ) then
    raise exception 'Emita ou cancele o CACL anterior deste tanque primeiro.';
  end if;

  select max(c.data) into v_ultima_data
  from public.cacl c
  where c.tanque_id = v_cacl.tanque_id and c.data < v_cacl.data
    and c.status = 'emitido';

  if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1 then
    raise exception 'Falta o CACL do dia anterior para calcular o resultado diário.';
  end if;

  v_abertura := (v_cacl.data + v_cacl.horario_inicial) at time zone 'America/Sao_Paulo';
  v_fechamento := (v_cacl.data + v_cacl.horario_final) at time zone 'America/Sao_Paulo';

  -- O livro é ajustado para a abertura física sem transformar essa diferença
  -- em entrada operacional do dia.
  select
    coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
    coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_livro_abertura_amb, v_livro_abertura_20
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id and mt.data_mov < v_abertura;

  v_ajuste_abertura_amb := v_cacl.volume_ambiente_inicial - v_livro_abertura_amb;
  v_ajuste_abertura_20 := v_cacl.volume_20_inicial - v_livro_abertura_20;

  if v_ajuste_abertura_amb <> 0 or v_ajuste_abertura_20 <> 0 then
    insert into public.movimentacoes_tanque (
      tanque_id, produto_id, empresa_id, terminal_id, cacl_id,
      data_mov, tipo_mov, descricao,
      entrada_amb, entrada_vinte, saida_amb, saida_vinte,
      estoque_final_calculado
    ) values (
      v_cacl.tanque_id, v_cacl.produto_id, v_cacl.empresa_id, v_cacl.terminal_id,
      p_cacl_id, v_abertura,
      case when coalesce(nullif(v_ajuste_abertura_20, 0), v_ajuste_abertura_amb) >= 0
        then 'sobra' else 'perda' end,
      'Reconciliação da abertura ' || to_char(v_cacl.data, 'DD/MM/YYYY')
        || ' - CACL #' || coalesce(v_cacl.numero_controle::text, p_cacl_id::text),
      greatest(v_ajuste_abertura_amb, 0), greatest(v_ajuste_abertura_20, 0),
      greatest(-v_ajuste_abertura_amb, 0), greatest(-v_ajuste_abertura_20, 0),
      v_livro_abertura_20
    );
  end if;

  select
    coalesce(sum(mt.entrada_amb), 0), coalesce(sum(mt.entrada_vinte), 0),
    coalesce(sum(mt.saida_amb), 0), coalesce(sum(mt.saida_vinte), 0)
  into v_entradas_amb, v_entradas_20, v_saidas_amb, v_saidas_20
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and mt.data_mov > v_abertura and mt.data_mov <= v_fechamento
    and mt.cacl_id is null;

  v_esperado_amb := v_cacl.volume_ambiente_inicial + v_entradas_amb - v_saidas_amb;
  v_esperado_20 := v_cacl.volume_20_inicial + v_entradas_20 - v_saidas_20;
  v_resultado_amb := v_cacl.volume_ambiente_final - v_esperado_amb;
  v_resultado_20 := v_cacl.volume_20_final - v_esperado_20;

  if v_resultado_amb <> 0 or v_resultado_20 <> 0 then
    insert into public.movimentacoes_tanque (
      tanque_id, produto_id, empresa_id, terminal_id, cacl_id,
      data_mov, tipo_mov, descricao,
      entrada_amb, entrada_vinte, saida_amb, saida_vinte,
      estoque_final_calculado
    ) values (
      v_cacl.tanque_id, v_cacl.produto_id, v_cacl.empresa_id, v_cacl.terminal_id,
      p_cacl_id, v_fechamento,
      case when coalesce(nullif(v_resultado_20, 0), v_resultado_amb) >= 0
        then 'sobra' else 'perda' end,
      'Resultado do dia ' || to_char(v_cacl.data, 'DD/MM/YYYY')
        || ' - CACL #' || coalesce(v_cacl.numero_controle::text, p_cacl_id::text),
      greatest(v_resultado_amb, 0), greatest(v_resultado_20, 0),
      greatest(-v_resultado_amb, 0), greatest(-v_resultado_20, 0),
      v_esperado_20
    );
  end if;

  update public.cacl
  set status = 'emitido',
      entrada_saida_ambiente = v_cacl.volume_ambiente_final - v_cacl.volume_ambiente_inicial,
      entrada_saida_20 = v_cacl.volume_20_final - v_cacl.volume_20_inicial,
      total_entradas = v_entradas_20,
      total_saidas = v_saidas_20,
      estoque_final_calculado = v_esperado_20,
      sobra_perda = v_resultado_20,
      resultado_dia_ambiente = v_resultado_amb,
      resultado_dia_20 = v_resultado_20,
      estoque_fechamento_esperado_ambiente = v_esperado_amb,
      estoque_fechamento_esperado_20 = v_esperado_20,
      entradas_dia_20 = v_entradas_20,
      saidas_dia_20 = v_saidas_20
  where id = p_cacl_id;

  return query select v_resultado_amb, v_resultado_20, v_esperado_amb, v_esperado_20;
end;
$$;

revoke all on function public.emitir_cacl_reconciliado_impl(uuid) from public;
grant execute on function public.emitir_cacl_reconciliado_impl(uuid) to authenticated;

comment on function public.emitir_cacl_reconciliado_impl(uuid) is
  'Reconcilia a abertura física e calcula o resultado entre abertura e fechamento do mesmo dia.';
