-- Agrupa a criação por produto + cliente + pagamento. Assim duas bocas do
-- mesmo produto destinadas ao mesmo cliente permanecem em uma ordem, enquanto
-- clientes diferentes geram ordens separadas sem perder a origem por boca.

create or replace function public.criar_ordens_por_alocacao(
  p_ordem jsonb,
  p_compartimentos jsonb
)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_tipo text := p_ordem->>'tipo_op';
  v_grupo record;
  v_ordem_grupo jsonb;
  v_quantidade_produtos integer;
  v_quantidade_destinos integer;
  v_valor_unit numeric := nullif(p_ordem->>'valor_unit', '')::numeric;
  v_valor_nf numeric := nullif(p_ordem->>'valor_nf', '')::numeric;
  v_nota_fiscal text := nullif(btrim(p_ordem->>'nota_fiscal'), '');
begin
  if jsonb_typeof(p_ordem) is distinct from 'object'
    or jsonb_typeof(p_compartimentos) is distinct from 'array' then
    raise exception 'Informe os dados da ordem e a lista de compartimentos.';
  end if;

  if v_tipo = 'venda' and exists (
    select 1
    from jsonb_array_elements(p_compartimentos) c
    where nullif(btrim(coalesce(
      nullif(c->>'cliente', ''),
      nullif(p_ordem->>'destino', '')
    )), '') is null
  ) then
    raise exception 'Informe o cliente de cada compartimento ou um cliente padrão.';
  end if;

  select count(distinct c->>'produto_id')
  into v_quantidade_produtos
  from jsonb_array_elements(p_compartimentos) c;

  select count(distinct (
    lower(coalesce(
      nullif(btrim(c->>'cliente'), ''),
      nullif(btrim(p_ordem->>'destino'), ''),
      ''
    )) || '|' || coalesce(nullif(btrim(c->>'forma_pagamento'), ''), '')
  ))
  into v_quantidade_destinos
  from jsonb_array_elements(p_compartimentos) c
  where v_tipo = 'venda';

  if v_quantidade_produtos > 1 and (v_valor_unit is not null or v_valor_nf is not null) then
    raise exception 'Para produtos diferentes, informe os valores financeiros separadamente em cada ordem.';
  end if;

  if coalesce(v_quantidade_destinos, 0) > 1
    and (v_nota_fiscal is not null or v_valor_unit is not null or v_valor_nf is not null) then
    raise exception 'Para clientes ou pagamentos diferentes, informe a nota fiscal separadamente em cada ordem.';
  end if;

  for v_grupo in
    with normalizados as (
      select
        c as item,
        c->>'produto_id' as produto,
        case when v_tipo = 'venda' then coalesce(
          nullif(btrim(c->>'cliente'), ''),
          nullif(btrim(p_ordem->>'destino'), ''),
          ''
        ) else '' end as cliente,
        case when v_tipo = 'venda' then
          coalesce(nullif(btrim(c->>'forma_pagamento'), ''), '')
        else '' end as pagamento
      from jsonb_array_elements(p_compartimentos) c
    )
    select
      produto,
      min(cliente) as cliente,
      pagamento,
      jsonb_agg(
        item || jsonb_build_object(
          'cliente', nullif(cliente, ''),
          'forma_pagamento', nullif(pagamento, '')
        )
        order by (item->>'numero')::integer
      ) as compartimentos,
      min((item->>'numero')::integer) as primeiro_compartimento
    from normalizados
    group by produto, lower(cliente), pagamento
    order by primeiro_compartimento
  loop
    v_ordem_grupo := p_ordem;
    if v_tipo = 'venda' then
      v_ordem_grupo := v_ordem_grupo || jsonb_build_object('destino', v_grupo.cliente);
    end if;

    return query
    select criada.ordem_id, criada.n_controle, criada.produto_id, criada.movimentacao_id
    from public.criar_ordens_por_produto(v_ordem_grupo, v_grupo.compartimentos) criada;
  end loop;
end;
$$;

revoke all on function public.criar_ordens_por_alocacao(jsonb, jsonb) from public;
grant execute on function public.criar_ordens_por_alocacao(jsonb, jsonb) to authenticated;

