-- Classificação operacional simples:
--   puro      -> compra + transferência;
--   composto  -> venda;
--   puro com venda direta -> compra + transferência + venda (ex.: AEHC).

alter table public.produtos
  add column if not exists venda_direta boolean not null default false;

comment on column public.produtos.venda_direta is
  'Permite vender um produto puro sem composição, como Etanol Hidratado.';

create or replace function public.sincronizar_classificacao_produto(p_produto_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_composto boolean;
  v_venda_direta boolean;
begin
  select exists (
    select 1
    from public.produto_composicoes
    where produto_id = p_produto_id
      and ativo
  ) into v_composto;

  select coalesce(venda_direta, false)
  into v_venda_direta
  from public.produtos
  where id = p_produto_id;

  update public.produtos
  set permite_compra = not v_composto,
      permite_venda = v_composto or coalesce(v_venda_direta, false),
      permite_transferencia = not v_composto,
      venda_direta = case when v_composto then false else venda_direta end
  where id = p_produto_id;
end;
$$;

revoke all on function public.sincronizar_classificacao_produto(uuid) from public;

-- Mantém a classificação sincronizada também quando o administrador altera
-- somente a opção de venda direta de um produto puro.
create or replace function public.sincronizar_venda_direta_produto_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.sincronizar_classificacao_produto(new.id);
  return new;
end;
$$;

revoke all on function public.sincronizar_venda_direta_produto_trigger() from public;

drop trigger if exists produtos_sincronizar_venda_direta on public.produtos;
create trigger produtos_sincronizar_venda_direta
after update of venda_direta on public.produtos
for each row
when (old.venda_direta is distinct from new.venda_direta)
execute function public.sincronizar_venda_direta_produto_trigger();

do $$
declare
  v_gas_a uuid;
  v_gas_c uuid;
  v_gas_aditivada uuid;
  v_anidro uuid;
  v_hidratado uuid;
  v_b100 uuid;
  v_s500_a uuid;
  v_s500_b uuid;
  v_s10_a uuid;
  v_s10_b uuid;
  v_composicao uuid;
begin
  select id into v_gas_a
  from public.produtos
  where lower(nome) = 'gasolina a'
  order by created_at
  limit 1;

  select id into v_gas_c
  from public.produtos
  where lower(nome) = 'gasolina c'
  order by created_at
  limit 1;

  select id into v_gas_aditivada
  from public.produtos
  where lower(nome) in ('gasolina aditivada', 'gasolina c aditivada')
  order by created_at
  limit 1;

  select id into v_anidro
  from public.produtos
  where lower(nome) like '%anidro%' or upper(coalesce(codigo, '')) = 'AEAC'
  order by created_at
  limit 1;

  select id into v_hidratado
  from public.produtos
  where lower(nome) like '%hidratado%' or upper(coalesce(codigo, '')) = 'AEHC'
  order by created_at
  limit 1;

  select id into v_b100
  from public.produtos
  where lower(nome) like '%biodiesel%'
     or replace(upper(coalesce(nome_dois, '')), '-', '') = 'B100'
     or replace(upper(coalesce(codigo, '')), '-', '') = 'B100'
  order by created_at
  limit 1;

  select id into v_s500_a
  from public.produtos
  where regexp_replace(lower(nome || ' ' || coalesce(nome_dois, '')), '[^a-z0-9]+', '', 'g') like '%dieselas500%'
  order by created_at
  limit 1;

  select id into v_s10_a
  from public.produtos
  where regexp_replace(lower(nome || ' ' || coalesce(nome_dois, '')), '[^a-z0-9]+', '', 'g') like '%dieselas10%'
  order by created_at
  limit 1;

  if v_gas_a is not null then
    update public.produtos
    set nome = 'Gasolina A',
        nome_dois = 'Gasolina A',
        venda_direta = false
    where id = v_gas_a;
  end if;

  if v_gas_c is not null then
    update public.produtos
    set nome = 'Gasolina C',
        nome_dois = 'Gasolina C (Comum)',
        venda_direta = false,
        ativo = true
    where id = v_gas_c;
  end if;

  if v_gas_a is not null and v_gas_c is not null then
    select id into v_composicao
    from public.produto_composicoes
    where produto_id = v_gas_a and ativo
    order by vigencia_inicio desc
    limit 1;

    if v_composicao is not null then
      update public.produto_composicoes
      set ativo = false
      where produto_id = v_gas_c and ativo;

      update public.produto_composicoes
      set produto_id = v_gas_c
      where id = v_composicao;
    elsif v_anidro is not null and not exists (
      select 1 from public.produto_composicoes where produto_id = v_gas_c and ativo
    ) then
      insert into public.produto_composicoes (produto_id, vigencia_inicio, ativo)
      values (v_gas_c, date '2026-09-16', true)
      returning id into v_composicao;

      insert into public.produto_composicao_itens
        (composicao_id, componente_produto_id, percentual, ordem)
      values
        (v_composicao, v_gas_a, 68, 1),
        (v_composicao, v_anidro, 32, 2);
    end if;
  end if;

  if v_s500_a is not null then
    update public.produtos
    set nome = 'Diesel A S-500',
        nome_dois = 'Diesel A S-500',
        venda_direta = false
    where id = v_s500_a;

    select id into v_s500_b
    from public.produtos
    where lower(nome) in ('diesel b s-500', 'diesel b s500')
    order by created_at
    limit 1;

    if v_s500_b is null then
      insert into public.produtos (nome, nome_dois, codigo, ativo)
      values ('Diesel B S-500', 'Diesel B S-500', 'DS500B', true)
      returning id into v_s500_b;
    end if;

    select id into v_composicao
    from public.produto_composicoes
    where produto_id = v_s500_a and ativo
    order by vigencia_inicio desc
    limit 1;

    if v_composicao is not null then
      update public.produto_composicoes set ativo = false
      where produto_id = v_s500_b and ativo;
      update public.produto_composicoes set produto_id = v_s500_b
      where id = v_composicao;
    elsif v_b100 is not null and not exists (
      select 1 from public.produto_composicoes where produto_id = v_s500_b and ativo
    ) then
      insert into public.produto_composicoes (produto_id, vigencia_inicio, ativo)
      values (v_s500_b, date '2026-09-16', true)
      returning id into v_composicao;
      insert into public.produto_composicao_itens
        (composicao_id, componente_produto_id, percentual, ordem)
      values
        (v_composicao, v_s500_a, 85, 1),
        (v_composicao, v_b100, 15, 2);
    end if;
  end if;

  if v_s10_a is not null then
    update public.produtos
    set nome = 'Diesel A S-10',
        nome_dois = 'Diesel A S-10',
        venda_direta = false
    where id = v_s10_a;

    select id into v_s10_b
    from public.produtos
    where lower(nome) in ('diesel b s-10', 'diesel b s10')
    order by created_at
    limit 1;

    if v_s10_b is null then
      insert into public.produtos (nome, nome_dois, codigo, ativo)
      values ('Diesel B S-10', 'Diesel B S-10', 'DS10B', true)
      returning id into v_s10_b;
    end if;

    select id into v_composicao
    from public.produto_composicoes
    where produto_id = v_s10_a and ativo
    order by vigencia_inicio desc
    limit 1;

    if v_composicao is not null then
      update public.produto_composicoes set ativo = false
      where produto_id = v_s10_b and ativo;
      update public.produto_composicoes set produto_id = v_s10_b
      where id = v_composicao;
    elsif v_b100 is not null and not exists (
      select 1 from public.produto_composicoes where produto_id = v_s10_b and ativo
    ) then
      insert into public.produto_composicoes (produto_id, vigencia_inicio, ativo)
      values (v_s10_b, date '2026-09-16', true)
      returning id into v_composicao;
      insert into public.produto_composicao_itens
        (composicao_id, componente_produto_id, percentual, ordem)
      values
        (v_composicao, v_s10_a, 85, 1),
        (v_composicao, v_b100, 15, 2);
    end if;
  end if;

  if v_gas_aditivada is not null and v_gas_a is not null and v_anidro is not null then
    update public.produtos
    set nome = 'Gasolina C Aditivada',
        nome_dois = 'Gasolina C Aditivada',
        venda_direta = false,
        ativo = true
    where id = v_gas_aditivada;

    if not exists (
      select 1 from public.produto_composicoes
      where produto_id = v_gas_aditivada and ativo
    ) then
      insert into public.produto_composicoes (produto_id, vigencia_inicio, ativo)
      values (v_gas_aditivada, date '2026-09-16', true)
      returning id into v_composicao;
      insert into public.produto_composicao_itens
        (composicao_id, componente_produto_id, percentual, ordem)
      values
        (v_composicao, v_gas_a, 68, 1),
        (v_composicao, v_anidro, 32, 2);
    end if;
  end if;

  if v_hidratado is not null then
    update public.produtos
    set nome = 'Etanol Hidratado',
        nome_dois = 'Etanol Hidratado',
        venda_direta = true,
        ativo = true
    where id = v_hidratado;
  end if;

  if v_anidro is not null then
    update public.produtos
    set nome = 'Etanol Anidro', nome_dois = 'Etanol Anidro', venda_direta = false
    where id = v_anidro;
  end if;

  if v_b100 is not null then
    update public.produtos
    set nome = 'Biodiesel B100', nome_dois = 'Biodiesel B100', venda_direta = false
    where id = v_b100;
  end if;
end;
$$;

-- Garante o resultado final mesmo quando os dados foram migrados por atualização
-- direta dentro do bloco anterior.
update public.produtos p
set permite_compra = not exists (
      select 1 from public.produto_composicoes c where c.produto_id = p.id and c.ativo
    ),
    permite_venda = exists (
      select 1 from public.produto_composicoes c where c.produto_id = p.id and c.ativo
    ) or p.venda_direta,
    permite_transferencia = not exists (
      select 1 from public.produto_composicoes c where c.produto_id = p.id and c.ativo
    ),
    venda_direta = case when exists (
      select 1 from public.produto_composicoes c where c.produto_id = p.id and c.ativo
    ) then false else p.venda_direta end;

