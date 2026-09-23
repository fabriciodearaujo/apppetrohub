-- Exibe a conversão diária das saídas antes do CACL, sem alterar o livro.
-- O CACL continua sendo a única etapa que consolida os lançamentos; períodos
-- já consolidados ficam fora da prévia para não aplicar a diferença duas vezes.

create or replace function public.prever_ajustes_saida_20(
  p_terminal_id uuid,
  p_data_fim date
)
returns table (produto_id uuid, data date, diferenca numeric)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_dia record;
  v_coeficiente numeric;
  v_metodo text;
  v_fontes uuid[];
  v_medicoes uuid[];
  v_temperatura_media numeric;
begin
  for v_dia in
    select
      mt.tanque_id,
      mt.produto_id,
      (mt.data_mov at time zone 'America/Sao_Paulo')::date as dia,
      sum(mt.saida_amb) as total_ambiente,
      sum(mt.saida_vinte) as total_20_livro
    from public.movimentacoes_tanque mt
    join public.tanques t on t.id = mt.tanque_id and t.status = 'Em operação'
    where mt.terminal_id = p_terminal_id
      and (mt.data_mov at time zone 'America/Sao_Paulo')::date <= p_data_fim
      and mt.cacl_id is null
      and mt.saida_amb > 0
      and not exists (
        select 1
        from public.fechamentos_conversao_saida f
        where f.tanque_id = mt.tanque_id
          and mt.data_mov > f.periodo_inicio
          and mt.data_mov <= f.periodo_fim
      )
    group by mt.tanque_id, mt.produto_id,
      (mt.data_mov at time zone 'America/Sao_Paulo')::date
  loop
    select p.coeficiente_expansao_saida, p.metodo_media_temperatura_saida
    into v_coeficiente, v_metodo
    from public.produtos p
    where p.id = v_dia.produto_id and p.ativo;

    -- Sem parâmetros ou sem medição aprovada, preservar o valor do livro.
    if v_coeficiente is null then continue; end if;

    select array_agg(f.produto_id order by f.produto_id)
    into v_fontes
    from (
      select distinct c.produto_id
      from public.produto_composicoes c
      join public.produto_composicao_itens i on i.composicao_id = c.id
      where i.componente_produto_id = v_dia.produto_id
        and c.ativo
        and c.vigencia_inicio <= v_dia.dia
        and (c.vigencia_fim is null or c.vigencia_fim >= v_dia.dia)
    ) f;

    if coalesce(cardinality(v_fontes), 0) = 0 then
      v_fontes := array[v_dia.produto_id];
    end if;

    select array_agg(m.id order by m.data_hora_medicao, m.id)
    into v_medicoes
    from public.temp_e_dens m
    where m.terminal_id = p_terminal_id
      and m.produto_id = any(v_fontes)
      and m.escopo = 'horaria'
      and m.etapa = 'origem'
      and m.status = 'aprovada'
      and m.temp_ct > 0
      and (m.data_hora_medicao at time zone 'America/Sao_Paulo')::date = v_dia.dia
      -- Mesma regra do fechamento: B100 só considera diesel comercial que
      -- realmente consumiu este tanque no dia.
      and (v_dia.produto_id <> '11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid or exists (
        select 1
        from public.movimentacoes_tanque mt
        join public.movimentacoes mov on mov.id = mt.movimentacao_id
        where mt.tanque_id = v_dia.tanque_id
          and (mt.data_mov at time zone 'America/Sao_Paulo')::date = v_dia.dia
          and mt.cacl_id is null
          and mt.saida_amb > 0
          and mov.produto_id = m.produto_id
          and not exists (
            select 1
            from public.fechamentos_conversao_saida f
            where f.tanque_id = mt.tanque_id
              and mt.data_mov > f.periodo_inicio
              and mt.data_mov <= f.periodo_fim
          )
      ));

    if coalesce(cardinality(v_medicoes), 0) = 0 then continue; end if;

    if v_metodo = 'media_por_produto' then
      select round(avg(s.media_produto), 1)
      into v_temperatura_media
      from (
        select round(avg(m.temp_ct), 1) as media_produto
        from public.temp_e_dens m
        where m.id = any(v_medicoes)
        group by m.produto_id
      ) s;
    else
      select round(avg(m.temp_ct), 1)
      into v_temperatura_media
      from public.temp_e_dens m
      where m.id = any(v_medicoes);
    end if;

    produto_id := v_dia.produto_id;
    data := v_dia.dia;
    diferenca := round(v_dia.total_ambiente / (1 + ((v_temperatura_media - 20) * v_coeficiente)))
      - v_dia.total_20_livro;
    return next;
  end loop;
end;
$$;

revoke all on function public.prever_ajustes_saida_20(uuid, date) from public;
grant execute on function public.prever_ajustes_saida_20(uuid, date) to authenticated;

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
      coalesce(sum(case when (mt.data_mov at time zone 'America/Sao_Paulo')::date < p_data_ini then mt.entrada_vinte - mt.saida_vinte else 0 end), 0) as estoque_inicial,
      coalesce(sum(case when (mt.data_mov at time zone 'America/Sao_Paulo')::date between p_data_ini and p_data_fim then mt.entrada_vinte else 0 end), 0) as entradas,
      coalesce(sum(case when (mt.data_mov at time zone 'America/Sao_Paulo')::date between p_data_ini and p_data_fim then mt.saida_vinte else 0 end), 0) as saidas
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
    coalesce(m.estoque_inicial, 0) + coalesce(m.entradas, 0) - coalesce(m.saidas, 0)
      - coalesce(a.anterior, 0) - coalesce(a.periodo, 0) as estoque_final,
    pp.capacidade
  from por_produto pp
  join public.produtos p on p.id = pp.produto_id
  left join mov m on m.produto_id = pp.produto_id
  left join ajustes a on a.produto_id = pp.produto_id
  order by produto_nome;
$$;

comment on function public.estoque_geral_periodo(uuid, date, date, uuid) is
  'Mostra saídas calculadas pelas medições diárias antes do CACL, sem alterar movimentacoes_tanque. Após o CACL, usa os valores consolidados no livro.';

notify pgrst, 'reload schema';
