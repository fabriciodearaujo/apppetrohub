-- Reinicia os cadastros da Gestão de Frota e permite que a criação de uma
-- ordem cadastre automaticamente cavalo, reboques, compartimentos e conjunto.
-- O cadastro e a ordem participam da mesma transação.

do $$
declare
  v_conjuntos bigint;
  v_veiculos bigint;
  v_motoristas bigint;
  v_transportadoras bigint;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_limpeza_frota_20260919'));

  select count(*) into v_conjuntos from public.conjuntos;
  select count(*) into v_veiculos from public.veiculos;
  select count(*) into v_motoristas from public.motoristas;
  select count(*) into v_transportadoras from public.transportadoras;

  delete from public.conjuntos;
  delete from public.veiculos;
  delete from public.motoristas;
  delete from public.transportadoras;

  if exists (select 1 from public.conjuntos)
    or exists (select 1 from public.veiculos)
    or exists (select 1 from public.motoristas)
    or exists (select 1 from public.transportadoras) then
    raise exception 'Limpeza da gestão de frota cancelada: restaram registros.';
  end if;

  raise notice
    'Gestão de frota limpa: % conjuntos, % veículos/reboques, % motoristas e % transportadoras removidos.',
    v_conjuntos, v_veiculos, v_motoristas, v_transportadoras;
end;
$$;

create or replace function public.cadastrar_frota_da_ordem(p_frota jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cavalo_placa text;
  v_cavalo_id uuid;
  v_reboque record;
  v_reboque_placa text;
  v_reboque_id uuid;
  v_reboque_um_id uuid;
  v_reboque_dois_id uuid;
  v_capacidades_m3 numeric[];
  v_capacidade_reboque_l numeric;
  v_total_l numeric := 0;
  v_conjunto_id uuid;
  v_motorista_id uuid;
  v_transportadora_id uuid;
  v_placas_reboques text[] := array[]::text[];
begin
  if auth.uid() is null
    or not public.usuario_ativo()
    or not public.pode_escrever_tabela('ordens') then
    raise exception 'Usuário sem permissão para criar ordens e cadastrar a frota operacional.';
  end if;

  if jsonb_typeof(p_frota) is distinct from 'object'
    or jsonb_typeof(p_frota->'reboques') is distinct from 'array' then
    raise exception 'Informe o veículo e os reboques utilizados na ordem.';
  end if;

  v_cavalo_placa := regexp_replace(upper(coalesce(p_frota->>'cavalo_placa', '')), '[^A-Z0-9]', '', 'g');
  if length(v_cavalo_placa) < 6 then
    raise exception 'Informe uma placa válida para o veículo/cavalo.';
  end if;
  if jsonb_array_length(p_frota->'reboques') not between 1 and 2 then
    raise exception 'Informe um ou dois reboques para cadastrar o conjunto.';
  end if;

  v_motorista_id := nullif(p_frota->>'motorista_id', '')::uuid;
  v_transportadora_id := nullif(p_frota->>'transportadora_id', '')::uuid;

  if v_motorista_id is not null
    and not exists (select 1 from public.motoristas where id = v_motorista_id) then
    v_motorista_id := null;
  end if;
  if v_transportadora_id is not null
    and not exists (select 1 from public.transportadoras where id = v_transportadora_id) then
    v_transportadora_id := null;
  end if;

  insert into public.veiculos (placa, tanques, transportadora_id, tipo, status)
  values (v_cavalo_placa, '{}'::numeric[], v_transportadora_id, 'terceiro', 'ativo')
  on conflict (placa) do update
  set status = 'ativo',
      transportadora_id = coalesce(public.veiculos.transportadora_id, excluded.transportadora_id)
  returning id into v_cavalo_id;

  for v_reboque in
    select item, pos
    from jsonb_array_elements(p_frota->'reboques') with ordinality r(item, pos)
    order by pos
  loop
    if jsonb_typeof(v_reboque.item) is distinct from 'object'
      or jsonb_typeof(v_reboque.item->'capacidades_l') is distinct from 'array'
      or jsonb_array_length(v_reboque.item->'capacidades_l') = 0 then
      raise exception 'Informe os compartimentos de todos os reboques.';
    end if;

    v_reboque_placa := regexp_replace(
      upper(coalesce(v_reboque.item->>'placa', '')), '[^A-Z0-9]', '', 'g'
    );
    if length(v_reboque_placa) < 6 then
      raise exception 'Informe uma placa válida para todos os reboques.';
    end if;
    if v_reboque_placa = any(v_placas_reboques) then
      raise exception 'O mesmo reboque não pode ser informado duas vezes.';
    end if;
    v_placas_reboques := array_append(v_placas_reboques, v_reboque_placa);

    if exists (
      select 1
      from jsonb_array_elements_text(v_reboque.item->'capacidades_l') capacidade
      where capacidade::numeric <= 0
        or capacidade::numeric > 200000
        or capacidade::numeric::text in ('NaN', 'Infinity', '-Infinity')
    ) then
      raise exception 'As capacidades dos compartimentos devem ser positivas e informadas em litros.';
    end if;

    select array_agg(round(capacidade::numeric / 1000, 3) order by pos),
      sum(capacidade::numeric)
    into v_capacidades_m3, v_capacidade_reboque_l
    from jsonb_array_elements_text(v_reboque.item->'capacidades_l')
      with ordinality c(capacidade, pos);

    v_total_l := v_total_l + v_capacidade_reboque_l;

    if v_reboque_placa = v_cavalo_placa then
      update public.veiculos
      set tanques = v_capacidades_m3,
          tipo = case when tipo like 'reboque_%' then 'terceiro' else tipo end,
          status = 'ativo'
      where id = v_cavalo_id
      returning id into v_reboque_id;
    else
      insert into public.veiculos (placa, tanques, tipo, status)
      values (v_reboque_placa, v_capacidades_m3, 'reboque_terceiro', 'ativo')
      on conflict (placa) do update
      set tanques = excluded.tanques,
          tipo = case
            when public.veiculos.tipo like 'reboque_%' then public.veiculos.tipo
            else 'reboque_terceiro'
          end,
          status = 'ativo'
      returning id into v_reboque_id;
    end if;

    if v_reboque.pos = 1 then
      v_reboque_um_id := v_reboque_id;
    else
      v_reboque_dois_id := v_reboque_id;
    end if;
  end loop;

  select c.id into v_conjunto_id
  from public.conjuntos c
  where c.cavalo_id = v_cavalo_id
    and c.reboque_um_id = v_reboque_um_id
    and c.reboque_dois_id is not distinct from v_reboque_dois_id
  order by c.updated_at desc
  limit 1;

  if v_conjunto_id is null then
    insert into public.conjuntos (
      motorista_id, cavalo_id, reboque_um_id, reboque_dois_id,
      capacidade_total, observacao
    ) values (
      v_motorista_id, v_cavalo_id, v_reboque_um_id, v_reboque_dois_id,
      v_total_l, 'Cadastro automático realizado durante a criação da ordem.'
    ) returning id into v_conjunto_id;
  else
    update public.conjuntos
    set motorista_id = coalesce(v_motorista_id, motorista_id),
        capacidade_total = v_total_l,
        updated_at = now()
    where id = v_conjunto_id;
  end if;

  return jsonb_build_object(
    'cavalo_id', v_cavalo_id,
    'reboque_um_id', v_reboque_um_id,
    'reboque_dois_id', v_reboque_dois_id,
    'conjunto_id', v_conjunto_id
  );
end;
$$;

revoke all on function public.cadastrar_frota_da_ordem(jsonb) from public;
grant execute on function public.cadastrar_frota_da_ordem(jsonb) to authenticated;

create or replace function public.criar_ordens_e_cadastrar_frota(
  p_ordem jsonb,
  p_compartimentos jsonb,
  p_frota jsonb
)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform public.cadastrar_frota_da_ordem(p_frota);

  return query
  select criada.ordem_id, criada.n_controle, criada.produto_id, criada.movimentacao_id
  from public.criar_ordens_por_alocacao(p_ordem, p_compartimentos) criada;
end;
$$;

revoke all on function public.criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb) from public;
grant execute on function public.criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb) to authenticated;

comment on function public.cadastrar_frota_da_ordem(jsonb) is
  'Cadastra ou atualiza cavalo, reboques, compartimentos e conjunto informados na criação da ordem.';
comment on function public.criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb) is
  'Cria a frota mínima e as ordens na mesma transação.';

notify pgrst, 'reload schema';
