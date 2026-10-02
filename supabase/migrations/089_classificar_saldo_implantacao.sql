-- Distingue o saldo de implantação das entradas operacionais.
-- O valor continua compondo o livro físico, mas não aumenta as entradas
-- do período nem a movimentação-base dos indicadores.

update public.movimentacoes_tanque
set tipo_mov = 'saldo_inicial',
    descricao = 'Saldo de implantação - abertura de 01/10/2026 conforme posição física de 30/09/2026 - '
      || (select t.referencia from public.tanques t where t.id = movimentacoes_tanque.tanque_id)
where tipo_mov = 'entrada'
  and data_mov = timestamptz '2026-10-01 00:00:00-03'
  and descricao like 'Saldo de implantação%01/10/2026%'
  and movimentacao_id is null
  and analise_id is null
  and cacl_id is null
  and bombeio_id is null;

create or replace function public.fn_estoque_inicial_tanque(
  p_tanque_id uuid,
  p_data date,
  p_terminal_id uuid default null,
  p_produto_id uuid default null
)
returns numeric
language sql
stable
security invoker
set search_path = public
as $$
  select coalesce(sum(entrada_vinte - saida_vinte), 0)
  from public.movimentacoes_tanque mt
  where mt.tanque_id = p_tanque_id
    and (
      (mt.data_mov at time zone 'America/Sao_Paulo')::date < p_data
      or (
        mt.tipo_mov = 'saldo_inicial'
        and (mt.data_mov at time zone 'America/Sao_Paulo')::date = p_data
      )
    )
    and (p_terminal_id is null or mt.terminal_id = p_terminal_id)
    and (p_produto_id is null or mt.produto_id = p_produto_id);
$$;

create or replace function public.estoque_geral_periodo(
  p_terminal_id uuid,
  p_data_ini date,
  p_data_fim date,
  p_produto_id uuid default null
)
returns table (
  produto_id uuid,
  produto_nome text,
  estoque_inicial numeric,
  entradas numeric,
  saidas numeric,
  estoque_final numeric,
  capacidade numeric
)
language sql
stable
security invoker
set search_path = public
as $$
  with tanks as (
    select t.id, t.produto_id, t.capacidade
    from public.tanques t
    where t.terminal_id = p_terminal_id
      and t.status = 'Em operação'
      and (p_produto_id is null or t.produto_id = p_produto_id)
      and t.produto_id is not null
  ),
  por_produto as (
    select tk.produto_id, coalesce(sum(tk.capacidade), 0) as capacidade
    from tanks tk
    group by tk.produto_id
  ),
  mov as (
    select
      mt.produto_id,
      coalesce(sum(case
        when (mt.data_mov at time zone 'America/Sao_Paulo')::date < p_data_ini
          or (
            mt.tipo_mov = 'saldo_inicial'
            and (mt.data_mov at time zone 'America/Sao_Paulo')::date = p_data_ini
          )
        then mt.entrada_vinte - mt.saida_vinte else 0 end), 0) as estoque_inicial,
      coalesce(sum(case
        when (mt.data_mov at time zone 'America/Sao_Paulo')::date between p_data_ini and p_data_fim
          and mt.tipo_mov is distinct from 'saldo_inicial'
        then mt.entrada_vinte else 0 end), 0) as entradas,
      coalesce(sum(case
        when (mt.data_mov at time zone 'America/Sao_Paulo')::date between p_data_ini and p_data_fim
          and mt.tipo_mov is distinct from 'saldo_inicial'
        then mt.saida_vinte else 0 end), 0) as saidas,
      coalesce(sum(case
        when (mt.data_mov at time zone 'America/Sao_Paulo')::date > p_data_ini
          and (mt.data_mov at time zone 'America/Sao_Paulo')::date <= p_data_fim
          and mt.tipo_mov = 'saldo_inicial'
        then mt.entrada_vinte - mt.saida_vinte else 0 end), 0) as implantacao_posterior
    from public.movimentacoes_tanque mt
    join tanks tk on tk.id = mt.tanque_id
    where (mt.data_mov at time zone 'America/Sao_Paulo')::date <= p_data_fim
    group by mt.produto_id
  ),
  ajustes as (
    select
      a.produto_id,
      coalesce(sum(a.diferenca) filter (where a.data < p_data_ini), 0) as anterior,
      coalesce(sum(a.diferenca) filter (where a.data between p_data_ini and p_data_fim), 0) as periodo
    from public.prever_ajustes_saida_20(p_terminal_id, p_data_fim) a
    join por_produto pp on pp.produto_id = a.produto_id
    group by a.produto_id
  )
  select
    pp.produto_id,
    coalesce(p.nome_dois, p.nome) as produto_nome,
    coalesce(m.estoque_inicial, 0) - coalesce(a.anterior, 0) as estoque_inicial,
    coalesce(m.entradas, 0) as entradas,
    coalesce(m.saidas, 0) + coalesce(a.periodo, 0) as saidas,
    coalesce(m.estoque_inicial, 0) + coalesce(m.implantacao_posterior, 0)
      + coalesce(m.entradas, 0) - coalesce(m.saidas, 0)
      - coalesce(a.anterior, 0) - coalesce(a.periodo, 0) as estoque_final,
    pp.capacidade
  from por_produto pp
  join public.produtos p on p.id = pp.produto_id
  left join mov m on m.produto_id = pp.produto_id
  left join ajustes a on a.produto_id = pp.produto_id
  order by produto_nome;
$$;

comment on function public.fn_estoque_inicial_tanque(uuid, date, uuid, uuid) is
  'Saldo anterior ao dia mais eventual saldo de implantação registrado na abertura do próprio dia.';

comment on function public.estoque_geral_periodo(uuid, date, date, uuid) is
  'Saldos a 20 °C; implantação compõe o estoque, mas não as entradas operacionais do período.';

notify pgrst, 'reload schema';
