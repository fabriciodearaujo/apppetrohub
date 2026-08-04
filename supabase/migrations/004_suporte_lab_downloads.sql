-- Suporte, laboratório (temp/dens) e catálogo de downloads

-- Produtos (mínimo para lab / futuro operação)
create table public.produtos (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_dois text,
  codigo text,
  ativo boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.ajuda (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid references public.usuarios (id) on delete set null,
  titulo text,
  texto text not null,
  status text not null default 'pendente'
    check (status in ('pendente', 'em_analise', 'desenvolvimento', 'concluido', 'cancelado')),
  n_controle text,
  previsao date,
  data_criacao timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index ajuda_status_idx on public.ajuda (status);
create index ajuda_usuario_idx on public.ajuda (usuario_id);

create table public.temp_e_dens (
  id uuid primary key default gen_random_uuid(),
  data_hora_medicao timestamptz not null default now(),
  temp_amostra numeric,
  densid_obs numeric,
  temp_ct numeric,
  placa text,
  produto_id uuid references public.produtos (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  usuario_id uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now()
);

create index temp_e_dens_placa_idx on public.temp_e_dens (placa);
create index temp_e_dens_terminal_idx on public.temp_e_dens (terminal_id);

create table public.arquivos_download (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  descricao text,
  url text not null,
  tipo text,
  tamanho text,
  ativo boolean not null default true,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

create trigger ajuda_set_updated_at
before update on public.ajuda
for each row execute function public.set_updated_at();

alter table public.produtos enable row level security;
alter table public.ajuda enable row level security;
alter table public.temp_e_dens enable row level security;
alter table public.arquivos_download enable row level security;

create policy "produtos_select" on public.produtos
  for select to authenticated using (true);
create policy "produtos_admin_write" on public.produtos
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Qualquer autenticado cria solicitação; lê a própria; admin lê/atualiza todas
create policy "ajuda_insert_own" on public.ajuda
  for insert to authenticated
  with check (usuario_id = auth.uid() or public.is_admin());

create policy "ajuda_select_own_or_admin" on public.ajuda
  for select to authenticated
  using (usuario_id = auth.uid() or public.is_admin());

create policy "ajuda_update_admin" on public.ajuda
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy "temp_e_dens_select" on public.temp_e_dens
  for select to authenticated using (true);
create policy "temp_e_dens_write" on public.temp_e_dens
  for all to authenticated using (true) with check (true);

create policy "arquivos_select" on public.arquivos_download
  for select to authenticated using (ativo = true);
create policy "arquivos_admin_write" on public.arquivos_download
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Seed produtos básicos
insert into public.produtos (nome, nome_dois, codigo) values
  ('Gasolina C', 'Gasolina', 'GAS'),
  ('Etanol Hidratado', 'Hidratado', 'ETH'),
  ('Etanol Anidro', 'Anidro', 'ETA'),
  ('Diesel S10', 'Diesel', 'DSL');

-- Downloads: URLs placeholder — troque pelos buckets do Supabase novo
insert into public.arquivos_download (nome, descricao, url, tipo, ordem) values
  ('TCV Anidro e Hidratado', 'Tabela de conversão volumétrica', '#', 'xlsx', 10),
  ('TCV Gasolina e Diesel', 'Tabela de conversão volumétrica', '#', 'xlsx', 20),
  ('TCD Anidro e Hidratado', 'Tabela de correção de densidade', '#', 'xlsx', 30),
  ('TCD Gasolina e Diesel', 'Tabela de correção de densidade', '#', 'xlsx', 40);
