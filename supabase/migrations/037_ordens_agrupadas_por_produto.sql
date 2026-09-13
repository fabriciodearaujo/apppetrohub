-- Novas ordens: um produto por ordem e uma movimentação com os compartimentos
-- que o compõem. Registros anteriores permanecem com a lista vazia.
alter table public.movimentacoes
  add column if not exists compartimentos jsonb not null default '[]'::jsonb;
alter table public.temp_e_dens
  add column if not exists medicoes_compartimentos jsonb not null default '[]'::jsonb;

alter table public.movimentacoes
  add constraint movimentacoes_compartimentos_array_check
  check (jsonb_typeof(compartimentos) = 'array');
alter table public.temp_e_dens
  add constraint temp_e_dens_compartimentos_array_check
  check (jsonb_typeof(medicoes_compartimentos) = 'array');

comment on column public.movimentacoes.compartimentos is
  'Origem auditável do agrupamento: numero, capacidade_l e quantidade_amb por compartimento. Vazio em registros legados/avulsos.';
comment on column public.temp_e_dens.medicoes_compartimentos is
  'Leituras individuais que originaram a média aritmética: numero, temp_amostra, densid_obs (kg/m³) e temp_ct.';

create or replace function public.validar_compartimentos_movimentacao()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_item jsonb;
  v_numeros integer[] := array[]::integer[];
  v_numero integer;
  v_total numeric := 0;
begin
  if tg_op = 'UPDATE' then
    if jsonb_array_length(old.compartimentos) > 0 then
      if new.compartimentos is distinct from old.compartimentos
        or new.produto_id is distinct from old.produto_id
        or new.ordem_id is distinct from old.ordem_id
        or new.n_compartimento is distinct from old.n_compartimento then
        raise exception 'Os compartimentos e o produto de uma movimentação agrupada não podem ser alterados.';
      end if;
      return new;
    end if;
  end if;

  if new.compartimentos is null or jsonb_typeof(new.compartimentos) <> 'array' then
    raise exception 'Informe os compartimentos como uma lista.';
  end if;
  if jsonb_array_length(new.compartimentos) = 0 then
    return new;
  end if;
  if new.ordem_id is null or new.produto_id is null then
    raise exception 'O agrupamento de compartimentos precisa de ordem e produto.';
  end if;
  for v_item in select value from jsonb_array_elements(new.compartimentos)
  loop
    if jsonb_typeof(v_item) <> 'object'
      or jsonb_typeof(v_item->'numero') is distinct from 'number'
      or jsonb_typeof(v_item->'capacidade_l') is distinct from 'number'
      or jsonb_typeof(v_item->'quantidade_amb') is distinct from 'number' then
      raise exception 'Informe número, capacidade e quantidade de cada compartimento.';
    end if;
    if (v_item->>'numero')::numeric <> trunc((v_item->>'numero')::numeric)
      or (v_item->>'numero')::numeric <= 0
      or (v_item->>'capacidade_l')::numeric <= 0
      or (v_item->>'quantidade_amb')::numeric <= 0
      or (v_item->>'quantidade_amb')::numeric > (v_item->>'capacidade_l')::numeric then
      raise exception 'Compartimento inválido: revise número, capacidade e quantidade ambiente.';
    end if;
    v_numero := (v_item->>'numero')::integer;
    if v_numero = any(v_numeros) then
      raise exception 'Um compartimento não pode aparecer duas vezes na movimentação.';
    end if;
    v_numeros := array_append(v_numeros, v_numero);
    v_total := v_total + (v_item->>'quantidade_amb')::numeric;
  end loop;
  if new.qtd_faturada is distinct from v_total then
    raise exception 'A quantidade da movimentação deve ser a soma dos compartimentos.';
  end if;
  new.n_compartimento := case when cardinality(v_numeros) = 1 then v_numeros[1] else null end;
  return new;
end;
$$;

create trigger movimentacoes_validar_compartimentos
before insert or update of compartimentos, produto_id, ordem_id, n_compartimento
on public.movimentacoes
for each row execute function public.validar_compartimentos_movimentacao();

create or replace function public.criar_ordens_por_produto(
  p_ordem jsonb,
  p_compartimentos jsonb
)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_usuario_id uuid := auth.uid();
  v_terminal_id uuid;
  v_empresa_id uuid;
  v_tipo text := p_ordem->>'tipo_op';
  v_sentido text := p_ordem->>'sentido';
  v_entrada boolean;
  v_data date;
  v_data_mov timestamptz;
  v_placas text[];
  v_item jsonb;
  v_numeros integer[] := array[]::integer[];
  v_numero integer;
  v_produto_id uuid;
  v_grupo record;
  v_ordem_id uuid;
  v_n_controle bigint;
  v_movimentacao_id uuid;
  v_valor_unit numeric := nullif(p_ordem->>'valor_unit', '')::numeric;
  v_valor_nf numeric := nullif(p_ordem->>'valor_nf', '')::numeric;
  v_quantidade_produtos integer;
  v_cliente text;
  v_pagamento text;
begin
  if v_usuario_id is null or not public.usuario_ativo() then
    raise exception 'É necessário um usuário ativo para criar a ordem.';
  end if;
  if jsonb_typeof(p_ordem) is distinct from 'object'
    or jsonb_typeof(p_compartimentos) is distinct from 'array' then
    raise exception 'Informe os dados da ordem e a lista de compartimentos.';
  end if;
  if jsonb_array_length(p_compartimentos) = 0 then
    raise exception 'Preencha ao menos um compartimento.';
  end if;
  if v_tipo is null or v_tipo not in ('compra', 'venda', 'outro')
    or v_sentido is null or v_sentido not in ('entrada', 'saida') then
    raise exception 'Tipo ou sentido da operação inválido.';
  end if;
  if (v_tipo = 'compra' and v_sentido <> 'entrada')
    or (v_tipo = 'venda' and v_sentido <> 'saida') then
    raise exception 'Compra deve ser entrada e venda deve ser saída.';
  end if;
  v_entrada := v_sentido = 'entrada';
  v_terminal_id := nullif(p_ordem->>'terminal_id', '')::uuid;
  v_empresa_id := nullif(p_ordem->>'empresa_id', '')::uuid;
  v_data := nullif(p_ordem->>'data_ordem', '')::date;
  if v_data is null then
    raise exception 'Informe a data da ordem.';
  end if;
  v_data_mov := (v_data + time '12:00:00') at time zone 'America/Sao_Paulo';
  if v_terminal_id is null or not exists (
    select 1 from public.terminais t where t.id = v_terminal_id and t.ativo
  ) or not public.escopo_terminal(v_terminal_id) then
    raise exception 'Selecione um terminal ativo ao qual você tenha acesso.';
  end if;
  if v_empresa_id is not null and not exists (
    select 1 from public.empresas e where e.id = v_empresa_id and e.ativo
  ) then
    raise exception 'Selecione uma empresa ativa.';
  end if;
  if jsonb_typeof(p_ordem->'placa') is distinct from 'array' then
    raise exception 'Informe as placas do veículo e dos reboques.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_ordem->'placa') p where jsonb_typeof(p.value) <> 'string') then
    raise exception 'Placa inválida.';
  end if;
  select array_agg(regexp_replace(upper(p.value), '[^A-Z0-9]', '', 'g') order by p.pos)
  into v_placas
  from jsonb_array_elements_text(p_ordem->'placa') with ordinality p(value, pos);
  if coalesce(cardinality(v_placas), 0) not between 1 and 3
    or exists (select 1 from unnest(v_placas) p where length(p) < 6)
    or (select count(distinct p) from unnest(v_placas) p) <> cardinality(v_placas) then
    raise exception 'Informe placas válidas e diferentes para o veículo e os reboques.';
  end if;
  if coalesce(v_valor_unit, 0) < 0 or coalesce(v_valor_nf, 0) < 0
    or coalesce(v_valor_unit, 0)::text in ('NaN', 'Infinity', '-Infinity')
    or coalesce(v_valor_nf, 0)::text in ('NaN', 'Infinity', '-Infinity') then
    raise exception 'Os valores da nota fiscal devem ser números não negativos.';
  end if;

  for v_item in select value from jsonb_array_elements(p_compartimentos)
  loop
    if jsonb_typeof(v_item) <> 'object'
      or jsonb_typeof(v_item->'numero') is distinct from 'number'
      or jsonb_typeof(v_item->'capacidade_l') is distinct from 'number'
      or jsonb_typeof(v_item->'quantidade_amb') is distinct from 'number'
      or nullif(v_item->>'produto_id', '') is null then
      raise exception 'Preencha produto, número, capacidade e quantidade de cada compartimento.';
    end if;
    if (v_item->>'numero')::numeric <> trunc((v_item->>'numero')::numeric)
      or (v_item->>'numero')::numeric <= 0
      or (v_item->>'capacidade_l')::numeric <= 0
      or (v_item->>'quantidade_amb')::numeric <= 0
      or (v_item->>'quantidade_amb')::numeric > (v_item->>'capacidade_l')::numeric then
      raise exception 'Compartimento inválido: a quantidade deve ser positiva e não ultrapassar a capacidade.';
    end if;
    v_numero := (v_item->>'numero')::integer;
    if v_numero = any(v_numeros) then
      raise exception 'Um compartimento não pode ser enviado duas vezes.';
    end if;
    v_numeros := array_append(v_numeros, v_numero);
    v_produto_id := (v_item->>'produto_id')::uuid;
    if not exists (select 1 from public.produtos p where p.id = v_produto_id and p.ativo) then
      raise exception 'Selecione um produto ativo para todos os compartimentos.';
    end if;
  end loop;

  select count(distinct c->>'produto_id') into v_quantidade_produtos
  from jsonb_array_elements(p_compartimentos) c;
  if v_quantidade_produtos > 1 and (v_valor_unit is not null or v_valor_nf is not null) then
    raise exception 'Para produtos diferentes, informe os valores em notas fiscais separadas por produto.';
  end if;

  for v_grupo in
    select (c->>'produto_id')::uuid as produto,
      sum((c->>'quantidade_amb')::numeric) as quantidade,
      jsonb_agg(jsonb_build_object(
        'numero', (c->>'numero')::integer,
        'capacidade_l', (c->>'capacidade_l')::numeric,
        'quantidade_amb', (c->>'quantidade_amb')::numeric
      ) order by (c->>'numero')::integer) as compartimentos,
      count(*) as grupo_contagem,
      min(nullif(btrim(c->>'cliente'), '')) as cliente,
      min(nullif(btrim(c->>'forma_pagamento'), '')) as pagamento,
      count(distinct lower(coalesce(nullif(btrim(c->>'cliente'), ''), ''))) as clientes,
      count(distinct coalesce(nullif(btrim(c->>'forma_pagamento'), ''), '')) as pagamentos
    from jsonb_array_elements(p_compartimentos) c
    group by (c->>'produto_id')::uuid
    order by min((c->>'numero')::integer)
  loop
    if v_grupo.clientes > 1 or v_grupo.pagamentos > 1 then
      raise exception 'Compartimentos do mesmo produto devem ter o mesmo cliente e forma de pagamento. Crie ordens separadas quando forem diferentes.';
    end if;
    v_cliente := coalesce(v_grupo.cliente,
      nullif(btrim(case when v_entrada then p_ordem->>'origem' else p_ordem->>'destino' end), ''));
    v_pagamento := v_grupo.pagamento;

    insert into public.ordens (
      empresa_id, usuario_id, tipo, data_ordem, terminal_id,
      terminal_id_orig, terminal_id_dest, veic_parcial, status_term_orig, status_term_dest
    ) values (
      v_empresa_id, v_usuario_id, v_tipo, v_data, v_terminal_id,
      case when v_entrada then null else v_terminal_id end,
      case when v_entrada then v_terminal_id else null end,
      coalesce((p_ordem->>'veic_parcial')::boolean, false)
        or v_grupo.grupo_contagem < jsonb_array_length(p_compartimentos), '1', '1'
    ) returning id, ordens.n_controle into v_ordem_id, v_n_controle;

    if nullif(btrim(p_ordem->>'nota_fiscal'), '') is not null then
      insert into public.notas_fiscais (
        ordem_id, origem, nota_fiscal, data_emissao, quantidade_amb,
        quantidade_20, produto_id, valor_unit, valor_nf
      ) values (
        v_ordem_id, nullif(btrim(p_ordem->>'origem'), ''), btrim(p_ordem->>'nota_fiscal'),
        nullif(p_ordem->>'data_emissao', '')::date, v_grupo.quantidade,
        null, v_grupo.produto, v_valor_unit, v_valor_nf
      );
    end if;
    insert into public.movimentacoes (
      ordem_id, tipo_op, tipo_mov, tipo_mov_orig, tipo_mov_dest, produto_id,
      qtd_faturada, saida_amb, saida_vinte, entrada_amb, entrada_vinte,
      cliente, forma_pagamento, nota_fiscal, placa, motorista_id, transportadora_id,
      seta_carregada, status_circuito_orig, status_circuito_dest, valor_unit, valor_nf,
      usuario_id, empresa_id, data_mov, data_descarga, terminal_orig_id, terminal_dest_id,
      descricao, compartimentos
    ) values (
      v_ordem_id, v_tipo, v_sentido,
      case when v_entrada then null else 'saida' end,
      case when v_entrada then 'entrada' else null end,
      v_grupo.produto, v_grupo.quantidade,
      case when v_entrada then 0 else v_grupo.quantidade end, null,
      case when v_entrada then v_grupo.quantidade else 0 end, null,
      v_cliente, v_pagamento, nullif(btrim(p_ordem->>'nota_fiscal'), ''), v_placas,
      nullif(p_ordem->>'motorista_id', '')::uuid, nullif(p_ordem->>'transportadora_id', '')::uuid,
      v_entrada, '1', '1', v_valor_unit, v_valor_nf, v_usuario_id, v_empresa_id,
      v_data_mov, case when v_entrada then v_data_mov else null end,
      case when v_entrada then null else v_terminal_id end,
      case when v_entrada then v_terminal_id else null end,
      coalesce(nullif(btrim(p_ordem->>'descricao'), ''), 'ordem circuito (' || v_tipo || ')'),
      v_grupo.compartimentos
    ) returning id into v_movimentacao_id;
    return query select v_ordem_id, v_n_controle, v_grupo.produto::uuid, v_movimentacao_id;
  end loop;
end;
$$;

revoke all on function public.criar_ordens_por_produto(jsonb, jsonb) from public;
grant execute on function public.criar_ordens_por_produto(jsonb, jsonb) to authenticated;

create or replace function public.calcular_medicao_compartimentos()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_mov public.movimentacoes%rowtype;
  v_ordem public.ordens%rowtype;
  v_terminal_id uuid;
  v_item jsonb;
  v_numeros integer[] := array[]::integer[];
  v_numero integer;
  v_normalizadas jsonb := '[]'::jsonb;
  v_temp numeric;
  v_dens numeric;
  v_ct numeric;
  v_alcool boolean;
begin
  if tg_op = 'UPDATE' then
    if new.medicoes_compartimentos is distinct from old.medicoes_compartimentos then
      raise exception 'As leituras individuais da medição são imutáveis. Cancele e registre uma nova medição.';
    end if;
    return new;
  end if;
  if new.medicoes_compartimentos is null
    or jsonb_typeof(new.medicoes_compartimentos) <> 'array' then
    raise exception 'Informe as medições dos compartimentos como uma lista.';
  end if;
  if new.movimentacao_id is not null then
    select * into v_mov from public.movimentacoes where id = new.movimentacao_id;
    if not found then
      raise exception 'Movimentação não encontrada para registrar a medição.';
    end if;
  end if;
  if jsonb_array_length(new.medicoes_compartimentos) = 0 then
    if new.escopo = 'veiculo' and coalesce(jsonb_array_length(v_mov.compartimentos), 0) > 1 then
      raise exception 'Informe as leituras individuais de todos os compartimentos desta movimentação.';
    end if;
    return new;
  end if;
  if new.escopo <> 'veiculo' or v_mov.id is null
    or jsonb_array_length(v_mov.compartimentos) = 0 then
    raise exception 'As leituras por compartimento precisam de uma movimentação com compartimentos vinculados.';
  end if;
  select * into v_ordem from public.ordens where id = v_mov.ordem_id;
  if not found or new.ordem_id is distinct from v_ordem.id
    or new.produto_id is distinct from v_mov.produto_id then
    raise exception 'Ordem ou produto da medição difere da movimentação selecionada.';
  end if;
  if new.etapa = 'destino' then
    v_terminal_id := coalesce(v_mov.terminal_dest_id, v_ordem.terminal_id_dest);
  elsif new.etapa = 'origem' then
    v_terminal_id := coalesce(v_mov.terminal_orig_id, v_ordem.terminal_id_orig);
  else
    raise exception 'Etapa da medição inválida.';
  end if;
  if v_terminal_id is null or new.terminal_id is distinct from v_terminal_id then
    raise exception 'O terminal e a etapa da medição devem corresponder à movimentação.';
  end if;
  if jsonb_array_length(new.medicoes_compartimentos) <> jsonb_array_length(v_mov.compartimentos) then
    raise exception 'Informe exatamente uma leitura para cada compartimento da movimentação.';
  end if;
  for v_item in select value from jsonb_array_elements(new.medicoes_compartimentos)
  loop
    if jsonb_typeof(v_item) <> 'object'
      or jsonb_typeof(v_item->'numero') is distinct from 'number'
      or jsonb_typeof(v_item->'temp_amostra') is distinct from 'number'
      or jsonb_typeof(v_item->'densid_obs') is distinct from 'number'
      or jsonb_typeof(v_item->'temp_ct') is distinct from 'number' then
      raise exception 'Informe número, temperatura da amostra, densidade e temperatura CT de cada compartimento.';
    end if;
    if (v_item->>'numero')::numeric <> trunc((v_item->>'numero')::numeric) then
      raise exception 'Número de compartimento inválido.';
    end if;
    v_numero := (v_item->>'numero')::integer;
    if v_numero = any(v_numeros) or not exists (
      select 1 from jsonb_array_elements(v_mov.compartimentos) c where (c->>'numero')::integer = v_numero
    ) then
      raise exception 'As leituras devem corresponder aos compartimentos da movimentação, sem duplicidades.';
    end if;
    v_numeros := array_append(v_numeros, v_numero);
    v_temp := (v_item->>'temp_amostra')::numeric;
    v_ct := (v_item->>'temp_ct')::numeric;
    v_dens := (v_item->>'densid_obs')::numeric;
    if v_dens <= 0 then
      raise exception 'A densidade observada deve ser maior que zero.';
    end if;
    if v_dens < 10 then v_dens := v_dens * 1000; end if;
    v_normalizadas := v_normalizadas || jsonb_build_array(jsonb_build_object(
      'numero', v_numero, 'temp_amostra', v_temp, 'densid_obs', v_dens, 'temp_ct', v_ct
    ));
  end loop;
  select jsonb_agg(c order by (c->>'numero')::integer),
    avg((c->>'temp_amostra')::numeric), avg((c->>'densid_obs')::numeric), avg((c->>'temp_ct')::numeric)
  into new.medicoes_compartimentos, new.temp_amostra, new.densid_obs, new.temp_ct
  from jsonb_array_elements(v_normalizadas) c;

  -- Usa os mesmos lookups oficiais do fluxo individual, depois de obter a
  -- média aritmética. O FCV não é a média dos fatores dos compartimentos.
  select coalesce(p.tabela_alcool, false) into v_alcool
  from public.produtos p where p.id = new.produto_id;
  if v_alcool then
    select t.densid_vinte into new.densidade_20c
    from public.lookup_tcd_alcool(new.temp_amostra, new.densid_obs) t;
    select t.fcv into new.fator_correcao
    from public.lookup_tcv_alcool(new.temp_ct, new.densidade_20c) t;
  else
    select t.densid_vinte into new.densidade_20c
    from public.lookup_tcd_petroleo(new.temp_amostra, new.densid_obs) t;
    select t.fcv into new.fator_correcao
    from public.lookup_tcv_petroleo(new.temp_ct, new.densidade_20c) t;
  end if;
  if new.densidade_20c is null or new.fator_correcao is null or new.fator_correcao <= 0 then
    raise exception 'As tabelas de conversão não estão disponíveis para calcular esta medição.';
  end if;
  new.placa := v_mov.placa[1];
  return new;
end;
$$;

create trigger temp_e_dens_calcular_compartimentos
before insert or update on public.temp_e_dens
for each row execute function public.calcular_medicao_compartimentos();

-- Medições horárias continuam atendendo vendas com um compartimento. Qualquer
-- grupo com dois ou mais exige leituras individuais da movimentação exata.
create or replace function public.buscar_medicao_laboratorio(
  p_ordem_id uuid,
  p_movimentacao_id uuid,
  p_tipo_analise text,
  p_momento timestamptz default now()
)
returns setof public.temp_e_dens
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_ordem public.ordens%rowtype;
  v_movimentacao public.movimentacoes%rowtype;
  v_terminal_id uuid;
  v_escopo text;
begin
  if p_tipo_analise not in ('origem', 'destino') then
    raise exception 'Tipo de análise inválido para buscar a medição.';
  end if;
  select * into v_ordem from public.ordens where id = p_ordem_id;
  if not found then raise exception 'Ordem não encontrada para buscar a medição.'; end if;
  select * into v_movimentacao from public.movimentacoes
  where id = p_movimentacao_id and movimentacoes.ordem_id = p_ordem_id;
  if not found then raise exception 'Movimentação não encontrada para buscar a medição.'; end if;
  v_terminal_id := case when p_tipo_analise = 'destino'
    then coalesce(v_movimentacao.terminal_dest_id, v_ordem.terminal_id_dest, v_ordem.terminal_id)
    else coalesce(v_movimentacao.terminal_orig_id, v_ordem.terminal_id_orig, v_ordem.terminal_id) end;
  v_escopo := case
    when jsonb_array_length(v_movimentacao.compartimentos) > 1 then 'veiculo'
    when v_ordem.tipo = 'venda' and p_tipo_analise = 'origem' then 'horaria'
    else 'veiculo'
  end;
  return query
  select medicao.* from public.temp_e_dens medicao
  where medicao.status = 'aprovada'
    and medicao.escopo = v_escopo
    and medicao.etapa = p_tipo_analise
    and medicao.terminal_id = v_terminal_id
    and medicao.produto_id = v_movimentacao.produto_id
    and medicao.data_hora_medicao <= p_momento
    and medicao.validade_ate >= p_momento
    and (
      v_escopo = 'horaria'
      or medicao.movimentacao_id = v_movimentacao.id
      or medicao.ordem_id = v_ordem.id
      or exists (
        select 1 from unnest(coalesce(v_movimentacao.placa, array[]::text[])) as placa_mov
        where regexp_replace(upper(placa_mov), '[^A-Z0-9]', '', 'g')
          = regexp_replace(upper(coalesce(medicao.placa, '')), '[^A-Z0-9]', '', 'g')
      )
    )
    and (
      v_escopo = 'horaria'
      or jsonb_array_length(v_movimentacao.compartimentos) <= 1
      or (
        medicao.movimentacao_id = v_movimentacao.id
        and medicao.ordem_id = v_ordem.id
        and jsonb_array_length(medicao.medicoes_compartimentos) = jsonb_array_length(v_movimentacao.compartimentos)
      )
    )
  order by case when medicao.movimentacao_id = v_movimentacao.id then 0 else 1 end,
    case when medicao.ordem_id = v_ordem.id then 0 else 1 end,
    medicao.data_hora_medicao desc
  limit 1;
end;
$$;

-- Executa antes do trigger que aplica a medição oficial e movimenta o estoque.
-- Os gatilhos existentes continuam realizando um único lançamento por movimento.
create or replace function public.validar_certificado_compartimentos()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_mov public.movimentacoes%rowtype;
  v_terminal uuid;
begin
  if new.status = 'cancelada' or new.movimentacao_id is null then return new; end if;
  select * into v_mov from public.movimentacoes where id = new.movimentacao_id;
  if not found or jsonb_array_length(v_mov.compartimentos) = 0 then return new; end if;
  v_terminal := case when new.tipo_analise = 'destino' then v_mov.terminal_dest_id else v_mov.terminal_orig_id end;
  if new.ordem_id is distinct from v_mov.ordem_id
    or new.produto_id is distinct from v_mov.produto_id
    or v_terminal is null or new.terminal_id is distinct from v_terminal then
    raise exception 'O certificado deve usar a ordem, produto, terminal e etapa da movimentação agrupada.';
  end if;
  new.n_compartimento := v_mov.n_compartimento;
  return new;
end;
$$;

create trigger ordens_analises_00_validar_compartimentos
before insert on public.ordens_analises
for each row execute function public.validar_certificado_compartimentos();

notify pgrst, 'reload schema';
