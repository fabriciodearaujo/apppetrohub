-- Compra/entrada percorre o lado de destino do circuito. Venda/saída e demais
-- operações percorrem o lado de origem. O avanço é atômico e a liberação de
-- compra/venda exige certificado ativo com tanque para cada produto/movimento.

create or replace function public.validar_lado_ordem_comercial()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.tipo = 'compra'
    and (new.terminal_id_dest is null or new.terminal_id_orig is not null) then
    raise exception 'Compra deve possuir somente terminal de destino.';
  end if;

  if new.tipo = 'venda'
    and (new.terminal_id_orig is null or new.terminal_id_dest is not null) then
    raise exception 'Venda deve possuir somente terminal de origem.';
  end if;

  return new;
end;
$$;

drop trigger if exists ordens_validar_lado_comercial on public.ordens;
create trigger ordens_validar_lado_comercial
before insert or update of tipo, terminal_id_orig, terminal_id_dest
on public.ordens
for each row execute function public.validar_lado_ordem_comercial();

-- Corrige compras existentes criadas antes da separação do circuito por lado.
update public.ordens
set status_term_dest = status_term_orig,
    status_term_orig = '1'
where tipo = 'compra'
  and terminal_id_orig is null
  and terminal_id_dest is not null
  and status_term_dest = '1'
  and status_term_orig <> '1';

update public.movimentacoes m
set status_circuito_dest = case
      when m.status_circuito_dest = '5' then '5'
      else coalesce(m.status_circuito_orig, '1')
    end,
    status_circuito_orig = '1'
from public.ordens o
where o.id = m.ordem_id
  and o.tipo = 'compra'
  and o.terminal_id_orig is null
  and o.terminal_id_dest is not null
  and coalesce(m.status_circuito_orig, '1') <> '1';

create or replace function public.atualizar_status_ordem_circuito(
  p_ordem_id uuid,
  p_novo_status text
)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_ordem public.ordens%rowtype;
  v_entrada boolean;
  v_status_atual text;
begin
  if p_novo_status not in ('1', '2', '3', '4') then
    raise exception 'Status de circuito inválido.';
  end if;

  select * into v_ordem
  from public.ordens
  where id = p_ordem_id
  for update;

  if not found then
    raise exception 'Ordem não encontrada.';
  end if;

  v_entrada := v_ordem.tipo = 'compra'
    or (v_ordem.terminal_id_orig is null and v_ordem.terminal_id_dest is not null);
  v_status_atual := case
    when v_entrada then v_ordem.status_term_dest
    else v_ordem.status_term_orig
  end;

  if p_novo_status = '1' then
    if v_status_atual not in ('2', '3') then
      raise exception 'Somente ordens em fila ou em operação podem voltar para programado.';
    end if;
  elsif p_novo_status::integer <> coalesce(v_status_atual, '1')::integer + 1 then
    raise exception 'A ordem deve avançar uma etapa por vez.';
  end if;

  if p_novo_status = '4' and v_ordem.tipo in ('compra', 'venda') then
    if exists (
      select 1
      from public.movimentacoes m
      where m.ordem_id = p_ordem_id
        and (
          (v_entrada and (m.tipo_mov = 'entrada' or m.tipo_mov_dest = 'entrada'))
          or (not v_entrada and (m.tipo_mov = 'saida' or m.tipo_mov_orig = 'saida'))
        )
        and not exists (
          select 1
          from public.ordens_analises a
          where a.ordem_id = p_ordem_id
            and a.tipo_analise = case when v_entrada then 'destino' else 'origem' end
            and a.status <> 'cancelada'
            and a.tanque_id is not null
            and (
              a.movimentacao_id = m.id
              or (m.produto_id is not null and a.produto_id = m.produto_id)
            )
        )
    ) then
      raise exception 'Emita o certificado e registre o tanque antes de liberar a ordem.';
    end if;
  end if;

  if v_entrada then
    update public.ordens
    set status_term_dest = p_novo_status,
        posicao_fila = case when p_novo_status = '2' then now() else null end
    where id = p_ordem_id;

    update public.movimentacoes
    set status_circuito_dest = p_novo_status
    where ordem_id = p_ordem_id;
  else
    update public.ordens
    set status_term_orig = p_novo_status,
        posicao_fila = case when p_novo_status = '2' then now() else null end
    where id = p_ordem_id;

    update public.movimentacoes
    set status_circuito_orig = p_novo_status
    where ordem_id = p_ordem_id;
  end if;

  return p_novo_status;
end;
$$;

revoke all on function public.atualizar_status_ordem_circuito(uuid, text) from public;
grant execute on function public.atualizar_status_ordem_circuito(uuid, text) to authenticated;
