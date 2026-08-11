-- Protege o livro físico contra alterações diretas em lançamentos derivados e
-- valida capacidade, lastro e saldo nas movimentações avulsas e de bombeio.

alter table public.movimentacoes_tanque
  drop constraint if exists movimentacoes_tanque_uma_origem_check;

alter table public.movimentacoes_tanque
  add constraint movimentacoes_tanque_uma_origem_check
  check (num_nonnulls(analise_id, cacl_id, bombeio_id) <= 1);

create or replace function public.validar_livro_estoque()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_row public.movimentacoes_tanque%rowtype;
  v_tanque public.tanques%rowtype;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
  v_projetado_ambiente numeric := 0;
  v_projetado_vinte numeric := 0;
  v_delta_ambiente numeric := 0;
  v_delta_vinte numeric := 0;
  v_origem_derivada boolean := false;
  v_autorizado boolean := false;
begin
  if tg_op = 'DELETE' then
    v_row := old;
  else
    v_row := new;
  end if;

  v_origem_derivada := num_nonnulls(v_row.analise_id, v_row.cacl_id, v_row.bombeio_id) > 0;
  v_autorizado := current_user in ('postgres', 'supabase_admin')
    or (v_row.analise_id is not null
      and current_setting('petrohub.cancelamento_certificado', true) = v_row.analise_id::text)
    or (v_row.cacl_id is not null
      and current_setting('petrohub.cacl', true) = v_row.cacl_id::text)
    or (v_row.bombeio_id is not null
      and current_setting('petrohub.bombeio', true) = v_row.bombeio_id::text);

  if v_origem_derivada and not v_autorizado then
    if tg_op = 'INSERT' then
      raise exception 'Lançamentos derivados devem ser criados pelo fluxo de certificado, CACL ou bombeio.';
    elsif tg_op = 'UPDATE' then
      raise exception 'Este lançamento é controlado pela sua origem e não pode ser alterado manualmente.';
    else
      raise exception 'Este lançamento é controlado pela sua origem. Cancele o certificado, CACL ou bombeio correspondente.';
    end if;
  end if;

  -- O CACL representa a medição física observada e pode legitimamente
  -- reconciliar um tanque para fora dos limites cadastrais. Seus lançamentos
  -- continuam protegidos, mas não recebem a trava operacional abaixo.
  if v_row.cacl_id is not null then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if tg_op <> 'DELETE' then
    if new.entrada_amb < 0 or new.entrada_vinte < 0
      or new.saida_amb < 0 or new.saida_vinte < 0 then
      raise exception 'Os volumes da movimentação não podem ser negativos.';
    end if;

    if (new.entrada_amb > 0 or new.entrada_vinte > 0)
      and (new.saida_amb > 0 or new.saida_vinte > 0) then
      raise exception 'Uma movimentação não pode ser entrada e saída ao mesmo tempo.';
    end if;

    if new.entrada_amb + new.entrada_vinte + new.saida_amb + new.saida_vinte <= 0 then
      raise exception 'Informe um volume maior que zero para a movimentação.';
    end if;
  end if;

  select * into v_tanque
  from public.tanques
  where id = v_row.tanque_id
  for update;

  if not found then
    raise exception 'Tanque da movimentação não encontrado.';
  end if;

  if tg_op <> 'DELETE' then
    if v_tanque.status <> 'Em operação' then
      raise exception 'O tanque precisa estar em operação para receber uma movimentação.';
    end if;

    if v_tanque.produto_id is null or new.produto_id is distinct from v_tanque.produto_id then
      raise exception 'O produto da movimentação é diferente do produto cadastrado no tanque.';
    end if;

    if v_tanque.terminal_id is null or new.terminal_id is distinct from v_tanque.terminal_id then
      raise exception 'O terminal da movimentação é diferente do terminal cadastrado no tanque.';
    end if;
  end if;

  select
    coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
    coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_saldo_ambiente, v_saldo_vinte
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_row.tanque_id
    and mt.id is distinct from v_row.id;

  if tg_op = 'DELETE' then
    -- O saldo consultado já representa o estado final após a exclusão.
    v_projetado_ambiente := v_saldo_ambiente;
    v_projetado_vinte := v_saldo_vinte;

    if old.entrada_amb > old.saida_amb
      and (v_projetado_ambiente < 0 or v_projetado_vinte < 0) then
      raise exception 'A movimentação não pode ser excluída porque seu volume já foi consumido.';
    end if;

    if old.saida_amb > old.entrada_amb
      and v_projetado_ambiente > v_tanque.capacidade then
      raise exception 'A exclusão ultrapassaria a capacidade do tanque %.', v_tanque.referencia;
    end if;

    return old;
  end if;

  v_delta_ambiente := new.entrada_amb - new.saida_amb;
  v_delta_vinte := new.entrada_vinte - new.saida_vinte;
  v_projetado_ambiente := v_saldo_ambiente + v_delta_ambiente;
  v_projetado_vinte := v_saldo_vinte + v_delta_vinte;

  if v_delta_ambiente > 0 and v_projetado_ambiente > v_tanque.capacidade then
    raise exception
      'Capacidade insuficiente no tanque %. Espaço livre: % L; entrada solicitada: % L.',
      v_tanque.referencia,
      greatest(v_tanque.capacidade - v_saldo_ambiente, 0),
      v_delta_ambiente;
  end if;

  if v_delta_ambiente < 0 and v_projetado_ambiente < v_tanque.lastro then
    raise exception
      'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
      v_tanque.referencia,
      greatest(v_saldo_ambiente - v_tanque.lastro, 0),
      abs(v_delta_ambiente);
  end if;

  if v_delta_vinte < 0 and v_projetado_vinte < 0 then
    raise exception
      'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
      v_tanque.referencia,
      v_saldo_vinte,
      abs(v_delta_vinte);
  end if;

  return new;
end;
$$;

drop trigger if exists movimentacoes_tanque_validar_livro
  on public.movimentacoes_tanque;

create trigger movimentacoes_tanque_validar_livro
before insert or update or delete on public.movimentacoes_tanque
for each row
execute function public.validar_livro_estoque();

-- Envolve as funções de CACL existentes para autorizar somente a própria
-- reconciliação a substituir ou remover seus lançamentos derivados.
alter function public.emitir_cacl_reconciliado(uuid)
  rename to emitir_cacl_reconciliado_impl;
alter function public.cancelar_cacl_reconciliado(uuid)
  rename to cancelar_cacl_reconciliado_impl;

revoke all on function public.emitir_cacl_reconciliado_impl(uuid) from public;
revoke all on function public.emitir_cacl_reconciliado_impl(uuid) from authenticated;
revoke all on function public.cancelar_cacl_reconciliado_impl(uuid) from public;
revoke all on function public.cancelar_cacl_reconciliado_impl(uuid) from authenticated;

create function public.emitir_cacl_reconciliado(p_cacl_id uuid)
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
begin
  perform set_config('petrohub.cacl', p_cacl_id::text, true);
  return query
  select * from public.emitir_cacl_reconciliado_impl(p_cacl_id);
end;
$$;

create function public.cancelar_cacl_reconciliado(p_cacl_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform set_config('petrohub.cacl', p_cacl_id::text, true);
  perform public.cancelar_cacl_reconciliado_impl(p_cacl_id);
end;
$$;

revoke all on function public.emitir_cacl_reconciliado(uuid) from public;
revoke all on function public.cancelar_cacl_reconciliado(uuid) from public;
grant execute on function public.emitir_cacl_reconciliado(uuid) to authenticated;
grant execute on function public.cancelar_cacl_reconciliado(uuid) to authenticated;

create or replace function public.sincronizar_movimentacoes_bombeio(
  p_bombeio_id uuid,
  p_cotas jsonb,
  p_volume_total numeric
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_bombeio public.bombeios%rowtype;
  v_item jsonb;
  v_empresa_id uuid;
  v_volume numeric;
  v_total_cotas numeric := 0;
  v_quantidade integer := 0;
begin
  select * into v_bombeio
  from public.bombeios
  where id = p_bombeio_id
  for update;

  if not found then
    raise exception 'Bombeio não encontrado.';
  end if;

  if v_bombeio.tanque_id is null or v_bombeio.terminal_id is null then
    raise exception 'Informe tanque e terminal no bombeio.';
  end if;

  perform set_config('petrohub.bombeio', p_bombeio_id::text, true);

  delete from public.movimentacoes_tanque
  where bombeio_id = p_bombeio_id;

  if not v_bombeio.rateio then
    return;
  end if;

  if p_volume_total is null or p_volume_total <= 0 then
    raise exception 'Informe o volume total do bombeio.';
  end if;

  for v_item in
    select value from jsonb_array_elements(coalesce(p_cotas, '[]'::jsonb))
  loop
    v_volume := nullif(v_item->>'volume', '')::numeric;
    if v_volume is null or v_volume <= 0 then
      continue;
    end if;

    v_empresa_id := nullif(v_item->>'empresa_id', '')::uuid;
    v_total_cotas := v_total_cotas + v_volume;
    v_quantidade := v_quantidade + 1;

    insert into public.movimentacoes_tanque (
      tanque_id,
      produto_id,
      empresa_id,
      terminal_id,
      bombeio_id,
      data_mov,
      tipo_mov,
      descricao,
      entrada_amb,
      entrada_vinte
    ) values (
      v_bombeio.tanque_id,
      (select t.produto_id from public.tanques t where t.id = v_bombeio.tanque_id),
      coalesce(v_empresa_id, v_bombeio.empresa_id),
      v_bombeio.terminal_id,
      p_bombeio_id,
      (v_bombeio.data + time '12:00:00') at time zone 'America/Sao_Paulo',
      'bombeio',
      'Cota bombeio #' || coalesce(v_bombeio.num_controle::text, p_bombeio_id::text),
      v_volume,
      v_volume
    );
  end loop;

  if v_quantidade = 0 then
    v_total_cotas := p_volume_total;
    insert into public.movimentacoes_tanque (
      tanque_id,
      produto_id,
      empresa_id,
      terminal_id,
      bombeio_id,
      data_mov,
      tipo_mov,
      descricao,
      entrada_amb,
      entrada_vinte
    ) values (
      v_bombeio.tanque_id,
      (select t.produto_id from public.tanques t where t.id = v_bombeio.tanque_id),
      v_bombeio.empresa_id,
      v_bombeio.terminal_id,
      p_bombeio_id,
      (v_bombeio.data + time '12:00:00') at time zone 'America/Sao_Paulo',
      'bombeio',
      'Bombeio #' || coalesce(v_bombeio.num_controle::text, p_bombeio_id::text),
      p_volume_total,
      p_volume_total
    );
  end if;

  if abs(v_total_cotas - p_volume_total) > 0.5 then
    raise exception
      'A soma das cotas (% L) deve ser igual ao volume total do bombeio (% L).',
      v_total_cotas,
      p_volume_total;
  end if;
end;
$$;

revoke all on function public.sincronizar_movimentacoes_bombeio(uuid, jsonb, numeric) from public;
grant execute on function public.sincronizar_movimentacoes_bombeio(uuid, jsonb, numeric) to authenticated;
