-- Avança ou devolve várias ordens em uma única transação. Reutiliza a função
-- individual para preservar todas as validações de certificado, tanque e etapa.

create or replace function public.atualizar_status_ordens_circuito(
  p_ordem_ids uuid[],
  p_acao text default 'avancar'
)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_ordem record;
  v_status_atual text;
  v_novo_status text;
  v_total integer := 0;
  v_erro text;
begin
  if auth.uid() is null or not public.usuario_ativo() then
    raise exception 'É necessário um usuário ativo para atualizar as ordens.';
  end if;
  if p_acao not in ('avancar', 'programado') then
    raise exception 'Ação em lote inválida.';
  end if;
  if coalesce(cardinality(p_ordem_ids), 0) = 0 then
    raise exception 'Selecione ao menos uma ordem.';
  end if;
  if cardinality(p_ordem_ids) > 100 then
    raise exception 'Selecione no máximo 100 ordens por vez.';
  end if;

  for v_ordem in
    select o.*
    from public.ordens o
    join (
      select distinct item.id
      from unnest(p_ordem_ids) as item(id)
      where item.id is not null
    ) escolhida on escolhida.id = o.id
    order by o.id
  loop
    v_status_atual := case
      when v_ordem.tipo = 'compra'
        or (v_ordem.terminal_id_orig is null and v_ordem.terminal_id_dest is not null)
        then coalesce(v_ordem.status_term_dest, '1')
      else coalesce(v_ordem.status_term_orig, '1')
    end;

    if p_acao = 'avancar' then
      if v_status_atual::integer >= 4 then
        raise exception 'Ordem #% já está liberada.', coalesce(v_ordem.n_controle::text, v_ordem.id::text);
      end if;
      v_novo_status := (v_status_atual::integer + 1)::text;
    else
      if v_status_atual not in ('2', '3') then
        raise exception 'Ordem #% não está em fila ou em operação.', coalesce(v_ordem.n_controle::text, v_ordem.id::text);
      end if;
      v_novo_status := '1';
    end if;

    begin
      perform public.atualizar_status_ordem_circuito(v_ordem.id, v_novo_status);
    exception when others then
      get stacked diagnostics v_erro = message_text;
      raise exception 'Ordem #%: %', coalesce(v_ordem.n_controle::text, v_ordem.id::text), v_erro;
    end;
    v_total := v_total + 1;
  end loop;

  if v_total <> (
    select count(distinct item.id)
    from unnest(p_ordem_ids) as item(id)
    where item.id is not null
  ) then
    raise exception 'Uma ou mais ordens selecionadas não foram encontradas ou não estão acessíveis.';
  end if;

  return v_total;
end;
$$;

revoke all on function public.atualizar_status_ordens_circuito(uuid[], text) from public;
grant execute on function public.atualizar_status_ordens_circuito(uuid[], text) to authenticated;

comment on function public.atualizar_status_ordens_circuito(uuid[], text) is
  'Atualiza até 100 ordens atomicamente, preservando as validações do avanço individual.';

notify pgrst, 'reload schema';
