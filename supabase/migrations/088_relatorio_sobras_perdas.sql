-- Centraliza as fontes oficiais do módulo de Sobras e Perdas.
-- Cada linha é um evento atômico. A agregação deve usar:
--   sum(resultado_litros) / sum(movimentacao_base_litros) * 100
-- Nunca calcular média simples dos percentuais das linhas.

create or replace view public.vw_sobras_perdas_eventos
with (security_invoker = true)
as
with analise_descarga as (
  select distinct on (oa.movimentacao_id)
    oa.movimentacao_id,
    oa.id as analise_id,
    oa.numero_controle,
    oa.destino_20c
  from public.ordens_analises oa
  where oa.movimentacao_id is not null
    and oa.status = 'concluida'
  order by oa.movimentacao_id, oa.created_at desc, oa.id desc
),
descargas as (
  select
    'descarga'::text as tipo_resultado,
    m.id::text as evento_id,
    m.id as movimentacao_id,
    m.ordem_id,
    ad.analise_id,
    null::uuid as cacl_id,
    coalesce(m.data_descarga, m.data_mov)::date as data_operacional,
    m.terminal_dest_id as terminal_id,
    m.empresa_id,
    m.produto_id,
    null::uuid as tanque_id,
    coalesce(o.n_controle::text, m.id::text) as referencia,
    case
      when m.qtd_faturada_20 is null or ad.destino_20c is null then null
      else ad.destino_20c - m.qtd_faturada_20
    end::numeric as resultado_litros,
    ad.destino_20c::numeric as movimentacao_base_litros,
    case
      when m.qtd_faturada_20 is null then 'pendente_fiscal'
      when ad.destino_20c is null then 'pendente_certificado'
      else 'consolidado'
    end::text as status,
    jsonb_build_object(
      'nota_fiscal', m.nota_fiscal,
      'certificado', ad.numero_controle,
      'volume_fiscal_20', m.qtd_faturada_20,
      'volume_fisico_20', ad.destino_20c,
      'cliente', m.cliente
    ) as detalhes
  from public.movimentacoes m
  left join public.ordens o on o.id = m.ordem_id
  left join analise_descarga ad on ad.movimentacao_id = m.id
  where m.tipo_op = 'compra'
),
vendas_agrupadas as (
  select
    coalesce(m.ordem_id, m.id) as agrupador_id,
    m.ordem_id,
    m.produto_id,
    m.terminal_orig_id as terminal_id,
    m.empresa_id,
    min(coalesce(m.data_carga, m.data_mov))::date as data_operacional,
    array_agg(m.id order by m.id) as movimentacao_ids,
    max(o.n_controle)::text as numero_ordem,
    max(m.cliente) as cliente
  from public.movimentacoes m
  left join public.ordens o on o.id = m.ordem_id
  where m.tipo_op = 'venda'
  group by
    coalesce(m.ordem_id, m.id), m.ordem_id, m.produto_id,
    m.terminal_orig_id, m.empresa_id
),
devolucoes as (
  select
    'devolucao_armazenagem'::text as tipo_resultado,
    ('venda:' || v.agrupador_id::text || ':' || coalesce(v.produto_id::text, 'sem-produto')) as evento_id,
    null::uuid as movimentacao_id,
    v.ordem_id,
    null::uuid as analise_id,
    null::uuid as cacl_id,
    coalesce(saidas.data_operacional, v.data_operacional) as data_operacional,
    v.terminal_id,
    v.empresa_id,
    v.produto_id,
    null::uuid as tanque_id,
    coalesce(v.numero_ordem, v.agrupador_id::text) as referencia,
    case when saidas.consolidado
      then saidas.total_ambiente - saidas.total_20
      else null
    end::numeric as resultado_litros,
    case when saidas.consolidado then saidas.total_ambiente else null end::numeric
      as movimentacao_base_litros,
    case
      when coalesce(saidas.quantidade, 0) = 0 then 'pendente_saida'
      when not saidas.consolidado then 'provisorio'
      else 'consolidado'
    end::text as status,
    jsonb_build_object(
      'volume_ambiente', saidas.total_ambiente,
      'volume_20', saidas.total_20,
      'quantidade_saidas', coalesce(saidas.quantidade, 0),
      'cliente', v.cliente
    ) as detalhes
  from vendas_agrupadas v
  left join lateral (
    select
      count(mt.id)::integer as quantidade,
      min(mt.data_mov)::date as data_operacional,
      coalesce(sum(mt.saida_amb), 0)::numeric as total_ambiente,
      coalesce(sum(mt.saida_vinte), 0)::numeric as total_20,
      coalesce(bool_and(exists (
        select 1
        from public.fechamentos_conversao_saida f
        where f.tanque_id = mt.tanque_id
          and mt.data_mov > f.periodo_inicio
          and mt.data_mov <= f.periodo_fim
      )), false) as consolidado
    from public.movimentacoes_tanque mt
    where mt.movimentacao_id = any(v.movimentacao_ids)
      and mt.cacl_id is null
      and mt.saida_amb > 0
  ) saidas on true
),
tanques_resultado as (
  select
    'tanque'::text as tipo_resultado,
    c.id::text as evento_id,
    null::uuid as movimentacao_id,
    null::uuid as ordem_id,
    null::uuid as analise_id,
    c.id as cacl_id,
    c.data as data_operacional,
    c.terminal_id,
    c.empresa_id,
    c.produto_id,
    c.tanque_id,
    coalesce(c.numero_controle::text, c.id::text) as referencia,
    case when c.status = 'emitido' then c.resultado_dia_20::numeric else null end as resultado_litros,
    case when c.status = 'emitido' then c.saidas_dia_20::numeric else null end as movimentacao_base_litros,
    case
      when c.status <> 'emitido' then 'cancelado'
      when c.resultado_dia_20 is null then 'pendente_fechamento'
      else 'consolidado'
    end::text as status,
    jsonb_build_object(
      'abertura_20', c.volume_20_inicial,
      'entradas_20', c.entradas_dia_20,
      'saidas_20', c.saidas_dia_20,
      'fechamento_esperado_20', c.estoque_fechamento_esperado_20,
      'fechamento_fisico_20', c.volume_20_final
    ) as detalhes
  from public.cacl c
  where c.tipo = 'verificacao'
)
select
  e.tipo_resultado,
  e.evento_id,
  e.movimentacao_id,
  e.ordem_id,
  e.analise_id,
  e.cacl_id,
  e.data_operacional,
  e.terminal_id,
  t.nome as terminal_nome,
  e.empresa_id,
  emp.nome_dois as empresa_nome,
  e.produto_id,
  coalesce(p.nome_dois, p.nome) as produto_nome,
  e.tanque_id,
  tq.referencia as tanque_referencia,
  e.referencia,
  e.resultado_litros,
  e.movimentacao_base_litros,
  case
    when e.resultado_litros is not null
      and e.movimentacao_base_litros is not null
      and e.movimentacao_base_litros > 0
    then e.resultado_litros / e.movimentacao_base_litros * 100
    else null
  end::numeric as percentual,
  e.status,
  e.detalhes
from (
  select * from descargas
  union all
  select * from devolucoes
  union all
  select * from tanques_resultado
) e
left join public.terminais t on t.id = e.terminal_id
left join public.empresas emp on emp.id = e.empresa_id
left join public.produtos p on p.id = e.produto_id
left join public.tanques tq on tq.id = e.tanque_id;

comment on view public.vw_sobras_perdas_eventos is
  'Eventos atômicos de descarga, devolução de armazenagem e tanque. Não mistura categorias nem calcula média de percentuais.';

grant select on public.vw_sobras_perdas_eventos to authenticated;

create or replace function public.consultar_sobras_perdas(
  p_data_inicial date,
  p_data_final date,
  p_terminal_ids uuid[] default null,
  p_produto_ids uuid[] default null,
  p_tanque_ids uuid[] default null,
  p_tipos text[] default null,
  p_status text[] default null
)
returns setof public.vw_sobras_perdas_eventos
language sql
stable
security invoker
set search_path = public
as $$
  select e.*
  from public.vw_sobras_perdas_eventos e
  where e.data_operacional between p_data_inicial and p_data_final
    and (p_terminal_ids is null or e.terminal_id = any(p_terminal_ids))
    and (p_produto_ids is null or e.produto_id = any(p_produto_ids))
    and (p_tanque_ids is null or e.tanque_id = any(p_tanque_ids))
    and (p_tipos is null or e.tipo_resultado = any(p_tipos))
    and (p_status is null or e.status = any(p_status))
  order by e.data_operacional desc, e.tipo_resultado, e.referencia;
$$;

revoke all on function public.consultar_sobras_perdas(date, date, uuid[], uuid[], uuid[], text[], text[]) from public;
grant execute on function public.consultar_sobras_perdas(date, date, uuid[], uuid[], uuid[], text[], text[]) to authenticated;

update public.cards
set titulo = 'Sobras e perdas',
    descricao = 'Indicadores e relatórios operacionais',
    icone = 'i-lucide-chart-no-axes-combined'
where tipo = 'resultados';
