begin;

-- Retira a etapa de pedidos, sem remover ordens nem vínculos históricos.
update public.cards set ativo=false where tipo='pedidos_venda';
revoke all on function public.salvar_pedido_venda(jsonb,uuid,integer) from public,anon,authenticated;

create or replace function public.criar_vendas_programadas_com_aditivacao(p_ordem jsonb,p_compartimentos jsonb)
returns table(ordem_id uuid,n_controle bigint,produto_id uuid,movimentacao_id uuid)
language plpgsql security definer set search_path=pg_catalog,public as $$
declare tid uuid;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.pode_escrever_tabela('ordens')
    or not public.pode_escrever_tabela('movimentacoes') or not public.pode_escrever_tabela('notas_fiscais') then
    raise exception 'Sem permissão para programar vendas.';
  end if;
  if p_ordem->>'tipo_op' is distinct from 'venda' or p_ordem->>'sentido' is distinct from 'saida' then
    raise exception 'Somente programação de vendas.';
  end if;
  tid:=(p_ordem->>'terminal_id')::uuid;
  if tid is null or not public.escopo_terminal(tid) or not exists(select 1 from public.terminais where id=tid and ativo) then
    raise exception 'Terminal não autorizado.';
  end if;
  if jsonb_typeof(p_compartimentos) is distinct from 'array' then raise exception 'Informe compartimentos.'; end if;
  if jsonb_array_length(p_compartimentos)=0 then raise exception 'Informe compartimentos.'; end if;
  if exists(select 1 from jsonb_array_elements(p_compartimentos) c group by c->>'numero' having count(*)>1) then
    raise exception 'Compartimento repetido.';
  end if;
  -- Mantém NF por boca, aditivação, catálogo, frota e as validações originais.
  return query select * from public.criar_vendas_programadas_sem_conferencia_interno(p_ordem,p_compartimentos);
end $$;
revoke all on function public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb) from public,anon;
grant execute on function public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
