-- NF integra o agrupamento de vendas. Compras mantêm a NF geral.
-- Clientes antigos sem a chave nota_fiscal ainda usam a NF geral;
-- uma chave explicitamente vazia é rejeitada, sem fallback silencioso.
do $migration$
declare
  fonte text;
  trecho record;
begin
  select pg_get_functiondef('public.criar_ordens_por_alocacao(jsonb,jsonb)'::regprocedure) into fonte;
  for trecho in select * from (values
    ($old$  for v_grupo in$old$, $new$  if v_tipo = 'venda' then
    if exists (
      select 1 from jsonb_array_elements(p_compartimentos) c
      where coalesce(case when c ? 'nota_fiscal' then c->>'nota_fiscal'
        else p_ordem->>'nota_fiscal' end, '') !~ '[^[:space:]]'
    ) then
      raise exception 'Informe a Nota Fiscal de cada compartimento da venda.';
    end if;
    if (v_valor_unit is not null or v_valor_nf is not null) and (
      select count(distinct btrim(case when c ? 'nota_fiscal' then c->>'nota_fiscal'
        else p_ordem->>'nota_fiscal' end)) from jsonb_array_elements(p_compartimentos) c
    ) > 1 then
      raise exception 'Para notas fiscais diferentes, informe os valores financeiros separadamente em cada ordem.';
    end if;
  end if;
  for v_grupo in$new$),
    ($old$        c as item,$old$, $new$        c as item,
        case when v_tipo = 'venda' then btrim(case when c ? 'nota_fiscal'
          then c->>'nota_fiscal' else p_ordem->>'nota_fiscal' end)
          else v_nota_fiscal end as nf,$new$),
    ($old$      min(cliente) as cliente,$old$, $new$      min(cliente) as cliente,
      nf,$new$),
    ($old$    group by produto, lower(cliente), pagamento$old$, $new$    group by produto, lower(cliente), pagamento, nf$new$),
    ($old$jsonb_build_object('destino', v_grupo.cliente)$old$, $new$jsonb_build_object('destino', v_grupo.cliente, 'nota_fiscal', v_grupo.nf)$new$)
  ) as alteracoes(antigo, novo)
  loop
    if position(trecho.antigo in fonte) = 0 then
      raise exception 'Definição inesperada de criar_ordens_por_alocacao; migração interrompida.';
    end if;
    fonte := replace(fonte, trecho.antigo, trecho.novo);
  end loop;
  execute fonte;
end;
$migration$;
