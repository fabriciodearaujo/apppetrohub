-- Compra e venda continuam usando exclusivamente a medição oficial do
-- laboratório. Transferências/outros recebem as três leituras diretamente no
-- certificado e têm densidade a 20 °C e FCV recalculados pelo banco.

create or replace function public.aplicar_medicao_laboratorio_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medicao public.temp_e_dens%rowtype;
  v_ordem public.ordens%rowtype;
  v_movimentacao public.movimentacoes%rowtype;
  v_produto_id uuid;
  v_alcool boolean := false;
  v_densidade numeric;
  v_alpha numeric;
begin
  if new.status = 'cancelada' then
    return new;
  end if;

  if new.ordem_id is null or new.movimentacao_id is null then
    raise exception 'O certificado precisa estar vinculado a uma ordem e movimentação.';
  end if;

  select * into v_ordem
  from public.ordens
  where id = new.ordem_id;
  if not found then
    raise exception 'Ordem não encontrada para emitir o certificado.';
  end if;

  select * into v_movimentacao
  from public.movimentacoes
  where id = new.movimentacao_id
    and ordem_id = new.ordem_id;
  if not found then
    raise exception 'Movimentação não encontrada para emitir o certificado.';
  end if;

  -- O fluxo comercial permanece protegido: valores enviados pela tela nunca
  -- substituem a medição aprovada pelo laboratório.
  if v_ordem.tipo in ('compra', 'venda') then
    select * into v_medicao
    from public.buscar_medicao_laboratorio(
      new.ordem_id,
      new.movimentacao_id,
      new.tipo_analise,
      coalesce(new.data_criacao, now())
    );

    if not found then
      raise exception
        'Nenhuma medição laboratorial válida foi encontrada para este produto, terminal e operação.';
    end if;

    new.medicao_laboratorio_id := v_medicao.id;
    new.temperatura_amostra := v_medicao.temp_amostra;
    new.densidade_observada := v_medicao.densid_obs;
    new.temperatura_ct := v_medicao.temp_ct;
    new.densidade_20c := v_medicao.densidade_20c;
    new.fator_correcao := v_medicao.fator_correcao;
  else
    if new.temperatura_amostra is null
      or new.densidade_observada is null
      or new.densidade_observada <= 0
      or new.temperatura_ct is null then
      raise exception
        'Informe temperatura da amostra, densidade observada e temperatura do CT para a transferência.';
    end if;

    new.medicao_laboratorio_id := null;
    v_produto_id := coalesce(new.produto_id, v_movimentacao.produto_id);
    if v_produto_id is null then
      raise exception 'O certificado da transferência precisa ter um produto.';
    end if;

    v_densidade := case
      when new.densidade_observada < 10 then new.densidade_observada * 1000
      else new.densidade_observada
    end;
    new.densidade_observada := v_densidade;

    select coalesce(tabela_alcool, false)
    into v_alcool
    from public.produtos
    where id = v_produto_id;

    if v_alcool then
      select t.densid_vinte into new.densidade_20c
      from public.lookup_tcd_alcool(new.temperatura_amostra, v_densidade) t;
    else
      select t.densid_vinte into new.densidade_20c
      from public.lookup_tcd_petroleo(new.temperatura_amostra, v_densidade) t;
    end if;

    -- Mantém o mesmo fallback já usado pelo composable de conversão quando o
    -- ponto informado não estiver coberto pela tabela carregada.
    if new.densidade_20c is null then
      v_alpha := case when v_densidade < 780 then 0.0011 else 0.0009 end;
      new.densidade_20c := round(
        v_densidade * (1 + v_alpha * (new.temperatura_amostra - 20)),
        1
      );
    end if;

    if v_alcool then
      select t.fcv into new.fator_correcao
      from public.lookup_tcv_alcool(new.temperatura_ct, new.densidade_20c) t;
    else
      select t.fcv into new.fator_correcao
      from public.lookup_tcv_petroleo(new.temperatura_ct, new.densidade_20c) t;
    end if;

    if new.fator_correcao is null or new.fator_correcao <= 0 then
      v_alpha := case when new.densidade_20c < 780 then 0.0011 else 0.0009 end;
      new.fator_correcao := round(
        greatest(0.95, least(1.05, 1 - v_alpha * (new.temperatura_ct - 20))),
        4
      );
    end if;
  end if;

  if new.densidade_20c is null or new.fator_correcao is null
    or new.fator_correcao <= 0 then
    raise exception 'Não foi possível calcular a conversão da análise.';
  end if;

  if new.tipo_analise = 'destino' and new.destino_ambiente is not null then
    new.destino_20c := round(new.destino_ambiente * new.fator_correcao);
  elsif new.tipo_analise = 'origem' and new.origem_ambiente is not null then
    new.origem_20c := round(new.origem_ambiente * new.fator_correcao);
  end if;

  return new;
end;
$$;

revoke all on function public.aplicar_medicao_laboratorio_certificado() from public;

comment on function public.aplicar_medicao_laboratorio_certificado() is
  'Exige laboratório em compra/venda e calcula a análise informada na ordem para transferência/outros.';

notify pgrst, 'reload schema';
