-- Petrohub — Gestão de Frota (greenfield unificado)
-- Um único cadastro de veículos (sem split equipamentos/veiculos do legado)

create table public.transportadoras (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_dois text,
  cnpj text,
  inscricao_estadual text,
  telefone_um text,
  telefone_dois text,
  situacao text not null default 'ativa'
    check (situacao in ('ativa', 'inativa')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.veiculos (
  id uuid primary key default gen_random_uuid(),
  placa text not null,
  renavam text,
  -- capacidades dos compartimentos em m³ (UI pode exibir litros)
  tanques numeric[] not null default '{}',
  transportadora_id uuid references public.transportadoras (id) on delete set null,
  tipo text not null default 'proprio'
    check (tipo in ('proprio', 'terceiro')),
  status text not null default 'ativo'
    check (status in ('ativo', 'inativo')),
  -- documentação (datas)
  cipp date,
  civ date,
  afericao date,
  tacografo date,
  aet_fed date,
  aet_ba date,
  aet_go date,
  aet_al date,
  aet_mg date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (placa)
);

create table public.motoristas (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_dois text,
  cpf text,
  cnh text,
  categoria text,
  telefone text,
  telefone_dois text,
  transportadora_id uuid references public.transportadoras (id) on delete set null,
  situacao text not null default 'ativo'
    check (situacao in ('ativo', 'inativo')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index motoristas_cpf_uidx
  on public.motoristas (cpf)
  where cpf is not null and cpf <> '';

create table public.conjuntos (
  id uuid primary key default gen_random_uuid(),
  motorista_id uuid references public.motoristas (id) on delete set null,
  cavalo_id uuid references public.veiculos (id) on delete set null,
  reboque_um_id uuid references public.veiculos (id) on delete set null,
  reboque_dois_id uuid references public.veiculos (id) on delete set null,
  capacidade_total numeric,
  observacao text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index veiculos_transportadora_idx on public.veiculos (transportadora_id);
create index motoristas_transportadora_idx on public.motoristas (transportadora_id);
create index veiculos_placa_idx on public.veiculos (placa);

create trigger transportadoras_set_updated_at
before update on public.transportadoras
for each row execute function public.set_updated_at();

create trigger veiculos_set_updated_at
before update on public.veiculos
for each row execute function public.set_updated_at();

create trigger motoristas_set_updated_at
before update on public.motoristas
for each row execute function public.set_updated_at();

create trigger conjuntos_set_updated_at
before update on public.conjuntos
for each row execute function public.set_updated_at();

alter table public.transportadoras enable row level security;
alter table public.veiculos enable row level security;
alter table public.motoristas enable row level security;
alter table public.conjuntos enable row level security;

-- Autenticados leem; escrita para autenticados (refinar RLS depois se precisar)
create policy "transportadoras_select" on public.transportadoras
  for select to authenticated using (true);
create policy "transportadoras_write" on public.transportadoras
  for all to authenticated using (true) with check (true);

create policy "veiculos_select" on public.veiculos
  for select to authenticated using (true);
create policy "veiculos_write" on public.veiculos
  for all to authenticated using (true) with check (true);

create policy "motoristas_select" on public.motoristas
  for select to authenticated using (true);
create policy "motoristas_write" on public.motoristas
  for all to authenticated using (true) with check (true);

create policy "conjuntos_select" on public.conjuntos
  for select to authenticated using (true);
create policy "conjuntos_write" on public.conjuntos
  for all to authenticated using (true) with check (true);
