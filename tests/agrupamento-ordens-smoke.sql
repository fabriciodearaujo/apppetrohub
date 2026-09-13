-- Executar apenas em transação: valida a regra real do Supabase sem persistir ordens.
begin;

do $$
begin
  perform set_config('request.jwt.claim.sub', (
    select id::text from public.usuarios where status = 'ativo' and nivel = 3 order by id limit 1
  ), true);
end;
$$;
set local role authenticated;

do $$
declare
  v_terminal uuid;
  v_produto1 uuid;
  v_produto2 uuid;
  v_ordem uuid;
  v_mov uuid;
  v_quantidade integer;
  v_ordens_distintas integer;
  v_medicao public.temp_e_dens%rowtype;
begin
  select id into v_terminal from public.terminais where ativo order by id limit 1;
  select id into v_produto1 from public.produtos where ativo order by id limit 1;
  select id into v_produto2 from public.produtos where ativo and id <> v_produto1 order by id limit 1;
  if v_terminal is null or v_produto1 is null or v_produto2 is null or auth.uid() is null then
    raise exception 'Faltam usuário admin, terminal ou dois produtos ativos para o teste.';
  end if;

  select count(*), (array_agg(ordem_id))[1], (array_agg(movimentacao_id))[1]
    into v_quantidade, v_ordem, v_mov
  from public.criar_ordens_por_produto(
    jsonb_build_object(
      'tipo_op', 'compra', 'sentido', 'entrada', 'terminal_id', v_terminal,
      'data_ordem', current_date, 'placa', jsonb_build_array('TESTE01', 'TESTE02')
    ),
    jsonb_build_array(
      jsonb_build_object('numero', 1, 'capacidade_l', 30000, 'quantidade_amb', 29000, 'produto_id', v_produto1),
      jsonb_build_object('numero', 2, 'capacidade_l', 30000, 'quantidade_amb', 29500, 'produto_id', v_produto1)
    )
  );
  if v_quantidade <> 1 then raise exception 'Mesmo produto deveria gerar uma única ordem.'; end if;
  if not exists (
    select 1 from public.movimentacoes
    where id = v_mov and ordem_id = v_ordem and qtd_faturada = 58500
      and jsonb_array_length(compartimentos) = 2 and n_compartimento is null
  ) then raise exception 'A movimentação agrupada ou o volume estão incorretos.'; end if;

  insert into public.temp_e_dens (
    escopo, etapa, placa, temp_amostra, densid_obs, temp_ct,
    medicoes_compartimentos, produto_id, terminal_id, ordem_id, movimentacao_id,
    data_hora_medicao, validade_ate, densidade_20c, fator_correcao
  ) values (
    'veiculo', 'destino', 'TESTE01', 0, 1, 0,
    jsonb_build_array(
      jsonb_build_object('numero', 1, 'temp_amostra', 20, 'densid_obs', 0.8, 'temp_ct', 22),
      jsonb_build_object('numero', 2, 'temp_amostra', 24, 'densid_obs', 0.82, 'temp_ct', 24)
    ),
    v_produto1, v_terminal, v_ordem, v_mov, now(), now() + interval '1 hour', 1, 1
  ) returning * into v_medicao;
  if v_medicao.temp_amostra <> 22 or v_medicao.densid_obs <> 810 or v_medicao.temp_ct <> 23
    or jsonb_array_length(v_medicao.medicoes_compartimentos) <> 2 then
    raise exception 'A média laboratorial ou o histórico individual estão incorretos.';
  end if;
  if not exists (
    select 1 from public.buscar_medicao_laboratorio(v_ordem, v_mov, 'destino', now())
    where id = v_medicao.id
  ) then raise exception 'O certificado não encontrou a análise agrupada.'; end if;

  select count(*), count(distinct ordem_id) into v_quantidade, v_ordens_distintas
  from public.criar_ordens_por_produto(
    jsonb_build_object(
      'tipo_op', 'compra', 'sentido', 'entrada', 'terminal_id', v_terminal,
      'data_ordem', current_date, 'placa', jsonb_build_array('TESTE03', 'TESTE04')
    ),
    jsonb_build_array(
      jsonb_build_object('numero', 1, 'capacidade_l', 30000, 'quantidade_amb', 29000, 'produto_id', v_produto1),
      jsonb_build_object('numero', 2, 'capacidade_l', 30000, 'quantidade_amb', 29500, 'produto_id', v_produto2)
    )
  );
  if v_quantidade <> 2 or v_ordens_distintas <> 2 then
    raise exception 'Produtos diferentes deveriam gerar duas ordens e duas movimentações.';
  end if;

  select count(*), (array_agg(ordem_id))[1], (array_agg(movimentacao_id))[1]
    into v_quantidade, v_ordem, v_mov
  from public.criar_ordens_por_produto(
    jsonb_build_object(
      'tipo_op', 'venda', 'sentido', 'saida', 'terminal_id', v_terminal,
      'data_ordem', current_date, 'placa', jsonb_build_array('TESTE05', 'TESTE06')
    ),
    jsonb_build_array(
      jsonb_build_object('numero', 1, 'capacidade_l', 30000, 'quantidade_amb', 30000,
        'produto_id', v_produto1, 'cliente', 'TESTE', 'forma_pagamento', 'a vista'),
      jsonb_build_object('numero', 2, 'capacidade_l', 30000, 'quantidade_amb', 30000,
        'produto_id', v_produto1, 'cliente', 'TESTE', 'forma_pagamento', 'a vista')
    )
  );
  if v_quantidade <> 1 then raise exception 'Venda do mesmo produto deveria gerar uma ordem.'; end if;
  insert into public.temp_e_dens (
    escopo, etapa, temp_amostra, densid_obs, temp_ct, produto_id, terminal_id,
    data_hora_medicao, validade_ate, densidade_20c, fator_correcao
  ) values (
    'horaria', 'origem', 22, 810, 23, v_produto1, v_terminal,
    now(), now() + interval '1 hour', 810, 0.99
  );
  if exists (select 1 from public.buscar_medicao_laboratorio(v_ordem, v_mov, 'origem', now())) then
    raise exception 'Venda agrupada não deve usar medição horária de outro contexto.';
  end if;
end;
$$;

rollback;
