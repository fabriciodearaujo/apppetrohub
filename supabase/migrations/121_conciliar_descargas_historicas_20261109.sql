-- As três compras de 09/11 foram importadas do livro físico antes da emissão
-- de certificados digitais. Usa os recebimentos já existentes, sem nova entrada
-- no tanque e sem apresentar um certificado que não foi emitido.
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
  with entradas_historicas as (
    select mt.movimentacao_id,
      sum(mt.entrada_amb)::numeric as ambiente,
      sum(mt.entrada_vinte)::numeric as vinte
    from public.movimentacoes_tanque mt
    where mt.analise_id is null
      and mt.cacl_id is null
      and mt.entrada_vinte > 0
      and mt.descricao like '[IMPORT-JNA-20261109-XLS7]%'
    group by mt.movimentacao_id
  ), eventos as (
    select
      e.tipo_resultado, e.evento_id, e.movimentacao_id, e.ordem_id,
      e.analise_id, e.cacl_id, e.data_operacional, e.terminal_id,
      e.terminal_nome, e.empresa_id, e.empresa_nome, e.produto_id,
      e.produto_nome, e.tanque_id, e.tanque_referencia, e.referencia,
      case when h.movimentacao_id is not null
        then h.vinte - (e.detalhes->>'volume_fiscal_20')::numeric
        else e.resultado_litros end as resultado_litros,
      case when h.movimentacao_id is not null
        then h.vinte else e.movimentacao_base_litros end as movimentacao_base_litros,
      case when h.movimentacao_id is not null
        then (h.vinte - (e.detalhes->>'volume_fiscal_20')::numeric) / h.vinte * 100
        else e.percentual end as percentual,
      case when h.movimentacao_id is not null
        then 'historico_sem_certificado' else e.status end as status,
      case when h.movimentacao_id is not null
        then e.detalhes || jsonb_build_object(
          'volume_fisico_20', h.vinte,
          'volume_fisico_ambiente', h.ambiente,
          'fonte_fisica', 'livro de estoque importado em 09/11/2026',
          'certificado_digital_pendente', true)
        else e.detalhes end as detalhes
    from public.vw_sobras_perdas_eventos e
    left join entradas_historicas h on h.movimentacao_id = e.movimentacao_id
      and e.tipo_resultado = 'descarga'
      and e.status = 'pendente_certificado'
      and e.detalhes->>'volume_fiscal_20' is not null
  )
  select e.* from eventos e
  where e.data_operacional between p_data_inicial and p_data_final
    and (p_terminal_ids is null or e.terminal_id = any(p_terminal_ids))
    and (p_produto_ids is null or e.produto_id = any(p_produto_ids))
    and (p_tanque_ids is null or e.tanque_id = any(p_tanque_ids))
    and (p_tipos is null or e.tipo_resultado = any(p_tipos))
    and (p_status is null or e.status = any(p_status))
  order by e.data_operacional desc, e.tipo_resultado, e.referencia;
$$;

comment on function public.consultar_sobras_perdas(date, date, uuid[], uuid[], uuid[], text[], text[]) is
  'Concilia as entradas históricas de 09/11 com o livro físico sem duplicar estoque nem simular certificado digital.';
