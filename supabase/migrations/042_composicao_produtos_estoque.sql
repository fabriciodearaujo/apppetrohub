-- Produtos compostos: regra versionada de formulação e decomposição física
-- das saídas certificadas. A ordem, a análise e o certificado continuam
-- únicos; somente o livro de estoque recebe uma saída por componente.

create table public.produto_composicoes (
  id uuid primary key default gen_random_uuid(),
  produto_id uuid not null references public.produtos (id) on delete restrict,
  vigencia_inicio date not null,
  vigencia_fim date,
  ativo boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint produto_composicoes_vigencia_check
    check (vigencia_fim is null or vigencia_fim >= vigencia_inicio),
  unique (produto_id, vigencia_inicio)
);

create table public.produto_composicao_itens (
  id uuid primary key default gen_random_uuid(),
  composicao_id uuid not null references public.produto_composicoes (id) on delete cascade,
  componente_produto_id uuid not null references public.produtos (id) on delete restrict,
  percentual numeric(9, 6) not null,
  ordem integer not null default 0,
  created_at timestamptz not null default now(),
  constraint produto_composicao_itens_percentual_check
    check (percentual > 0 and percentual <= 100),
  unique (composicao_id, componente_produto_id)
);

create index produto_composicoes_produto_vigencia_idx
  on public.produto_composicoes (produto_id, vigencia_inicio desc);
create index produto_composicao_itens_composicao_idx
  on public.produto_composicao_itens (composicao_id, ordem, id);

create trigger produto_composicoes_set_updated_at
before update on public.produto_composicoes
for each row execute function public.set_updated_at();

alter table public.produto_composicoes enable row level security;
alter table public.produto_composicao_itens enable row level security;

create policy "produto_composicoes_select" on public.produto_composicoes
  for select to authenticated using (true);
create policy "produto_composicoes_admin_write" on public.produto_composicoes
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "produto_composicao_itens_select" on public.produto_composicao_itens
  for select to authenticated using (true);
create policy "produto_composicao_itens_admin_write" on public.produto_composicao_itens
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

comment on table public.produto_composicoes is
  'Versões da formulação física de um produto comercial, com vigência própria.';
comment on table public.produto_composicao_itens is
  'Produtos físicos e percentuais que compõem uma versão da formulação.';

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
    raise exception 'Informe pelo menos dois componentes.';
  end if;

  for v_item in select value from jsonb_array_elements(p_itens)
  loop
    if nullif(v_item->>'produto_id', '') is null
      or nullif(v_item->>'percentual', '') is null then
      raise exception 'Preencha o produto e o percentual de todos os componentes.';
    end if;
    if (v_item->>'produto_id')::uuid = p_produto_id then
      raise exception 'O produto composto não pode ser componente de si mesmo.';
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

alter table public.ordens_analises
  add column if not exists componentes_estoque jsonb not null default '[]'::jsonb;

alter table public.ordens_analises
  add constraint ordens_analises_componentes_estoque_array_check
  check (jsonb_typeof(componentes_estoque) = 'array');

comment on column public.ordens_analises.componentes_estoque is
  'Snapshot imutável da composição e dos tanques usados na baixa física do certificado.';

drop index if exists public.movimentacoes_tanque_analise_mov_idx;
create unique index movimentacoes_tanque_analise_mov_tanque_idx
  on public.movimentacoes_tanque (analise_id, movimentacao_id, tanque_id)
  where analise_id is not null;

create or replace function public.validar_integridade_certificado_estoque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_produto_id uuid;
  v_composicao public.produto_composicoes%rowtype;
  v_item jsonb;
  v_componente record;
  v_data date;
  v_quantidade integer := 0;
  v_volume_referencia numeric := 0;
  v_volume_ambiente numeric := 0;
  v_volume_vinte numeric := 0;
  v_percentual_total numeric := 0;
  v_componentes_amb_distribuido numeric := 0;
  v_componentes_vinte_distribuido numeric := 0;
  v_qtd_componentes integer := 0;
  v_indice_componente integer := 0;
  v_volume_item_amb numeric := 0;
  v_volume_item_vinte numeric := 0;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
begin
  if new.ordem_id is null or new.status = 'cancelada' then
    return new;
  end if;

  if tg_op = 'UPDATE'
    and old.status <> 'cancelada'
    and new.componentes_estoque is distinct from old.componentes_estoque then
    raise exception 'A composição física de um certificado emitido é imutável.';
  end if;

  if new.produto_id is not null then
    v_produto_id := new.produto_id;
  elsif new.movimentacao_id is not null then
    select m.produto_id into v_produto_id
    from public.movimentacoes m where m.id = new.movimentacao_id;
  end if;
  if v_produto_id is null then
    raise exception 'O certificado precisa ter um produto vinculado.';
  end if;

  select count(*), coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_quantidade, v_volume_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id
    and ((new.produto_id is not null and m.produto_id = new.produto_id)
      or (new.produto_id is null and m.id = new.movimentacao_id));
  if v_quantidade = 0 then
    raise exception 'Nenhuma movimentação foi encontrada para o certificado.';
  end if;

  if new.tipo_analise = 'origem' then
    v_volume_ambiente := coalesce(new.origem_ambiente, v_volume_referencia);
    v_volume_vinte := coalesce(new.origem_20c, 0);
  elsif new.tipo_analise = 'destino' then
    v_volume_ambiente := coalesce(new.destino_ambiente, v_volume_referencia);
    v_volume_vinte := coalesce(new.destino_20c, 0);
  else
    raise exception 'Tipo de análise inválido para movimentar o estoque.';
  end if;
  if v_volume_ambiente <= 0 or v_volume_vinte <= 0 then
    raise exception 'Os volumes ambiente e a 20 °C do certificado devem ser maiores que zero.';
  end if;

  v_data := coalesce(new.data_analise, current_date);
  if new.tipo_analise = 'origem' then
    select * into v_composicao
    from public.produto_composicoes c
    where c.produto_id = v_produto_id
      and c.ativo
      and c.vigencia_inicio <= v_data
      and (c.vigencia_fim is null or c.vigencia_fim >= v_data)
    order by c.vigencia_inicio desc
    limit 1;
  end if;

  if found then
    if jsonb_array_length(new.componentes_estoque) < 2 then
      raise exception 'Selecione os tanques de todos os componentes do produto.';
    end if;
    if new.tanque_id is null then
      raise exception 'O certificado composto precisa registrar um tanque principal.';
    end if;

    select count(*) into v_qtd_componentes
    from public.produto_composicao_itens where composicao_id = v_composicao.id;

    for v_componente in
      select i.componente_produto_id, i.percentual, i.ordem
      from public.produto_composicao_itens i
      where i.composicao_id = v_composicao.id
      order by i.ordem, i.id
    loop
      v_indice_componente := v_indice_componente + 1;
      select value into v_item
      from jsonb_array_elements(new.componentes_estoque)
      where value->>'produto_id' = v_componente.componente_produto_id::text
        and value->>'composicao_id' = v_composicao.id::text
      limit 1;
      if v_item is null then
        raise exception 'A seleção de tanques não corresponde à composição vigente.';
      end if;
      if abs((v_item->>'percentual')::numeric - v_componente.percentual) > 0.000001 then
        raise exception 'O percentual de um componente foi alterado. Atualize a composição cadastrada.';
      end if;
      v_percentual_total := v_percentual_total + v_componente.percentual;

      select * into v_tanque from public.tanques
      where id = (v_item->>'tanque_id')::uuid for update;
      if not found or v_tanque.status <> 'Em operação' then
        raise exception 'Um dos tanques componentes não existe ou não está em operação.';
      end if;
      if new.terminal_id is null or v_tanque.terminal_id is distinct from new.terminal_id then
        raise exception 'Todos os tanques componentes devem pertencer ao terminal do certificado.';
      end if;
      if v_tanque.produto_id is distinct from v_componente.componente_produto_id then
        raise exception 'O produto de um dos tanques não corresponde ao componente cadastrado.';
      end if;

      if v_indice_componente = v_qtd_componentes then
        v_volume_item_amb := round(v_volume_ambiente - v_componentes_amb_distribuido, 3);
        v_volume_item_vinte := v_volume_vinte - v_componentes_vinte_distribuido;
      else
        v_volume_item_amb := round(v_volume_ambiente * v_componente.percentual / 100, 3);
        v_volume_item_vinte := round(v_volume_vinte * v_componente.percentual / 100);
      end if;
      v_componentes_amb_distribuido := v_componentes_amb_distribuido + v_volume_item_amb;
      v_componentes_vinte_distribuido := v_componentes_vinte_distribuido + v_volume_item_vinte;
      select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
             coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
      into v_saldo_ambiente, v_saldo_vinte
      from public.movimentacoes_tanque mt
      where mt.tanque_id = v_tanque.id and mt.analise_id is distinct from new.id;

      if v_saldo_ambiente - v_volume_item_amb < v_tanque.lastro then
        raise exception 'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
          v_tanque.referencia, greatest(v_saldo_ambiente - v_tanque.lastro, 0), v_volume_item_amb;
      end if;
      if v_saldo_vinte - v_volume_item_vinte < 0 then
        raise exception 'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
          v_tanque.referencia, v_saldo_vinte, v_volume_item_vinte;
      end if;
    end loop;

    if (select count(*) from public.produto_composicao_itens where composicao_id = v_composicao.id)
      <> jsonb_array_length(new.componentes_estoque)
      or abs(v_percentual_total - 100) > 0.000001 then
      raise exception 'A composição vigente está incompleta ou não totaliza 100 por cento.';
    end if;
    return new;
  end if;

  if jsonb_array_length(new.componentes_estoque) > 0 then
    raise exception 'Não há composição vigente para este produto e data.';
  end if;
  if new.tanque_id is null then
    raise exception 'Selecione o tanque que será movimentado pelo certificado.';
  end if;

  select * into v_tanque from public.tanques where id = new.tanque_id for update;
  if not found or v_tanque.status <> 'Em operação' then
    raise exception 'O tanque selecionado não existe ou não está em operação.';
  end if;
  if new.terminal_id is null or v_tanque.terminal_id is distinct from new.terminal_id then
    raise exception 'O tanque selecionado não pertence ao terminal do certificado.';
  end if;
  if v_tanque.produto_id is distinct from v_produto_id then
    raise exception 'O produto do tanque é diferente do produto do certificado.';
  end if;

  select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
         coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_saldo_ambiente, v_saldo_vinte
  from public.movimentacoes_tanque mt
  where mt.tanque_id = new.tanque_id and mt.analise_id is distinct from new.id;

  if new.tipo_analise = 'origem' then
    if v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro then
      raise exception 'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
        v_tanque.referencia, greatest(v_saldo_ambiente - v_tanque.lastro, 0), v_volume_ambiente;
    end if;
    if v_saldo_vinte - v_volume_vinte < 0 then
      raise exception 'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
        v_tanque.referencia, v_saldo_vinte, v_volume_vinte;
    end if;
  elsif v_saldo_ambiente + v_volume_ambiente > v_tanque.capacidade then
    raise exception 'Capacidade insuficiente no tanque %. Espaço livre: % L; entrada solicitada: % L.',
      v_tanque.referencia, greatest(v_tanque.capacidade - v_saldo_ambiente, 0), v_volume_ambiente;
  end if;
  return new;
end;
$$;

revoke all on function public.validar_integridade_certificado_estoque() from public;

drop trigger if exists ordens_analises_validar_integridade_estoque on public.ordens_analises;
create trigger ordens_analises_validar_integridade_estoque
before insert or update of ordem_id, tipo_analise, status, terminal_id,
  movimentacao_id, produto_id, origem_ambiente, origem_20c,
  destino_ambiente, destino_20c, tanque_id, componentes_estoque
on public.ordens_analises
for each row execute function public.validar_integridade_certificado_estoque();

create or replace function public.sincronizar_saida_certificado_tanque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_mov public.movimentacoes%rowtype;
  v_item jsonb;
  v_total_referencia numeric := 0;
  v_total_ambiente numeric := 0;
  v_total_vinte numeric := 0;
  v_referencia numeric := 0;
  v_mov_amb numeric := 0;
  v_mov_vinte numeric := 0;
  v_mov_amb_distribuido numeric := 0;
  v_mov_vinte_distribuido numeric := 0;
  v_componente_amb numeric := 0;
  v_componente_vinte numeric := 0;
  v_componentes_amb_distribuido numeric := 0;
  v_componentes_vinte_distribuido numeric := 0;
  v_item_amb numeric := 0;
  v_item_vinte numeric := 0;
  v_item_amb_distribuido numeric := 0;
  v_item_vinte_distribuido numeric := 0;
  v_quantidade integer := 0;
  v_indice integer := 0;
  v_qtd_componentes integer := 0;
  v_indice_componente integer := 0;
  v_tipo_mov text;
begin
  if new.status = 'cancelada' then
    delete from public.movimentacoes_tanque where analise_id = new.id;
    if new.ordem_id is not null and new.tipo_analise = 'origem' then
      update public.movimentacoes set status_circuito_orig = '4'
      where ordem_id = new.ordem_id and ((new.produto_id is not null and produto_id = new.produto_id)
        or (new.produto_id is null and id = new.movimentacao_id));
    elsif new.ordem_id is not null and new.tipo_analise = 'destino' then
      update public.movimentacoes set status_circuito_dest = '4'
      where ordem_id = new.ordem_id and ((new.produto_id is not null and produto_id = new.produto_id)
        or (new.produto_id is null and id = new.movimentacao_id));
    end if;
    return new;
  end if;

  if new.tipo_analise not in ('origem', 'destino') or new.tanque_id is null or new.ordem_id is null then
    return new;
  end if;

  delete from public.movimentacoes_tanque where analise_id = new.id;

  select count(*), coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_quantidade, v_total_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id
    and ((new.produto_id is not null and m.produto_id = new.produto_id)
      or (new.produto_id is null and m.id = new.movimentacao_id));

  if new.tipo_analise = 'origem' then
    v_total_ambiente := coalesce(new.origem_ambiente, v_total_referencia);
    v_total_vinte := coalesce(new.origem_20c, 0);
    v_tipo_mov := 'saida';
  else
    v_total_ambiente := coalesce(new.destino_ambiente, v_total_referencia);
    v_total_vinte := coalesce(new.destino_20c, 0);
    v_tipo_mov := 'entrada';
  end if;

  -- Mantém o movimento comercial com o volume integral do produto vendido.
  v_indice := 0;
  for v_mov in
    select m.* from public.movimentacoes m
    where m.ordem_id = new.ordem_id
      and ((new.produto_id is not null and m.produto_id = new.produto_id)
        or (new.produto_id is null and m.id = new.movimentacao_id))
    order by m.n_compartimento nulls last, m.created_at, m.id
  loop
    v_indice := v_indice + 1;
    v_referencia := coalesce(v_mov.qtd_faturada, v_mov.saida_amb, v_mov.entrada_amb, 0);
    if v_indice = v_quantidade then
      v_mov_amb := round(v_total_ambiente - v_mov_amb_distribuido, 3);
      v_mov_vinte := v_total_vinte - v_mov_vinte_distribuido;
    elsif v_total_referencia > 0 then
      v_mov_amb := round(v_total_ambiente * v_referencia / v_total_referencia, 3);
      v_mov_vinte := round(v_total_vinte * v_referencia / v_total_referencia);
    else
      v_mov_amb := 0; v_mov_vinte := 0;
    end if;
    v_mov_amb_distribuido := v_mov_amb_distribuido + v_mov_amb;
    v_mov_vinte_distribuido := v_mov_vinte_distribuido + v_mov_vinte;

    if new.tipo_analise = 'origem' then
      update public.movimentacoes set status_circuito_orig = '5', saida_amb = v_mov_amb,
        saida_vinte = v_mov_vinte, qtd_faturada = v_referencia,
        data_carga = coalesce(data_carga, now()) where id = v_mov.id;
    else
      update public.movimentacoes set status_circuito_dest = '5', entrada_amb = v_mov_amb,
        entrada_vinte = v_mov_vinte, data_descarga = coalesce(data_descarga, now()) where id = v_mov.id;
    end if;
  end loop;

  v_qtd_componentes := jsonb_array_length(new.componentes_estoque);
  if v_qtd_componentes = 0 then
    v_qtd_componentes := 1;
    new.componentes_estoque := jsonb_build_array(jsonb_build_object(
      'produto_id', new.produto_id, 'tanque_id', new.tanque_id, 'percentual', 100, 'ordem', 1
    ));
  end if;

  for v_item in
    select value from jsonb_array_elements(new.componentes_estoque)
    order by coalesce((value->>'ordem')::integer, 0), value->>'produto_id'
  loop
    v_indice_componente := v_indice_componente + 1;
    if v_indice_componente = v_qtd_componentes then
      v_componente_amb := round(v_total_ambiente - v_componentes_amb_distribuido, 3);
      v_componente_vinte := v_total_vinte - v_componentes_vinte_distribuido;
    else
      v_componente_amb := round(v_total_ambiente * (v_item->>'percentual')::numeric / 100, 3);
      v_componente_vinte := round(v_total_vinte * (v_item->>'percentual')::numeric / 100);
    end if;
    v_componentes_amb_distribuido := v_componentes_amb_distribuido + v_componente_amb;
    v_componentes_vinte_distribuido := v_componentes_vinte_distribuido + v_componente_vinte;

    select * into v_tanque from public.tanques where id = (v_item->>'tanque_id')::uuid;
    v_indice := 0; v_item_amb_distribuido := 0; v_item_vinte_distribuido := 0;
    for v_mov in
      select m.* from public.movimentacoes m
      where m.ordem_id = new.ordem_id
        and ((new.produto_id is not null and m.produto_id = new.produto_id)
          or (new.produto_id is null and m.id = new.movimentacao_id))
      order by m.n_compartimento nulls last, m.created_at, m.id
    loop
      v_indice := v_indice + 1;
      v_referencia := coalesce(v_mov.qtd_faturada, v_mov.saida_amb, v_mov.entrada_amb, 0);
      if v_indice = v_quantidade then
        v_item_amb := round(v_componente_amb - v_item_amb_distribuido, 3);
        v_item_vinte := v_componente_vinte - v_item_vinte_distribuido;
      elsif v_total_referencia > 0 then
        v_item_amb := round(v_componente_amb * v_referencia / v_total_referencia, 3);
        v_item_vinte := round(v_componente_vinte * v_referencia / v_total_referencia);
      else
        v_item_amb := 0; v_item_vinte := 0;
      end if;
      v_item_amb_distribuido := v_item_amb_distribuido + v_item_amb;
      v_item_vinte_distribuido := v_item_vinte_distribuido + v_item_vinte;

      insert into public.movimentacoes_tanque (
        tanque_id, produto_id, empresa_id, terminal_id, movimentacao_id, analise_id,
        data_mov, descricao, tipo_mov, cliente, entrada_amb, entrada_vinte, saida_amb, saida_vinte
      ) values (
        v_tanque.id, (v_item->>'produto_id')::uuid, v_mov.empresa_id, v_tanque.terminal_id,
        v_mov.id, new.id, coalesce(new.created_at, now()),
        case when new.tipo_analise = 'origem' then 'Saída' else 'Entrada' end
          || ' por certificado #' || coalesce(new.numero_controle::text, new.id::text)
          || case when jsonb_array_length(new.componentes_estoque) > 1 then ' · componente' else '' end,
        v_tipo_mov, v_mov.cliente,
        case when new.tipo_analise = 'destino' then v_item_amb else 0 end,
        case when new.tipo_analise = 'destino' then v_item_vinte else 0 end,
        case when new.tipo_analise = 'origem' then v_item_amb else 0 end,
        case when new.tipo_analise = 'origem' then v_item_vinte else 0 end
      )
      on conflict (analise_id, movimentacao_id, tanque_id) where analise_id is not null
      do update set produto_id = excluded.produto_id, empresa_id = excluded.empresa_id,
        terminal_id = excluded.terminal_id, data_mov = excluded.data_mov,
        descricao = excluded.descricao, tipo_mov = excluded.tipo_mov, cliente = excluded.cliente,
        entrada_amb = excluded.entrada_amb, entrada_vinte = excluded.entrada_vinte,
        saida_amb = excluded.saida_amb, saida_vinte = excluded.saida_vinte;
    end loop;
  end loop;
  return new;
end;
$$;

revoke all on function public.sincronizar_saida_certificado_tanque() from public;

drop trigger if exists ordens_analises_sincronizar_saida_tanque on public.ordens_analises;
create trigger ordens_analises_sincronizar_saida_tanque
after insert or update of tanque_id, componentes_estoque, origem_ambiente, origem_20c,
  destino_ambiente, destino_20c, status
on public.ordens_analises
for each row execute function public.sincronizar_saida_certificado_tanque();

-- No cancelamento, todos os tanques componentes são validados antes de o
-- livro físico ser estornado pelo trigger de sincronização.
create or replace function public.auditar_cancelamento_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_lancamento record;
  v_tanque public.tanques%rowtype;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
begin
  if tg_op = 'INSERT' then
    if new.status = 'cancelada' then raise exception 'Um certificado não pode ser criado já cancelado.'; end if;
    return new;
  end if;
  if old.status = 'cancelada' then
    raise exception 'Um certificado cancelado é imutável e deve permanecer no histórico.';
  end if;
  if new.status <> 'cancelada' then
    new.cancelada_em := null; new.cancelada_por := null; new.motivo_cancelamento := null;
    return new;
  end if;
  if current_setting('petrohub.cancelamento_certificado', true) is distinct from new.id::text then
    raise exception 'Use a ação Cancelar certificado para realizar o estorno corretamente.';
  end if;
  new.motivo_cancelamento := nullif(btrim(new.motivo_cancelamento), '');
  if new.motivo_cancelamento is null or length(new.motivo_cancelamento) < 5 then
    raise exception 'Informe um motivo de cancelamento com pelo menos 5 caracteres.';
  end if;
  new.cancelada_por := auth.uid(); new.cancelada_em := clock_timestamp();
  if new.cancelada_por is null then
    raise exception 'Não foi possível identificar o usuário responsável pelo cancelamento.';
  end if;

  for v_lancamento in
    select mt.tanque_id, sum(mt.entrada_amb - mt.saida_amb) as delta_amb,
      sum(mt.entrada_vinte - mt.saida_vinte) as delta_vinte
    from public.movimentacoes_tanque mt where mt.analise_id = old.id
    group by mt.tanque_id order by mt.tanque_id
  loop
    select * into v_tanque from public.tanques where id = v_lancamento.tanque_id for update;
    select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
           coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
    into v_saldo_ambiente, v_saldo_vinte
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_lancamento.tanque_id and mt.analise_id is distinct from old.id;

    if old.tipo_analise = 'origem' then
      if v_saldo_ambiente > v_tanque.capacidade then
        raise exception 'O cancelamento excederia a capacidade do tanque %. Saldo resultante: % L; capacidade: % L.',
          v_tanque.referencia, v_saldo_ambiente, v_tanque.capacidade;
      end if;
    elsif v_saldo_ambiente < 0 or v_saldo_vinte < 0 then
      raise exception 'O certificado não pode ser cancelado porque seu volume já foi consumido pelo estoque do tanque %.',
        v_tanque.referencia;
    end if;
  end loop;
  return new;
end;
$$;

revoke all on function public.auditar_cancelamento_certificado() from public;

insert into public.card_tabela (card_tipo, tabela) values
  ('ordens_analise', 'produto_composicoes'),
  ('ordens_analise', 'produto_composicao_itens'),
  ('cadastros_base', 'produto_composicoes'),
  ('cadastros_base', 'produto_composicao_itens')
on conflict do nothing;
