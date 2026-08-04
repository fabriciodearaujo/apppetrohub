-- Petrohub — Contratos, tabela de preços, conta-corrente, conformidade lab

-- ---------------------------------------------------------------------------
-- Contratos (etanol | particulares | refinarias)
-- ---------------------------------------------------------------------------

create table if not exists public.contratos (
  id uuid primary key default gen_random_uuid(),
  tipo text not null check (tipo in ('etanol', 'particulares', 'refinarias')),
  numero text,
  empresa_id uuid references public.empresas (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  vigencia_inicio date,
  vigencia_fim date,
  volume numeric,
  preco numeric,
  status text not null default 'ativo'
    check (status in ('ativo', 'encerrado', 'suspenso', 'rascunho')),
  observacao text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists contratos_tipo_idx on public.contratos (tipo);
create index if not exists contratos_empresa_idx on public.contratos (empresa_id);

create trigger contratos_set_updated_at
before update on public.contratos
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Tabela de preços refinaria
-- ---------------------------------------------------------------------------

create table if not exists public.tabela_precos_refinaria (
  id uuid primary key default gen_random_uuid(),
  terminal_id uuid references public.terminais (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  vigencia_inicio date not null default current_date,
  vigencia_fim date,
  preco numeric not null,
  ativo boolean not null default true,
  observacao text,
  created_at timestamptz not null default now()
);

create index if not exists tpr_vigencia_idx on public.tabela_precos_refinaria (vigencia_inicio, vigencia_fim);
create index if not exists tpr_terminal_prod_idx on public.tabela_precos_refinaria (terminal_id, produto_id);

-- ---------------------------------------------------------------------------
-- Conta-corrente refinarias
-- ---------------------------------------------------------------------------

create table if not exists public.conta_corrente_lancamentos (
  id uuid primary key default gen_random_uuid(),
  data date not null default current_date,
  terminal_id uuid references public.terminais (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  empresa_id uuid references public.empresas (id) on delete set null,
  nf text,
  forma_pag text,
  qtd numeric,
  entrada numeric,
  preco numeric,
  preco_tabela numeric,
  total_nf numeric,
  dif_preco numeric,
  observacao text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists ccl_data_idx on public.conta_corrente_lancamentos (data);
create index if not exists ccl_terminal_idx on public.conta_corrente_lancamentos (terminal_id);

-- ---------------------------------------------------------------------------
-- Análise de conformidade (lab) — MVP checklist
-- ---------------------------------------------------------------------------

create table if not exists public.analises_conformidade (
  id uuid primary key default gen_random_uuid(),
  data_analise date not null default current_date,
  terminal_id uuid references public.terminais (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  placa text,
  amostra_ref text,
  temperatura numeric,
  densidade numeric,
  resultado text not null default 'conforme'
    check (resultado in ('conforme', 'nao_conforme', 'pendente')),
  observacao text,
  usuario_id uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists ac_data_idx on public.analises_conformidade (data_analise);

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.contratos enable row level security;
alter table public.tabela_precos_refinaria enable row level security;
alter table public.conta_corrente_lancamentos enable row level security;
alter table public.analises_conformidade enable row level security;

drop policy if exists "contratos_all" on public.contratos;
create policy "contratos_all" on public.contratos
  for all to authenticated using (true) with check (true);

drop policy if exists "tabela_precos_all" on public.tabela_precos_refinaria;
create policy "tabela_precos_all" on public.tabela_precos_refinaria
  for all to authenticated using (true) with check (true);

drop policy if exists "conta_corrente_all" on public.conta_corrente_lancamentos;
create policy "conta_corrente_all" on public.conta_corrente_lancamentos
  for all to authenticated using (true) with check (true);

drop policy if exists "analises_conformidade_all" on public.analises_conformidade;
create policy "analises_conformidade_all" on public.analises_conformidade
  for all to authenticated using (true) with check (true);
