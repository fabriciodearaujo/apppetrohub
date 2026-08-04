-- Petrohub — Estoques (tanques, movimentações, RPCs)

-- ---------------------------------------------------------------------------
-- Tanques
-- ---------------------------------------------------------------------------

create table public.tanques (
  id uuid primary key default gen_random_uuid(),
  referencia text not null,
  capacidade numeric not null default 0,
  lastro numeric not null default 0,
  produto_id uuid references public.produtos (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  status text not null default 'Em operação',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index tanques_terminal_idx on public.tanques (terminal_id);
create index tanques_produto_idx on public.tanques (produto_id);

-- ---------------------------------------------------------------------------
-- Ordens (mínimo para transferências)
-- ---------------------------------------------------------------------------

create table public.ordens (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid references public.empresas (id) on delete set null,
  filial_id uuid references public.filiais (id) on delete set null,
  usuario_id uuid references public.usuarios (id) on delete set null,
  tipo text not null default 'transferencia',
  data_ordem date not null default current_date,
  terminal_id_orig uuid references public.terminais (id) on delete set null,
  terminal_id_dest uuid references public.terminais (id) on delete set null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Movimentações (contábil / logística)
-- ---------------------------------------------------------------------------

create table public.movimentacoes (
  id uuid primary key default gen_random_uuid(),
  ordem_id uuid references public.ordens (id) on delete set null,
  tipo_op text not null,
  produto_id uuid references public.produtos (id) on delete set null,
  qtd_faturada numeric,
  saida_amb numeric default 0,
  entrada_amb numeric default 0,
  saida_vinte numeric default 0,
  entrada_vinte numeric default 0,
  descricao text,
  placa text[],
  usuario_id uuid references public.usuarios (id) on delete set null,
  empresa_id uuid references public.empresas (id) on delete set null,
  motorista_id uuid references public.motoristas (id) on delete set null,
  transportadora_id uuid references public.transportadoras (id) on delete set null,
  data_mov timestamptz not null default now(),
  filial_origem_id uuid references public.filiais (id) on delete set null,
  filial_destino_id uuid references public.filiais (id) on delete set null,
  filial_id uuid references public.filiais (id) on delete set null,
  tipo_mov text,
  tipo_mov_orig text,
  tipo_mov_dest text,
  terminal_orig_id uuid references public.terminais (id) on delete set null,
  terminal_dest_id uuid references public.terminais (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index movimentacoes_tipo_op_idx on public.movimentacoes (tipo_op);
create index movimentacoes_data_idx on public.movimentacoes (data_mov);
create index movimentacoes_terminal_orig_idx on public.movimentacoes (terminal_orig_id);

-- ---------------------------------------------------------------------------
-- Movimentações por tanque (físico)
-- ---------------------------------------------------------------------------

create table public.movimentacoes_tanque (
  id uuid primary key default gen_random_uuid(),
  tanque_id uuid not null references public.tanques (id) on delete cascade,
  produto_id uuid references public.produtos (id) on delete set null,
  empresa_id uuid references public.empresas (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  movimentacao_id uuid references public.movimentacoes (id) on delete set null,
  data_mov timestamptz not null default now(),
  descricao text,
  tipo_mov text,
  cliente text,
  entrada_amb numeric not null default 0,
  entrada_vinte numeric not null default 0,
  saida_amb numeric not null default 0,
  saida_vinte numeric not null default 0,
  created_at timestamptz not null default now()
);

create index mov_tanque_tanque_idx on public.movimentacoes_tanque (tanque_id);
create index mov_tanque_data_idx on public.movimentacoes_tanque (data_mov);

create trigger tanques_set_updated_at
before update on public.tanques
for each row execute function public.set_updated_at();

create trigger movimentacoes_set_updated_at
before update on public.movimentacoes
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.tanques enable row level security;
alter table public.ordens enable row level security;
alter table public.movimentacoes enable row level security;
alter table public.movimentacoes_tanque enable row level security;

create policy "tanques_all" on public.tanques
  for all to authenticated using (true) with check (true);
create policy "ordens_all" on public.ordens
  for all to authenticated using (true) with check (true);
create policy "movimentacoes_all" on public.movimentacoes
  for all to authenticated using (true) with check (true);
create policy "movimentacoes_tanque_all" on public.movimentacoes_tanque
  for all to authenticated using (true) with check (true);

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

-- Estoque inicial do tanque no início do dia (antes de p_data)
create or replace function public.fn_estoque_inicial_tanque(
  p_tanque_id uuid,
  p_data date,
  p_terminal_id uuid default null,
  p_produto_id uuid default null
)
returns numeric
language sql
stable
security invoker
set search_path = public
as $$
  select coalesce(sum(entrada_vinte - saida_vinte), 0)
  from public.movimentacoes_tanque mt
  where mt.tanque_id = p_tanque_id
    and mt.data_mov::date < p_data
    and (p_terminal_id is null or mt.terminal_id = p_terminal_id)
    and (p_produto_id is null or mt.produto_id = p_produto_id);
$$;

-- Alias usado em overview de tanques
create or replace function public.saldo_inicial_estoque_tanques_geral(
  p_tanque_id uuid,
  p_data date
)
returns numeric
language sql
stable
security invoker
set search_path = public
as $$
  select public.fn_estoque_inicial_tanque(p_tanque_id, p_data);
$$;

-- Estoque por produto no terminal em um período
create or replace function public.estoque_geral_periodo(
  p_terminal_id uuid,
  p_data_ini date,
  p_data_fim date,
  p_produto_id uuid default null
)
returns table (
  produto_id uuid,
  produto_nome text,
  estoque_inicial numeric,
  entradas numeric,
  saidas numeric,
  estoque_final numeric,
  capacidade numeric
)
language sql
stable
security invoker
set search_path = public
as $$
  with tanks as (
    select t.id, t.produto_id, t.capacidade
    from public.tanques t
    where t.terminal_id = p_terminal_id
      and t.status = 'Em operação'
      and (p_produto_id is null or t.produto_id = p_produto_id)
      and t.produto_id is not null
  ),
  por_produto as (
    select
      tk.produto_id,
      coalesce(sum(tk.capacidade), 0) as capacidade
    from tanks tk
    group by tk.produto_id
  ),
  mov as (
    select
      mt.produto_id,
      coalesce(sum(case when mt.data_mov::date < p_data_ini then mt.entrada_vinte - mt.saida_vinte else 0 end), 0) as estoque_inicial,
      coalesce(sum(case when mt.data_mov::date between p_data_ini and p_data_fim then mt.entrada_vinte else 0 end), 0) as entradas,
      coalesce(sum(case when mt.data_mov::date between p_data_ini and p_data_fim then mt.saida_vinte else 0 end), 0) as saidas
    from public.movimentacoes_tanque mt
    join tanks tk on tk.id = mt.tanque_id
    where mt.data_mov::date <= p_data_fim
    group by mt.produto_id
  )
  select
    pp.produto_id,
    coalesce(p.nome_dois, p.nome) as produto_nome,
    coalesce(m.estoque_inicial, 0) as estoque_inicial,
    coalesce(m.entradas, 0) as entradas,
    coalesce(m.saidas, 0) as saidas,
    coalesce(m.estoque_inicial, 0) + coalesce(m.entradas, 0) - coalesce(m.saidas, 0) as estoque_final,
    pp.capacidade
  from por_produto pp
  join public.produtos p on p.id = pp.produto_id
  left join mov m on m.produto_id = pp.produto_id
  order by produto_nome;
$$;

-- Compat: legado retornava JSONB com estoque_inicial (um produto)
create or replace function public.estoque_geral(
  p_terminal_id uuid,
  p_data date,
  p_produto_id uuid default null,
  p_empresa_id uuid default null
)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_inicial numeric;
begin
  select coalesce(sum(public.fn_estoque_inicial_tanque(t.id, p_data)), 0)
  into v_inicial
  from public.tanques t
  where t.terminal_id = p_terminal_id
    and t.status = 'Em operação'
    and (p_produto_id is null or t.produto_id = p_produto_id);

  return jsonb_build_object('estoque_inicial', v_inicial);
end;
$$;

grant execute on function public.fn_estoque_inicial_tanque(uuid, date, uuid, uuid) to authenticated;
grant execute on function public.saldo_inicial_estoque_tanques_geral(uuid, date) to authenticated;
grant execute on function public.estoque_geral_periodo(uuid, date, date, uuid) to authenticated;
grant execute on function public.estoque_geral(uuid, date, uuid, uuid) to authenticated;
