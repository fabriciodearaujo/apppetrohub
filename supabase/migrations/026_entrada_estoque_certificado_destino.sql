-- Generaliza a movimentação física do certificado: origem baixa o tanque;
-- destino (compra/descarga) acrescenta o volume apurado ao tanque selecionado.

comment on column public.ordens_analises.tanque_id is
  'Tanque físico movimentado pela apuração: origem para saída e destino para entrada.';

create or replace function public.sincronizar_saida_certificado_tanque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_mov public.movimentacoes%rowtype;
  v_total_referencia numeric := 0;
  v_total_ambiente numeric := 0;
  v_total_vinte numeric := 0;
  v_referencia numeric := 0;
  v_ambiente numeric := 0;
  v_vinte numeric := 0;
  v_ambiente_distribuido numeric := 0;
  v_vinte_distribuido numeric := 0;
  v_quantidade integer := 0;
  v_indice integer := 0;
  v_tipo_mov text;
begin
  if new.status = 'cancelada' then
    delete from public.movimentacoes_tanque
    where analise_id = new.id;

    if new.ordem_id is not null and new.tipo_analise = 'origem' then
      update public.movimentacoes
      set status_circuito_orig = '4'
      where ordem_id = new.ordem_id
        and (
          (new.produto_id is not null and produto_id = new.produto_id)
          or (new.produto_id is null and id = new.movimentacao_id)
        );
    elsif new.ordem_id is not null and new.tipo_analise = 'destino' then
      update public.movimentacoes
      set status_circuito_dest = '4'
      where ordem_id = new.ordem_id
        and (
          (new.produto_id is not null and produto_id = new.produto_id)
          or (new.produto_id is null and id = new.movimentacao_id)
        );
    end if;
    return new;
  end if;

  if new.tipo_analise not in ('origem', 'destino')
    or new.tanque_id is null
    or new.ordem_id is null then
    return new;
  end if;

  select * into v_tanque
  from public.tanques
  where id = new.tanque_id;

  if not found then
    raise exception 'Tanque não encontrado.';
  end if;

  if new.terminal_id is not null
    and v_tanque.terminal_id is distinct from new.terminal_id then
    raise exception 'O tanque selecionado não pertence ao terminal do certificado.';
  end if;

  if new.produto_id is not null
    and v_tanque.produto_id is not null
    and v_tanque.produto_id is distinct from new.produto_id then
    raise exception 'O produto do tanque é diferente do produto do certificado.';
  end if;

  select
    count(*),
    coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_quantidade, v_total_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id
    and (
      (new.produto_id is not null and m.produto_id = new.produto_id)
      or (new.produto_id is null and m.id = new.movimentacao_id)
    );

  if v_quantidade = 0 then
    raise exception 'Nenhuma movimentação foi encontrada para o certificado.';
  end if;

  if new.tipo_analise = 'origem' then
    v_total_ambiente := coalesce(new.origem_ambiente, v_total_referencia);
    v_total_vinte := coalesce(new.origem_20c, 0);
    v_tipo_mov := 'saida';
  else
    v_total_ambiente := coalesce(new.destino_ambiente, v_total_referencia);
    v_total_vinte := coalesce(new.destino_20c, 0);
    v_tipo_mov := 'entrada';
  end if;

  for v_mov in
    select m.*
    from public.movimentacoes m
    where m.ordem_id = new.ordem_id
      and (
        (new.produto_id is not null and m.produto_id = new.produto_id)
        or (new.produto_id is null and m.id = new.movimentacao_id)
      )
    order by m.n_compartimento nulls last, m.created_at, m.id
  loop
    v_indice := v_indice + 1;
    v_referencia := coalesce(v_mov.qtd_faturada, v_mov.saida_amb, v_mov.entrada_amb, 0);

    if v_indice = v_quantidade then
      v_ambiente := round(v_total_ambiente - v_ambiente_distribuido, 3);
      v_vinte := v_total_vinte - v_vinte_distribuido;
    elsif v_total_referencia > 0 then
      v_ambiente := round(v_total_ambiente * v_referencia / v_total_referencia, 3);
      v_vinte := round(v_total_vinte * v_referencia / v_total_referencia);
    else
      v_ambiente := 0;
      v_vinte := 0;
    end if;

    v_ambiente_distribuido := v_ambiente_distribuido + v_ambiente;
    v_vinte_distribuido := v_vinte_distribuido + v_vinte;

    if new.tipo_analise = 'origem' then
      update public.movimentacoes
      set status_circuito_orig = '5',
          saida_amb = v_ambiente,
          saida_vinte = v_vinte,
          qtd_faturada = v_referencia,
          data_carga = coalesce(data_carga, now())
      where id = v_mov.id;
    else
      update public.movimentacoes
      set status_circuito_dest = '5',
          entrada_amb = v_ambiente,
          entrada_vinte = v_vinte,
          data_descarga = coalesce(data_descarga, now())
      where id = v_mov.id;
    end if;

    insert into public.movimentacoes_tanque (
      tanque_id,
      produto_id,
      empresa_id,
      terminal_id,
      movimentacao_id,
      analise_id,
      data_mov,
      descricao,
      tipo_mov,
      cliente,
      entrada_amb,
      entrada_vinte,
      saida_amb,
      saida_vinte
    ) values (
      new.tanque_id,
      v_mov.produto_id,
      v_mov.empresa_id,
      v_tanque.terminal_id,
      v_mov.id,
      new.id,
      coalesce(new.created_at, now()),
      case
        when new.tipo_analise = 'origem' then 'Saída'
        else 'Entrada'
      end || ' por certificado #' || coalesce(new.numero_controle::text, new.id::text),
      v_tipo_mov,
      v_mov.cliente,
      case when new.tipo_analise = 'destino' then v_ambiente else 0 end,
      case when new.tipo_analise = 'destino' then v_vinte else 0 end,
      case when new.tipo_analise = 'origem' then v_ambiente else 0 end,
      case when new.tipo_analise = 'origem' then v_vinte else 0 end
    )
    on conflict (analise_id, movimentacao_id) where analise_id is not null
    do update set
      tanque_id = excluded.tanque_id,
      produto_id = excluded.produto_id,
      empresa_id = excluded.empresa_id,
      terminal_id = excluded.terminal_id,
      data_mov = excluded.data_mov,
      descricao = excluded.descricao,
      tipo_mov = excluded.tipo_mov,
      cliente = excluded.cliente,
      entrada_amb = excluded.entrada_amb,
      entrada_vinte = excluded.entrada_vinte,
      saida_amb = excluded.saida_amb,
      saida_vinte = excluded.saida_vinte;
  end loop;

  return new;
end;
$$;

revoke all on function public.sincronizar_saida_certificado_tanque() from public;
