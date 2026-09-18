-- Registra o volume fiscal a 20 °C sem misturá-lo ao volume ambiente da ordem
-- nem ao volume físico apurado pelo certificado.

alter table public.movimentacoes
  add column if not exists qtd_faturada_20 numeric;

alter table public.movimentacoes
  drop constraint if exists movimentacoes_qtd_faturada_20_check;

alter table public.movimentacoes
  add constraint movimentacoes_qtd_faturada_20_check
  check (qtd_faturada_20 is null or qtd_faturada_20 > 0);

comment on column public.movimentacoes.qtd_faturada_20 is
  'Volume fiscal/de origem a 20 °C. Base contábil para confronto com o volume físico apurado no certificado.';

-- Mantém o agrupamento por produto/cliente existente. Depois que a função
-- principal cria cada ordem, grava a soma fiscal a 20 °C do respectivo grupo.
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
  v_criada record;
  v_quantidade_20 numeric;
begin
  if jsonb_typeof(p_ordem) is distinct from 'object'
    or jsonb_typeof(p_compartimentos) is distinct from 'array' then
    raise exception 'Informe os dados da ordem e a lista de compartimentos.';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_compartimentos) c
    where nullif(c->>'quantidade_20', '') is not null
      and (
        (c->>'quantidade_20')::numeric <= 0
        or (c->>'quantidade_20')::numeric::text in ('NaN', 'Infinity', '-Infinity')
      )
  ) then
    raise exception 'A quantidade fiscal a 20 °C deve ser maior que zero.';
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

    select sum(nullif(item->>'quantidade_20', '')::numeric)
    into v_quantidade_20
    from jsonb_array_elements(v_grupo.compartimentos) item;

    for v_criada in
      select criada.ordem_id, criada.n_controle, criada.produto_id, criada.movimentacao_id
      from public.criar_ordens_por_produto(v_ordem_grupo, v_grupo.compartimentos) criada
    loop
      update public.movimentacoes
      set qtd_faturada_20 = v_quantidade_20
      where id = v_criada.movimentacao_id;

      update public.notas_fiscais
      set quantidade_20 = v_quantidade_20
      where ordem_id = v_criada.ordem_id
        and produto_id is not distinct from v_criada.produto_id;

      return query
      select v_criada.ordem_id, v_criada.n_controle,
        v_criada.produto_id, v_criada.movimentacao_id;
    end loop;
  end loop;
end;
$$;

revoke all on function public.criar_ordens_por_alocacao(jsonb, jsonb) from public;
grant execute on function public.criar_ordens_por_alocacao(jsonb, jsonb) to authenticated;

-- Permite completar registros antigos sem tocar nos volumes físicos, no
-- certificado ou no livro de estoque.
create or replace function public.atualizar_volume_fiscal_20(
  p_movimentacao_id uuid,
  p_volume_20 numeric
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_mov public.movimentacoes%rowtype;
begin
  if auth.uid() is null or not public.usuario_ativo() then
    raise exception 'É necessário um usuário ativo para atualizar o volume fiscal.';
  end if;
  if p_volume_20 is null or p_volume_20 <= 0
    or p_volume_20::text in ('NaN', 'Infinity', '-Infinity') then
    raise exception 'Informe um volume fiscal a 20 °C maior que zero.';
  end if;

  select * into v_mov
  from public.movimentacoes
  where id = p_movimentacao_id
  for update;

  if not found then
    raise exception 'Movimentação não encontrada.';
  end if;

  update public.movimentacoes
  set qtd_faturada_20 = p_volume_20
  where id = p_movimentacao_id;

  update public.notas_fiscais
  set quantidade_20 = p_volume_20
  where ordem_id = v_mov.ordem_id
    and produto_id is not distinct from v_mov.produto_id;
end;
$$;

revoke all on function public.atualizar_volume_fiscal_20(uuid, numeric) from public;
grant execute on function public.atualizar_volume_fiscal_20(uuid, numeric) to authenticated;
