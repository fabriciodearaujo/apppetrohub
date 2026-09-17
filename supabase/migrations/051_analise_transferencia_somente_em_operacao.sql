-- Transferências/outros recebem os dados da análise na própria ordem, mas
-- somente durante a etapa operacional. A criação permanece sem dados de
-- temperatura/densidade e a ordem não pode ser liberada sem a análise.

create or replace function public.validar_etapa_analise_transferencia()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tipo text;
  v_status text;
begin
  if new.status = 'cancelada' or new.ordem_id is null then
    return new;
  end if;

  select o.tipo,
    case
      when o.tipo = 'compra'
        or (o.terminal_id_orig is null and o.terminal_id_dest is not null)
        then o.status_term_dest
      else o.status_term_orig
    end
  into v_tipo, v_status
  from public.ordens o
  where o.id = new.ordem_id;

  if not found then
    raise exception 'Ordem não encontrada para emitir a análise.';
  end if;

  if v_tipo not in ('compra', 'venda') and coalesce(v_status, '1') <> '3' then
    raise exception
      'A análise da transferência só pode ser emitida quando a ordem estiver Em operação.';
  end if;

  return new;
end;
$$;

drop trigger if exists ordens_analises_validar_etapa_transferencia
  on public.ordens_analises;
create trigger ordens_analises_validar_etapa_transferencia
before insert on public.ordens_analises
for each row execute function public.validar_etapa_analise_transferencia();

revoke all on function public.validar_etapa_analise_transferencia() from public;

create or replace function public.validar_liberacao_transferencia_com_analise()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_entrada boolean;
  v_status_anterior text;
  v_status_novo text;
begin
  if new.tipo in ('compra', 'venda') then
    return new;
  end if;

  v_entrada := new.terminal_id_orig is null and new.terminal_id_dest is not null;
  v_status_anterior := case
    when v_entrada then old.status_term_dest
    else old.status_term_orig
  end;
  v_status_novo := case
    when v_entrada then new.status_term_dest
    else new.status_term_orig
  end;

  if coalesce(v_status_anterior, '1') = '3' and v_status_novo = '4'
    and exists (
      select 1
      from public.movimentacoes m
      where m.ordem_id = new.id
        and (
          (v_entrada and (m.tipo_mov = 'entrada' or m.tipo_mov_dest = 'entrada'))
          or (not v_entrada and (m.tipo_mov = 'saida' or m.tipo_mov_orig = 'saida'))
        )
        and not exists (
          select 1
          from public.ordens_analises a
          where a.ordem_id = new.id
            and a.tipo_analise = case when v_entrada then 'destino' else 'origem' end
            and a.status <> 'cancelada'
            and a.tanque_id is not null
            and (
              a.movimentacao_id = m.id
              or (m.produto_id is not null and a.produto_id = m.produto_id)
            )
        )
    ) then
    raise exception
      'Emita a análise da transferência e registre o tanque antes de liberar a ordem.';
  end if;

  return new;
end;
$$;

drop trigger if exists ordens_validar_liberacao_transferencia
  on public.ordens;
create trigger ordens_validar_liberacao_transferencia
before update of status_term_orig, status_term_dest on public.ordens
for each row execute function public.validar_liberacao_transferencia_com_analise();

revoke all on function public.validar_liberacao_transferencia_com_analise() from public;

comment on function public.validar_etapa_analise_transferencia() is
  'Permite emitir análise de transferência/outro somente quando a ordem está Em operação.';
comment on function public.validar_liberacao_transferencia_com_analise() is
  'Impede liberar transferência/outro sem análise e tanque registrados.';

notify pgrst, 'reload schema';
