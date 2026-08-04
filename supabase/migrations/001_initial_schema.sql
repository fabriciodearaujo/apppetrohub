-- Petrohub — schema inicial (greenfield)
-- Execute no SQL Editor do projeto Supabase NOVO ou via CLI supabase db push

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Tenancy
-- ---------------------------------------------------------------------------

create table public.empresas (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_dois text,
  nome_abrev text,
  created_at timestamptz not null default now()
);

create table public.terminais (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_dois text,
  cidade text,
  created_at timestamptz not null default now()
);

create table public.filiais (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  terminal_id uuid references public.terminais (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.relacoes_terminais (
  id uuid primary key default gen_random_uuid(),
  terminal_id uuid not null references public.terminais (id) on delete cascade,
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  unique (terminal_id, empresa_id)
);

-- ---------------------------------------------------------------------------
-- Usuários (1:1 com auth.users)
-- niveis: 1 operacional | 2 gerência | 3 admin
-- ---------------------------------------------------------------------------

create table public.usuarios (
  id uuid primary key references auth.users (id) on delete cascade,
  nome text not null,
  nome_apelido text,
  email text not null unique,
  celular text,
  funcao text,
  nivel int not null default 1 check (nivel between 1 and 3),
  empresa_id uuid references public.empresas (id) on delete set null,
  terminal_id uuid references public.terminais (id) on delete set null,
  filial_id uuid references public.filiais (id) on delete set null,
  senha_temporaria boolean not null default false,
  layout int not null default 1 check (layout in (1, 2)),
  status text not null default 'ativo' check (status in ('ativo', 'inativo', 'bloqueado')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.cards (
  id uuid primary key default gen_random_uuid(),
  tipo text not null unique,
  titulo text not null,
  sessao text not null,
  descricao text,
  icone text,
  ordem int not null default 0,
  ativo boolean not null default true
);

create table public.permissoes (
  id uuid primary key default gen_random_uuid(),
  id_usuario uuid not null references public.usuarios (id) on delete cascade,
  id_sessao uuid not null references public.cards (id) on delete cascade,
  permitido boolean not null default true,
  unique (id_usuario, id_sessao)
);

create table public.relacoes_cards_favoritos (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuarios (id) on delete cascade,
  card_id uuid not null references public.cards (id) on delete cascade,
  unique (usuario_id, card_id)
);

create table public.cadastros_pendentes (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  nome_apelido text,
  email text not null,
  celular text,
  funcao text,
  empresa text,
  terminal text,
  status text not null default 'pendente'
    check (status in ('pendente', 'aprovado', 'rejeitado')),
  time_bucket bigint,
  client_id text,
  created_at timestamptz not null default now()
);

create index cadastros_pendentes_email_idx on public.cadastros_pendentes (email);
create unique index cadastros_pendentes_email_pendente_uidx
  on public.cadastros_pendentes (email)
  where status = 'pendente';
create index permissoes_usuario_idx on public.permissoes (id_usuario);
create index usuarios_empresa_idx on public.usuarios (empresa_id);
create index usuarios_terminal_idx on public.usuarios (terminal_id);

-- ---------------------------------------------------------------------------
-- updated_at helper
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger usuarios_set_updated_at
before update on public.usuarios
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Helpers RLS (security definer evita recursão em policies de usuarios)
-- ---------------------------------------------------------------------------

create or replace function public.current_user_nivel()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select nivel from public.usuarios where id = auth.uid()), 0);
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.current_user_nivel() >= 3;
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.empresas enable row level security;
alter table public.terminais enable row level security;
alter table public.filiais enable row level security;
alter table public.relacoes_terminais enable row level security;
alter table public.usuarios enable row level security;
alter table public.cards enable row level security;
alter table public.permissoes enable row level security;
alter table public.relacoes_cards_favoritos enable row level security;
alter table public.cadastros_pendentes enable row level security;

-- Leitura autenticada de catálogos base
create policy "empresas_select_auth"
  on public.empresas for select to authenticated using (true);

create policy "terminais_select_auth"
  on public.terminais for select to authenticated using (true);

create policy "filiais_select_auth"
  on public.filiais for select to authenticated using (true);

create policy "relacoes_terminais_select_auth"
  on public.relacoes_terminais for select to authenticated using (true);

create policy "cards_select_auth"
  on public.cards for select to authenticated using (ativo = true);

-- Usuário lê/atualiza o próprio perfil (ex.: limpar senha_temporaria)
create policy "usuarios_select_own_or_admin"
  on public.usuarios for select to authenticated
  using (id = auth.uid() or public.is_admin());

create policy "usuarios_update_own"
  on public.usuarios for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

create policy "permissoes_select_own_or_admin"
  on public.permissoes for select to authenticated
  using (id_usuario = auth.uid() or public.is_admin());

create policy "favoritos_own"
  on public.relacoes_cards_favoritos for all to authenticated
  using (usuario_id = auth.uid())
  with check (usuario_id = auth.uid());

-- Cadastro público (anon) só insert; leitura só admin
create policy "cadastros_insert_anon"
  on public.cadastros_pendentes for insert
  to anon, authenticated
  with check (true);

create policy "cadastros_select_admin"
  on public.cadastros_pendentes for select to authenticated
  using (public.is_admin());
-- ---------------------------------------------------------------------------
-- Seed mínimo de cards (módulos)
-- ---------------------------------------------------------------------------

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem) values
  ('usuarios', 'Usuários', 'Configurações', 'Gestão de usuários', 'i-lucide-users', 10),
  ('controle_acesso', 'Controle de acesso', 'Configurações', 'Permissões por módulo', 'i-lucide-shield', 20),
  ('perfil', 'Meu perfil', 'Conta', 'Dados do usuário logado', 'i-lucide-user', 5);
