-- O certificado passa a ser somente cancelável: o registro permanece para
-- auditoria e o estorno do estoque/circuito ocorre na mesma transação.

alter table public.ordens_analises
  add column if not exists cancelada_em timestamptz,
  add column if not exists cancelada_por uuid references public.usuarios (id) on delete set null,
  add column if not exists motivo_cancelamento text;

comment on column public.ordens_analises.cancelada_em is
  'Data e hora em que o certificado foi cancelado.';
comment on column public.ordens_analises.cancelada_por is
  'Usuário autenticado que cancelou o certificado.';
comment on column public.ordens_analises.motivo_cancelamento is
  'Justificativa obrigatória do cancelamento e estorno.';

create or replace function public.auditar_cancelamento_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_tem_estoque boolean := false;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
begin
  if tg_op = 'INSERT' then
    if new.status = 'cancelada' then
      raise exception 'Um certificado não pode ser criado já cancelado.';
    end if;
    return new;
  end if;

  if old.status = 'cancelada' then
    raise exception 'Um certificado cancelado é imutável e deve permanecer no histórico.';
  end if;

  if new.status <> 'cancelada' then
    new.cancelada_em := null;
    new.cancelada_por := null;
    new.motivo_cancelamento := null;
    return new;
  end if;

  if current_setting('petrohub.cancelamento_certificado', true) is distinct from new.id::text then
    raise exception 'Use a ação Cancelar certificado para realizar o estorno corretamente.';
  end if;

  new.motivo_cancelamento := nullif(btrim(new.motivo_cancelamento), '');
  if new.motivo_cancelamento is null or length(new.motivo_cancelamento) < 5 then
    raise exception 'Informe um motivo de cancelamento com pelo menos 5 caracteres.';
  end if;

  new.cancelada_por := auth.uid();
  new.cancelada_em := clock_timestamp();

  if new.cancelada_por is null then
    raise exception 'Não foi possível identificar o usuário responsável pelo cancelamento.';
  end if;

  if old.tanque_id is null then
    return new;
  end if;

  select exists (
    select 1
    from public.movimentacoes_tanque mt
    where mt.analise_id = old.id
  ) into v_tem_estoque;

  -- Certificados legados sem lançamento físico podem ser cancelados sem
  -- projeção. Se há lançamento, o saldo resultante do estorno é validado.
  if not v_tem_estoque then
    return new;
  end if;

  select * into v_tanque
  from public.tanques
  where id = old.tanque_id
  for update;

  if not found then
    raise exception 'O tanque vinculado ao certificado não foi encontrado.';
  end if;

  select
    coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
    coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_saldo_ambiente, v_saldo_vinte
  from public.movimentacoes_tanque mt
  where mt.tanque_id = old.tanque_id
    and mt.analise_id is distinct from old.id;

  if old.tipo_analise = 'origem' then
    -- Cancelar uma saída devolve produto ao tanque.
    if v_saldo_ambiente > v_tanque.capacidade then
      raise exception
        'O cancelamento excederia a capacidade do tanque %. Saldo resultante: % L; capacidade: % L.',
        v_tanque.referencia,
        v_saldo_ambiente,
        v_tanque.capacidade;
    end if;
  else
    -- Cancelar uma entrada retira do saldo o produto que havia sido recebido.
    if v_saldo_ambiente < 0 or v_saldo_vinte < 0 then
      raise exception
        'O certificado não pode ser cancelado porque seu volume já foi consumido pelo estoque do tanque %.',
        v_tanque.referencia;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.auditar_cancelamento_certificado() from public;

drop trigger if exists ordens_analises_auditar_cancelamento
  on public.ordens_analises;

create trigger ordens_analises_auditar_cancelamento
before insert or update of status, motivo_cancelamento
on public.ordens_analises
for each row
execute function public.auditar_cancelamento_certificado();

create or replace function public.bloquear_exclusao_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception 'Certificados não podem ser excluídos. Cancele o certificado para preservar a auditoria.';
end;
$$;

revoke all on function public.bloquear_exclusao_certificado() from public;

drop trigger if exists ordens_analises_reabrir_movimentacoes
  on public.ordens_analises;
drop function if exists public.reabrir_movimentacoes_certificado_excluido();

drop trigger if exists ordens_analises_bloquear_exclusao
  on public.ordens_analises;

create trigger ordens_analises_bloquear_exclusao
before delete on public.ordens_analises
for each row
execute function public.bloquear_exclusao_certificado();

create or replace function public.cancelar_certificado(
  p_analise_id uuid,
  p_motivo text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_analise public.ordens_analises%rowtype;
  v_ordem public.ordens%rowtype;
  v_status_reabertura text;
begin
  select * into v_analise
  from public.ordens_analises
  where id = p_analise_id
  for update;

  if not found then
    raise exception 'Certificado não encontrado.';
  end if;

  if v_analise.status = 'cancelada' then
    raise exception 'Este certificado já está cancelado.';
  end if;

  if nullif(btrim(p_motivo), '') is null or length(btrim(p_motivo)) < 5 then
    raise exception 'Informe um motivo de cancelamento com pelo menos 5 caracteres.';
  end if;

  perform set_config('petrohub.cancelamento_certificado', p_analise_id::text, true);

  update public.ordens_analises
  set status = 'cancelada',
      motivo_cancelamento = btrim(p_motivo)
  where id = p_analise_id;

  if v_analise.ordem_id is null then
    return;
  end if;

  select * into v_ordem
  from public.ordens
  where id = v_analise.ordem_id
  for update;

  if not found then
    return;
  end if;

  if v_analise.tipo_analise = 'destino' then
    v_status_reabertura := case
      when v_ordem.status_term_dest = '4' then '3'
      else coalesce(v_ordem.status_term_dest, '1')
    end;

    update public.ordens
    set status_term_dest = v_status_reabertura
    where id = v_ordem.id;

    update public.movimentacoes
    set status_circuito_dest = v_status_reabertura
    where ordem_id = v_analise.ordem_id
      and (
        (v_analise.produto_id is not null and produto_id = v_analise.produto_id)
        or (v_analise.produto_id is null and id = v_analise.movimentacao_id)
      );
  else
    v_status_reabertura := case
      when v_ordem.status_term_orig = '4' then '3'
      else coalesce(v_ordem.status_term_orig, '1')
    end;

    update public.ordens
    set status_term_orig = v_status_reabertura
    where id = v_ordem.id;

    update public.movimentacoes
    set status_circuito_orig = v_status_reabertura
    where ordem_id = v_analise.ordem_id
      and (
        (v_analise.produto_id is not null and produto_id = v_analise.produto_id)
        or (v_analise.produto_id is null and id = v_analise.movimentacao_id)
      );
  end if;
end;
$$;

revoke all on function public.cancelar_certificado(uuid, text) from public;
grant execute on function public.cancelar_certificado(uuid, text) to authenticated;

-- Ao liberar uma ordem, os movimentos que já tiveram certificado permanecem
-- finalizados (5); os demais acompanham o status operacional da ordem.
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
    set status_circuito_dest = case
      when p_novo_status = '4' and status_circuito_dest = '5' then '5'
      else p_novo_status
    end
    where ordem_id = p_ordem_id;
  else
    update public.ordens
    set status_term_orig = p_novo_status,
        posicao_fila = case when p_novo_status = '2' then now() else null end
    where id = p_ordem_id;

    update public.movimentacoes
    set status_circuito_orig = case
      when p_novo_status = '4' and status_circuito_orig = '5' then '5'
      else p_novo_status
    end
    where ordem_id = p_ordem_id;
  end if;

  return p_novo_status;
end;
$$;

revoke all on function public.atualizar_status_ordem_circuito(uuid, text) from public;
grant execute on function public.atualizar_status_ordem_circuito(uuid, text) to authenticated;

