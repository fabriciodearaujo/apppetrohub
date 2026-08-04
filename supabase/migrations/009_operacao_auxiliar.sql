-- Petrohub — Operação auxiliar: presets, aditivo

alter table public.produtos
  add column if not exists aditivo boolean not null default false;

-- Produto aditivo (controle operacional)
insert into public.produtos (nome, nome_dois, codigo, aditivo)
select 'Aditivo', 'Aditivo', 'ADT', true
where not exists (select 1 from public.produtos where codigo = 'ADT');

update public.produtos
set aditivo = true
where codigo = 'ADT';

create table if not exists public.presets (
  id uuid primary key default gen_random_uuid(),
  preset_ref text not null,
  produto_id uuid not null references public.produtos (id) on delete cascade,
  terminal_id uuid not null references public.terminais (id) on delete cascade,
  ativo boolean not null default true,
  created_at timestamptz not null default now(),
  unique (terminal_id, preset_ref)
);

create index if not exists presets_terminal_idx on public.presets (terminal_id);

create table if not exists public.preset_registro (
  id uuid primary key default gen_random_uuid(),
  preset_id uuid references public.presets (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  usuario_id uuid references public.usuarios (id) on delete set null,
  data_mov date not null default current_date,
  tipo_registro text not null default 'REGISTRO'
    check (tipo_registro in ('REGISTRO', 'COMPLEMENTAR')),
  sd_inicial numeric,
  sd_final numeric,
  saida_registrada numeric,
  total_saida_presets numeric,
  total_orp numeric,
  diferenca numeric,
  compl_carga numeric,
  compl_descarga numeric,
  consumo numeric,
  afericao numeric,
  diferenca_real numeric,
  observacoes text,
  created_at timestamptz not null default now()
);

create index if not exists preset_reg_data_idx on public.preset_registro (data_mov);
create index if not exists preset_reg_terminal_idx on public.preset_registro (terminal_id);

alter table public.presets enable row level security;
alter table public.preset_registro enable row level security;

drop policy if exists "presets_all" on public.presets;
create policy "presets_all" on public.presets
  for all to authenticated using (true) with check (true);

drop policy if exists "preset_registro_all" on public.preset_registro;
create policy "preset_registro_all" on public.preset_registro
  for all to authenticated using (true) with check (true);
