-- Petrohub — Operação crítica: CACL, certificados (ordens_analises), bombeios/medições

-- ---------------------------------------------------------------------------
-- Produtos: flag de tabela álcool (TCV) vs gasolina/diesel (TCD)
-- ---------------------------------------------------------------------------

alter table public.produtos
  add column if not exists tabela_alcool boolean not null default false;

update public.produtos
set tabela_alcool = true
where codigo in ('ETH', 'ETA') or lower(nome) like '%etanol%';

-- ---------------------------------------------------------------------------
-- CACL
-- status: pendente | emitido | cancelado
-- tipo: verificacao | movimentacao
-- ---------------------------------------------------------------------------

create sequence if not exists public.cacl_n_controle_seq;

create table if not exists public.cacl (
  id uuid primary key default gen_random_uuid(),
  numero_controle bigint default nextval('public.cacl_n_controle_seq'),
  data date not null default current_date,
  tipo text not null default 'verificacao'
    check (tipo in ('verificacao', 'movimentacao')),
  status text not null default 'pendente'
    check (status in ('pendente', 'emitido', 'cancelado', 'aguardando')),
  produto_id uuid references public.produtos (id) on delete set null,
  tanque_id uuid references public.tanques (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  empresa_id uuid references public.empresas (id) on delete set null,
  created_by uuid references public.usuarios (id) on delete set null,
  -- medição inicial
  horario_inicial time,
  altura_total_cm_inicial numeric,
  volume_ambiente_inicial numeric,
  volume_20_inicial numeric,
  temperatura_tanque_inicial numeric,
  densidade_observada_inicial numeric,
  temperatura_amostra_inicial numeric,
  densidade_20_inicial numeric,
  fator_correcao_inicial numeric,
  massa_inicial numeric,
  volume_agua_inicial numeric,
  -- medição final
  horario_final time,
  altura_total_cm_final numeric,
  volume_ambiente_final numeric,
  volume_20_final numeric,
  temperatura_tanque_final numeric,
  densidade_observada_final numeric,
  temperatura_amostra_final numeric,
  densidade_20_final numeric,
  fator_correcao_final numeric,
  massa_final numeric,
  volume_agua_final numeric,
  -- derivados
  entrada_saida_ambiente numeric,
  entrada_saida_20 numeric,
  faturado_final numeric,
  diferenca_faturado numeric,
  porcentagem_diferenca numeric,
  estoque_final_calculado numeric,
  sobra_perda numeric,
  total_entradas numeric,
  total_saidas numeric,
  observacoes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists cacl_data_idx on public.cacl (data);
create index if not exists cacl_status_idx on public.cacl (status);
create index if not exists cacl_terminal_idx on public.cacl (terminal_id);

create trigger cacl_set_updated_at
before update on public.cacl
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Ordens de análise / certificados
-- ---------------------------------------------------------------------------

create sequence if not exists public.ordens_analises_n_controle_seq;

create table if not exists public.ordens_analises (
  id uuid primary key default gen_random_uuid(),
  numero_controle bigint default nextval('public.ordens_analises_n_controle_seq'),
  data_criacao timestamptz not null default now(),
  tipo_analise text not null default 'origem'
    check (tipo_analise in ('origem', 'destino')),
  status text not null default 'concluida'
    check (status in ('pendente', 'concluida', 'cancelada')),
  terminal_id uuid references public.terminais (id) on delete set null,
  movimentacao_id uuid references public.movimentacoes (id) on delete set null,
  ordem_id uuid references public.ordens (id) on delete set null,
  usuario_id uuid references public.usuarios (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  produto_nome text,
  transportadora text,
  motorista text,
  notas_fiscais text,
  placa_cavalo text,
  carreta1 text,
  carreta2 text,
  temperatura_amostra numeric,
  densidade_observada numeric,
  temperatura_ct numeric,
  densidade_20c numeric,
  fator_correcao numeric,
  origem_ambiente numeric,
  destino_ambiente numeric,
  origem_20c numeric,
  destino_20c numeric,
  analise_concluida boolean not null default true,
  data_analise date,
  hora_analise time,
  tipo_operacao text,
  created_at timestamptz not null default now()
);

create index if not exists oa_data_idx on public.ordens_analises (data_criacao);
create index if not exists oa_terminal_idx on public.ordens_analises (terminal_id);
create index if not exists oa_mov_idx on public.ordens_analises (movimentacao_id);

-- ---------------------------------------------------------------------------
-- Bombeios + medições de tanque
-- ---------------------------------------------------------------------------

create sequence if not exists public.bombeios_n_controle_seq;
create sequence if not exists public.medicoes_n_controle_seq;

create table if not exists public.bombeios (
  id uuid primary key default gen_random_uuid(),
  num_controle bigint default nextval('public.bombeios_n_controle_seq'),
  data date not null default current_date,
  horario time,
  terminal_id uuid references public.terminais (id) on delete set null,
  empresa_id uuid references public.empresas (id) on delete set null,
  tanque_id uuid references public.tanques (id) on delete set null,
  tanque_id_2 uuid references public.tanques (id) on delete set null,
  medicao_inicial_id uuid,
  medicao_final_id uuid,
  volumes_solicitados jsonb not null default '{}'::jsonb,
  quantidades_faturadas jsonb not null default '{}'::jsonb,
  total_bombeio numeric,
  qtd_total_faturada numeric,
  rateio boolean not null default false,
  observacoes text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.medicoes (
  id uuid primary key default gen_random_uuid(),
  num_controle bigint default nextval('public.medicoes_n_controle_seq'),
  data date not null default current_date,
  horario time,
  produto_id uuid references public.produtos (id) on delete set null,
  tanque_id uuid references public.tanques (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  usuario_id uuid references public.usuarios (id) on delete set null,
  bombeio_id uuid references public.bombeios (id) on delete set null,
  altura_total_cm numeric,
  volume_total_liquido numeric,
  vol_agua numeric,
  temperatura_tanque numeric,
  densidade_observada numeric,
  temperatura_amostra numeric,
  densidade_20 numeric,
  fcv numeric,
  massa numeric,
  volume_20 numeric,
  volume_ambiente numeric,
  observacoes text,
  created_at timestamptz not null default now()
);

alter table public.bombeios
  drop constraint if exists bombeios_medicao_inicial_id_fkey,
  drop constraint if exists bombeios_medicao_final_id_fkey;

alter table public.bombeios
  add constraint bombeios_medicao_inicial_id_fkey
    foreign key (medicao_inicial_id) references public.medicoes (id) on delete set null,
  add constraint bombeios_medicao_final_id_fkey
    foreign key (medicao_final_id) references public.medicoes (id) on delete set null;

create index if not exists bombeios_data_idx on public.bombeios (data);
create index if not exists bombeios_terminal_idx on public.bombeios (terminal_id);
create index if not exists medicoes_bombeio_idx on public.medicoes (bombeio_id);

create trigger bombeios_set_updated_at
before update on public.bombeios
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Ligação com movimentações de tanque
-- ---------------------------------------------------------------------------

alter table public.movimentacoes_tanque
  add column if not exists cacl_id uuid references public.cacl (id) on delete set null,
  add column if not exists bombeio_id uuid references public.bombeios (id) on delete set null,
  add column if not exists estoque_final_calculado numeric;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.cacl enable row level security;
alter table public.ordens_analises enable row level security;
alter table public.bombeios enable row level security;
alter table public.medicoes enable row level security;

drop policy if exists "cacl_all" on public.cacl;
create policy "cacl_all" on public.cacl
  for all to authenticated using (true) with check (true);

drop policy if exists "ordens_analises_all" on public.ordens_analises;
create policy "ordens_analises_all" on public.ordens_analises
  for all to authenticated using (true) with check (true);

drop policy if exists "bombeios_all" on public.bombeios;
create policy "bombeios_all" on public.bombeios
  for all to authenticated using (true) with check (true);

drop policy if exists "medicoes_all" on public.medicoes;
create policy "medicoes_all" on public.medicoes
  for all to authenticated using (true) with check (true);
