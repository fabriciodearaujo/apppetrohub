-- Petrohub — Vendas + Circuito (status, NF, campos de programação)

-- ---------------------------------------------------------------------------
-- Ordens: controle, fila e status por terminal
-- status_term_*: 1 Programado | 2 Em Fila | 3 Em Operação | 4 Liberado
-- ---------------------------------------------------------------------------

create sequence if not exists public.ordens_n_controle_seq;

alter table public.ordens
  add column if not exists n_controle bigint default nextval('public.ordens_n_controle_seq'),
  add column if not exists veic_parcial boolean not null default false,
  add column if not exists status_term_orig text not null default '1',
  add column if not exists status_term_dest text not null default '1',
  add column if not exists posicao_fila timestamptz,
  add column if not exists terminal_id uuid references public.terminais (id) on delete set null;

create index if not exists ordens_status_orig_idx on public.ordens (status_term_orig);
create index if not exists ordens_data_idx on public.ordens (data_ordem);
create index if not exists ordens_terminal_idx on public.ordens (terminal_id);

-- ---------------------------------------------------------------------------
-- Movimentações: circuito / venda
-- ---------------------------------------------------------------------------

alter table public.movimentacoes
  add column if not exists status_circuito_orig text default '1',
  add column if not exists status_circuito_dest text default '1',
  add column if not exists cliente text,
  add column if not exists forma_pagamento text,
  add column if not exists nota_fiscal text,
  add column if not exists anp boolean not null default false,
  add column if not exists data_carga timestamptz,
  add column if not exists seta_carregada boolean not null default false,
  add column if not exists valor_unit numeric,
  add column if not exists valor_nf numeric;

create index if not exists mov_tipo_op_data_idx on public.movimentacoes (tipo_op, data_mov);
create index if not exists mov_status_circ_idx on public.movimentacoes (status_circuito_orig);

-- ---------------------------------------------------------------------------
-- Notas fiscais vinculadas à ordem
-- ---------------------------------------------------------------------------

create table if not exists public.notas_fiscais (
  id uuid primary key default gen_random_uuid(),
  ordem_id uuid not null references public.ordens (id) on delete cascade,
  origem text,
  nota_fiscal text,
  data_emissao date,
  quantidade_amb numeric,
  quantidade_20 numeric,
  produto_id uuid references public.produtos (id) on delete set null,
  valor_unit numeric,
  valor_nf numeric,
  created_at timestamptz not null default now()
);

create index if not exists nf_ordem_idx on public.notas_fiscais (ordem_id);

alter table public.notas_fiscais enable row level security;

drop policy if exists "notas_fiscais_all" on public.notas_fiscais;
create policy "notas_fiscais_all" on public.notas_fiscais
  for all to authenticated using (true) with check (true);
