-- Estoque de implantação informado em 08/10/2026 para a base Janaúba.
-- Saldo inicial não é entrada de compra nem consumo operacional.

alter table public.aditivo_lancamentos
  drop constraint if exists aditivo_lancamentos_tipo_check;
alter table public.aditivo_lancamentos
  add constraint aditivo_lancamentos_tipo_check
  check (tipo in ('saldo_inicial', 'entrada', 'consumo', 'estorno', 'ajuste'));

alter table public.aditivo_lancamentos
  drop constraint aditivo_lancamentos_sinal;
alter table public.aditivo_lancamentos
  add constraint aditivo_lancamentos_sinal check (
    (tipo in ('saldo_inicial', 'entrada', 'estorno') and quantidade_l > 0)
    or (tipo = 'consumo' and quantidade_l < 0)
    or tipo = 'ajuste'
  );

create unique index if not exists aditivo_lancamentos_saldo_inicial_unico_idx
  on public.aditivo_lancamentos (terminal_id, insumo_id)
  where tipo = 'saldo_inicial';

do $$
declare
  v_terminal_id uuid;
  v_insumo_gas_id uuid;
  v_insumo_dsl_id uuid;
  v_quantidade_bases integer;
  v_quantidade_saldos integer;
begin
  select count(*) into v_quantidade_bases
  from public.terminais
  where upper(btrim(nome)) = 'JANAÚBA' and ativo;
  if v_quantidade_bases <> 1 then
    raise exception 'É necessária exatamente uma base ativa chamada JANAÚBA.';
  end if;
  select id into v_terminal_id
  from public.terminais
  where upper(btrim(nome)) = 'JANAÚBA' and ativo;

  select id into v_insumo_gas_id from public.aditivo_insumos where codigo = 'GAS' and ativo;
  select id into v_insumo_dsl_id from public.aditivo_insumos where codigo = 'DSL' and ativo;
  if v_insumo_gas_id is null or v_insumo_dsl_id is null then
    raise exception 'Os aditivos GAS e DSL precisam estar cadastrados e ativos.';
  end if;

  select count(*) into v_quantidade_saldos
  from public.aditivo_lancamentos
  where terminal_id = v_terminal_id and tipo = 'saldo_inicial';

  if v_quantidade_saldos = 2
    and exists (
      select 1 from public.aditivo_lancamentos
      where terminal_id = v_terminal_id and insumo_id = v_insumo_gas_id
        and tipo = 'saldo_inicial' and quantidade_l = 7.5
    )
    and exists (
      select 1 from public.aditivo_lancamentos
      where terminal_id = v_terminal_id and insumo_id = v_insumo_dsl_id
        and tipo = 'saldo_inicial' and quantidade_l = 6
    ) then
    return;
  end if;

  if exists (select 1 from public.aditivo_lancamentos where terminal_id = v_terminal_id) then
    raise exception 'Já há lançamentos de aditivo em Janaúba; confira antes de implantar saldos iniciais.';
  end if;

  insert into public.aditivo_lancamentos
    (terminal_id, insumo_id, tipo, quantidade_l, observacoes)
  values
    (v_terminal_id, v_insumo_gas_id, 'saldo_inicial', 7.5,
      'Estoque informado em 08/10/2026: 15 frascos de 500 mL'),
    (v_terminal_id, v_insumo_dsl_id, 'saldo_inicial', 6,
      'Estoque informado em 08/10/2026: 12 frascos de 500 mL');
end;
$$;

notify pgrst, 'reload schema';
