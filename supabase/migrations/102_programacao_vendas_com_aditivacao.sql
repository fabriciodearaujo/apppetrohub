-- Programa vendas comuns e aditivadas sem alterar o cadastro da frota.
-- Cada tipo de aditivação vira uma ordem distinta; a baixa do insumo continua
-- vinculada à emissão do certificado de origem, conforme a migração 098.
create or replace function public.criar_vendas_programadas_com_aditivacao(
  p_ordem jsonb,
  p_compartimentos jsonb
)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_grupo record;
  v_criada record;
begin
  if jsonb_typeof(p_ordem) is distinct from 'object'
    or p_ordem->>'tipo_op' is distinct from 'venda'
    or p_ordem->>'sentido' is distinct from 'saida' then
    raise exception 'Esta rotina aceita apenas programação de vendas.';
  end if;
  if jsonb_typeof(p_compartimentos) is distinct from 'array' then
    raise exception 'Informe os compartimentos da venda.';
  end if;
  if jsonb_array_length(p_compartimentos) = 0 then
    raise exception 'Informe ao menos um compartimento da venda.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_compartimentos) as c(item)
    where jsonb_typeof(c.item->'aditivado') is distinct from 'boolean'
  ) then
    raise exception 'Informe se cada compartimento é comum ou aditivado.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_compartimentos) as c(item)
    where (c.item->>'aditivado')::boolean
      and not exists (
        select 1 from public.aditivo_regras r
        where r.produto_id = (c.item->>'produto_id')::uuid and r.ativo
      )
  ) then
    raise exception 'Aditivação permitida apenas para produto configurado.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_compartimentos) as c(item)
    join public.aditivo_regras r on r.produto_id = (c.item->>'produto_id')::uuid
    where r.ativo and r.padrao_aditivado
      and not (c.item->>'aditivado')::boolean
  ) then
    raise exception 'Este produto exige aditivação.';
  end if;

  for v_grupo in
    select (c.item->>'aditivado')::boolean as aditivado,
      jsonb_agg(c.item order by (c.item->>'numero')::integer) as itens
    from jsonb_array_elements(p_compartimentos) as c(item)
    group by (c.item->>'aditivado')::boolean
    order by aditivado
  loop
    for v_criada in
      select * from public.criar_ordens_por_alocacao(p_ordem, v_grupo.itens)
    loop
      update public.movimentacoes
      set aditivado = v_grupo.aditivado
      where id = v_criada.movimentacao_id;

      return query select v_criada.ordem_id, v_criada.n_controle,
        v_criada.produto_id, v_criada.movimentacao_id;
    end loop;
  end loop;
end;
$$;

revoke all on function public.criar_vendas_programadas_com_aditivacao(jsonb, jsonb) from public;
grant execute on function public.criar_vendas_programadas_com_aditivacao(jsonb, jsonb) to authenticated;
