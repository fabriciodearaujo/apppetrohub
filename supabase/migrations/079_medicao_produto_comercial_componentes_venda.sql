-- Em bases com componentes separados, a venda é analisada pelo produto
-- comercial carregado. O certificado usa essa medição aprovada para registrar
-- a baixa provisória de cada corrente; o CACL consolida posteriormente os
-- totais diários com os coeficientes oficiais de cada produto físico.

create or replace function public.preparar_componentes_separados_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_composicao public.produto_composicoes%rowtype;
  v_modo text;
  v_tipo_ordem text;
  v_data date;
  v_momento timestamptz;
  v_componente record;
  v_item jsonb;
  v_medicao public.temp_e_dens%rowtype;
  v_medicao_comercial public.temp_e_dens%rowtype;
  v_tanque public.tanques%rowtype;
  v_volume_amb numeric;
  v_volume_20 numeric;
  v_total_amb numeric;
  v_fator numeric;
  v_snapshot jsonb := '[]'::jsonb;
  v_saldo_amb numeric;
  v_saldo_20 numeric;
begin
  if tg_op <> 'INSERT' or new.status = 'cancelada' or new.tipo_analise <> 'origem'
    or new.produto_id is null or new.terminal_id is null then
    return new;
  end if;

  v_data := coalesce(new.data_analise, current_date);
  v_momento := coalesce(new.created_at, now());

  select * into v_composicao
  from public.produto_composicoes c
  where c.produto_id = new.produto_id
    and c.ativo
    and c.vigencia_inicio <= v_data
    and (c.vigencia_fim is null or c.vigencia_fim >= v_data)
  order by c.vigencia_inicio desc
  limit 1;

  if not found then
    new.modo_estoque_composto := null;
    return new;
  end if;

  select t.modo_produtos_compostos into v_modo
  from public.terminais t where t.id = new.terminal_id;
  v_modo := coalesce(v_modo, 'produto_misturado');
  new.modo_estoque_composto := v_modo;

  if v_modo = 'produto_misturado' then
    new.componentes_estoque := '[]'::jsonb;
    return new;
  end if;

  if jsonb_array_length(new.componentes_estoque) < 2 then
    raise exception 'Selecione os tanques de todos os componentes do produto.';
  end if;

  v_total_amb := coalesce(new.origem_ambiente, 0);
  if v_total_amb <= 0 then
    raise exception 'O volume ambiente de origem deve ser maior que zero.';
  end if;

  select o.tipo into v_tipo_ordem
  from public.ordens o
  where o.id = new.ordem_id;

  if v_tipo_ordem = 'venda' then
    -- A medição principal foi escolhida e validada pelo gatilho de laboratório
    -- do certificado. Confere novamente o vínculo antes de aplicá-la aos
    -- componentes. Não se infere densidade química própria de cada corrente.
    select * into v_medicao_comercial
    from public.temp_e_dens m
    where m.id = new.medicao_laboratorio_id
      and m.status = 'aprovada'
      and m.etapa = 'origem'
      and m.escopo in ('horaria', 'veiculo')
      and m.terminal_id = new.terminal_id
      and m.produto_id = new.produto_id
      and m.data_hora_medicao <= v_momento
      and m.validade_ate >= v_momento;

    if not found or v_medicao_comercial.fator_correcao is null
      or v_medicao_comercial.fator_correcao <= 0 then
      raise exception 'Nenhuma medição válida do produto comercial foi encontrada para esta venda.';
    end if;
  end if;

  for v_componente in
    select i.componente_produto_id, i.percentual, i.ordem
    from public.produto_composicao_itens i
    where i.composicao_id = v_composicao.id
    order by i.ordem, i.id
  loop
    select value into v_item
    from jsonb_array_elements(new.componentes_estoque)
    where value->>'produto_id' = v_componente.componente_produto_id::text
      and value->>'composicao_id' = v_composicao.id::text
    limit 1;

    if v_item is null or nullif(v_item->>'tanque_id', '') is null then
      raise exception 'Selecione o tanque de todos os componentes do produto.';
    end if;

    select * into v_tanque
    from public.tanques
    where id = (v_item->>'tanque_id')::uuid
    for update;
    if not found or v_tanque.status <> 'Em operação'
      or v_tanque.terminal_id is distinct from new.terminal_id
      or v_tanque.produto_id is distinct from v_componente.componente_produto_id then
      raise exception 'O tanque informado não corresponde ao componente e terminal da operação.';
    end if;

    if v_tipo_ordem = 'venda' then
      v_medicao := v_medicao_comercial;
    else
      -- O comportamento anterior permanece para outras operações.
      if nullif(v_item->>'medicao_laboratorio_id', '') is not null then
        select * into v_medicao
        from public.temp_e_dens m
        where m.id = (v_item->>'medicao_laboratorio_id')::uuid
          and m.status = 'aprovada'
          and m.escopo = 'horaria'
          and m.etapa = 'origem'
          and m.terminal_id = new.terminal_id
          and m.produto_id = v_componente.componente_produto_id
          and m.data_hora_medicao <= v_momento
          and m.validade_ate >= v_momento;
      else
        select * into v_medicao
        from public.temp_e_dens m
        where m.status = 'aprovada'
          and m.escopo = 'horaria'
          and m.etapa = 'origem'
          and m.terminal_id = new.terminal_id
          and m.produto_id = v_componente.componente_produto_id
          and m.data_hora_medicao <= v_momento
          and m.validade_ate >= v_momento
        order by m.data_hora_medicao desc, m.created_at desc
        limit 1;
      end if;

      if not found then
        raise exception 'Nenhuma medição horária válida foi encontrada para o componente %.',
          (select coalesce(p.nome_dois, p.nome) from public.produtos p where p.id = v_componente.componente_produto_id);
      end if;
    end if;

    v_fator := v_medicao.fator_correcao;
    v_volume_amb := round(v_total_amb * v_componente.percentual / 100, 3);
    v_volume_20 := round(v_volume_amb * v_fator, 3);

    select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
           coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
    into v_saldo_amb, v_saldo_20
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_tanque.id;

    if v_saldo_amb - v_volume_amb < v_tanque.lastro then
      raise exception 'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
        v_tanque.referencia, greatest(v_saldo_amb - v_tanque.lastro, 0), v_volume_amb;
    end if;
    if v_saldo_20 - v_volume_20 < 0 then
      raise exception 'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
        v_tanque.referencia, v_saldo_20, v_volume_20;
    end if;

    v_snapshot := v_snapshot || jsonb_build_array(jsonb_build_object(
      'composicao_id', v_composicao.id,
      'produto_id', v_componente.componente_produto_id,
      'tanque_id', v_tanque.id,
      'percentual', v_componente.percentual,
      'ordem', v_componente.ordem,
      'medicao_laboratorio_id', v_medicao.id,
      'fator_correcao', v_fator,
      'densidade_20c', case when v_tipo_ordem = 'venda'
        then null else v_medicao.densidade_20c end,
      'volume_ambiente', v_volume_amb,
      'volume_20', v_volume_20,
      'criterio_conversao', case when v_tipo_ordem = 'venda'
        then 'medicao_produto_comercial_provisoria'
        else 'medicao_componente' end
    ));
  end loop;

  new.componentes_estoque := v_snapshot;
  return new;
end;
$$;

revoke all on function public.preparar_componentes_separados_certificado() from public;

notify pgrst, 'reload schema';
