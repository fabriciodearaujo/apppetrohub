-- Separa o produto físico recebido/armazenado do produto comercial vendido.
-- As permissões são independentes porque alguns produtos (ex.: etanol hidratado)
-- podem participar de mais de um fluxo sem possuir composição.

alter table public.produtos
  add column if not exists permite_compra boolean not null default true,
  add column if not exists permite_venda boolean not null default true,
  add column if not exists permite_transferencia boolean not null default true;

comment on column public.produtos.permite_compra is
  'Disponibiliza o produto em ordens de compra/entrada comercial.';
comment on column public.produtos.permite_venda is
  'Disponibiliza o produto em ordens de venda/saída comercial.';
comment on column public.produtos.permite_transferencia is
  'Identifica produto físico que pode ser vinculado a tanque e transferido entre terminais.';

-- A formulação pertence ao produto comercial (Gasolina C, Diesel B etc.) e
-- seus itens apontam para produtos físicos distintos (Gasolina A + Anidro).
create or replace function public.salvar_composicao_produto(
  p_produto_id uuid,
  p_composicao_id uuid,
  p_vigencia_inicio date,
  p_vigencia_fim date,
  p_ativo boolean,
  p_itens jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid;
  v_inicio_anterior date;
  v_item jsonb;
  v_total numeric := 0;
  v_quantidade integer := 0;
begin
  if not public.is_admin() then
    raise exception 'Somente administradores podem alterar a composição dos produtos.';
  end if;

  if not exists (select 1 from public.produtos where id = p_produto_id) then
    raise exception 'Produto não encontrado.';
  end if;

  if not coalesce(p_ativo, false) then
    update public.produto_composicoes
    set ativo = false
    where produto_id = p_produto_id and ativo;
    return p_composicao_id;
  end if;

  if p_vigencia_inicio is null then
    raise exception 'Informe o início da vigência da composição.';
  end if;
  if p_vigencia_fim is not null and p_vigencia_fim < p_vigencia_inicio then
    raise exception 'O fim da vigência não pode ser anterior ao início.';
  end if;
  if jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) < 2 then
    raise exception 'Informe o produto-base e pelo menos um componente de mistura.';
  end if;

  for v_item in select value from jsonb_array_elements(p_itens)
  loop
    if nullif(v_item->>'produto_id', '') is null
      or nullif(v_item->>'percentual', '') is null then
      raise exception 'Preencha o produto e o percentual de todos os componentes.';
    end if;
    if (v_item->>'produto_id')::uuid = p_produto_id then
      raise exception 'O produto comercial não pode ser componente de sua própria formulação.';
    end if;
    if not exists (
      select 1 from public.produtos
      where id = (v_item->>'produto_id')::uuid and ativo
    ) then
      raise exception 'Um dos produtos componentes não existe ou está inativo.';
    end if;
    if (v_item->>'percentual')::numeric <= 0 then
      raise exception 'Os percentuais dos componentes devem ser maiores que zero.';
    end if;
    v_total := v_total + (v_item->>'percentual')::numeric;
    v_quantidade := v_quantidade + 1;
  end loop;

  if (select count(distinct value->>'produto_id') from jsonb_array_elements(p_itens)) <> v_quantidade then
    raise exception 'Não repita o mesmo produto na composição.';
  end if;
  if abs(v_total - 100) > 0.000001 then
    raise exception 'A soma dos componentes deve ser exatamente 100 por cento. Total informado: % por cento.', v_total;
  end if;

  if exists (
    select 1
    from public.produto_composicoes c
    where c.produto_id = p_produto_id
      and c.ativo
      and c.id is distinct from p_composicao_id
      and daterange(c.vigencia_inicio, coalesce(c.vigencia_fim + 1, 'infinity'::date), '[)')
          && daterange(p_vigencia_inicio, coalesce(p_vigencia_fim + 1, 'infinity'::date), '[)')
  ) then
    raise exception 'Já existe uma composição ativa com vigência sobreposta para este produto.';
  end if;

  if p_composicao_id is not null then
    select vigencia_inicio into v_inicio_anterior
    from public.produto_composicoes
    where id = p_composicao_id and produto_id = p_produto_id
    for update;

    if v_inicio_anterior is not null and v_inicio_anterior <> p_vigencia_inicio then
      if p_vigencia_inicio <= v_inicio_anterior then
        raise exception 'A nova vigência deve começar depois da versão atual.';
      end if;
      update public.produto_composicoes
      set vigencia_fim = p_vigencia_inicio - 1
      where id = p_composicao_id;
    else
      update public.produto_composicoes
      set vigencia_fim = p_vigencia_fim,
          ativo = true
      where id = p_composicao_id and produto_id = p_produto_id
      returning id into v_id;
    end if;
  end if;

  if v_id is null then
    insert into public.produto_composicoes (
      produto_id, vigencia_inicio, vigencia_fim, ativo
    ) values (
      p_produto_id, p_vigencia_inicio, p_vigencia_fim, true
    ) returning id into v_id;
  else
    delete from public.produto_composicao_itens where composicao_id = v_id;
  end if;

  insert into public.produto_composicao_itens (
    composicao_id, componente_produto_id, percentual, ordem
  )
  select
    v_id,
    (item->>'produto_id')::uuid,
    (item->>'percentual')::numeric,
    ord::integer
  from jsonb_array_elements(p_itens) with ordinality as itens(item, ord);

  return v_id;
end;
$$;

revoke all on function public.salvar_composicao_produto(uuid, uuid, date, date, boolean, jsonb) from public;
grant execute on function public.salvar_composicao_produto(uuid, uuid, date, date, boolean, jsonb) to authenticated;

create or replace function public.validar_produto_por_operacao()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_permite boolean;
begin
  if new.produto_id is null then
    return new;
  end if;

  if new.tipo_op = 'compra' then
    select permite_compra into v_permite from public.produtos where id = new.produto_id;
    if not coalesce(v_permite, false) then
      raise exception 'Este produto não está disponível para compras.';
    end if;
  elsif new.tipo_op = 'venda' then
    select permite_venda into v_permite from public.produtos where id = new.produto_id;
    if not coalesce(v_permite, false) then
      raise exception 'Este produto não está disponível para vendas.';
    end if;
  elsif new.tipo_op = 'transf' then
    select permite_transferencia into v_permite from public.produtos where id = new.produto_id;
    if not coalesce(v_permite, false) then
      raise exception 'Este produto não está disponível para transferências.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists movimentacoes_validar_produto_operacao on public.movimentacoes;
create trigger movimentacoes_validar_produto_operacao
before insert or update of tipo_op, produto_id on public.movimentacoes
for each row execute function public.validar_produto_por_operacao();

