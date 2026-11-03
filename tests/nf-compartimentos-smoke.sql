-- Executar na mesma transação da migration 109 e finalizar com ROLLBACK.
-- A cópia temporária usa um coletor em vez de criar ordens reais.
create temp table nf_chamadas (ordem jsonb, itens jsonb);
create function pg_temp.coletar_nf(p_ordem jsonb, p_compartimentos jsonb)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql as $$ begin
  insert into nf_chamadas values (p_ordem, p_compartimentos);
  return;
end $$;
do $$ declare fonte text; begin
  fonte := pg_get_functiondef('public.criar_ordens_por_alocacao(jsonb,jsonb)'::regprocedure);
  fonte := replace(fonte, 'FUNCTION public.criar_ordens_por_alocacao(', 'FUNCTION pg_temp.testar_nf(');
  fonte := replace(fonte, 'public.criar_ordens_por_produto(', 'pg_temp.coletar_nf(');
  execute fonte;
end $$;
do $$
declare
  ordem jsonb := '{"tipo_op":"venda"}';
  itens jsonb := '[{"numero":1,"produto_id":"00000000-0000-0000-0000-000000000001","cliente":"Cliente A","nota_fiscal":"5920","quantidade_amb":5000},{"numero":2,"produto_id":"00000000-0000-0000-0000-000000000001","cliente":"Cliente A","nota_fiscal":"5921","quantidade_amb":5000}]';
  bloqueou boolean := false;
begin
  perform pg_temp.testar_nf(ordem, itens);
  if (select count(*) from nf_chamadas) <> 2
    or (select count(distinct n.ordem->>'nota_fiscal') from nf_chamadas n) <> 2 then
    raise exception 'NFs distintas foram misturadas';
  end if;
  truncate nf_chamadas;
  perform pg_temp.testar_nf(ordem, jsonb_set(itens, '{1,nota_fiscal}', '"5920"'));
  if (select count(*) from nf_chamadas) <> 1
    or (select jsonb_array_length(n.itens) from nf_chamadas n) <> 2 then
    raise exception 'Mesma NF não agrupou as bocas';
  end if;
  truncate nf_chamadas;
  perform pg_temp.testar_nf(ordem, jsonb_set(itens, '{1,cliente}', '"Cliente B"'));
  if (select count(*) from nf_chamadas) <> 2
    or exists(select 1 from nf_chamadas n where n.ordem->>'nota_fiscal' <> n.itens->0->>'nota_fiscal') then
    raise exception 'Vínculo NF/cliente incorreto';
  end if;
  begin
    perform pg_temp.testar_nf(ordem || '{"nota_fiscal":"GERAL"}', jsonb_set(itens, '{0,nota_fiscal}', '" "'));
  exception when others then
    if sqlerrm <> 'Informe a Nota Fiscal de cada compartimento da venda.' then raise; end if;
    bloqueou := true;
  end;
  if not bloqueou then raise exception 'NF vazia aceita'; end if;
  bloqueou := false;
  begin
    perform pg_temp.testar_nf(ordem || '{"valor_nf":100}', itens);
  exception when others then
    if sqlerrm <> 'Para notas fiscais diferentes, informe os valores financeiros separadamente em cada ordem.' then raise; end if;
    bloqueou := true;
  end;
  if not bloqueou then raise exception 'Duplicação financeira permitida'; end if;
  truncate nf_chamadas;
  perform pg_temp.testar_nf('{"tipo_op":"compra","nota_fiscal":"COMPRA"}', itens);
  if (select count(*) from nf_chamadas) <> 1
    or (select n.ordem->>'nota_fiscal' from nf_chamadas n) <> 'COMPRA' then
    raise exception 'Compra alterada';
  end if;
  truncate nf_chamadas;
  perform pg_temp.testar_nf(ordem || '{"nota_fiscal":"LEGADO"}', jsonb_build_array((itens->0)-'nota_fiscal'));
  if (select n.ordem->>'nota_fiscal' from nf_chamadas n) <> 'LEGADO' then
    raise exception 'Compatibilidade com tela anterior perdida';
  end if;
end $$;
select '7 cenários aprovados; nenhuma venda real criada' as resultado;
