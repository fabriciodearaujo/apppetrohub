-- Petrohub — Jurídico, RH, Manutenção, Compliance

-- ---------------------------------------------------------------------------
-- Jurídico
-- ---------------------------------------------------------------------------

create table if not exists public.processos_juridicos (
  id uuid primary key default gen_random_uuid(),
  numero text,
  tipo text not null default 'regulatorio'
    check (tipo in ('anp', 'civel', 'trabalhista', 'regulatorio', 'outro')),
  parte text,
  terminal_id uuid references public.terminais (id) on delete set null,
  status text not null default 'aberto'
    check (status in ('aberto', 'suspenso', 'encerrado')),
  prazo date,
  responsavel text,
  observacao text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.docs_juridicos (
  id uuid primary key default gen_random_uuid(),
  titulo text not null,
  categoria text not null default 'contrato'
    check (categoria in ('contrato', 'parecer', 'licenca', 'procuração', 'outro')),
  processo_id uuid references public.processos_juridicos (id) on delete set null,
  vigencia_fim date,
  arquivo_url text,
  observacao text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now()
);

create trigger processos_juridicos_set_updated_at
before update on public.processos_juridicos
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- RH
-- ---------------------------------------------------------------------------

create table if not exists public.colaboradores (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  cpf text,
  cargo text,
  terminal_id uuid references public.terminais (id) on delete set null,
  status text not null default 'ativo'
    check (status in ('ativo', 'inativo', 'afastado')),
  admissao date,
  email text,
  telefone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.treinamentos_rh (
  id uuid primary key default gen_random_uuid(),
  colaborador_id uuid not null references public.colaboradores (id) on delete cascade,
  tipo text not null default 'outro'
    check (tipo in ('nr20', 'nr33', 'nr35', 'brigada', 'cipp', 'outro')),
  data_realizacao date,
  validade date,
  comprovante_url text,
  observacao text,
  created_at timestamptz not null default now()
);

create trigger colaboradores_set_updated_at
before update on public.colaboradores
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Manutenção
-- ---------------------------------------------------------------------------

create table if not exists public.ativos (
  id uuid primary key default gen_random_uuid(),
  tag text not null,
  tipo text not null default 'outro'
    check (tipo in ('bomba', 'tanque', 'preset', 'medidor', 'valvula', 'outro')),
  descricao text,
  terminal_id uuid references public.terminais (id) on delete set null,
  status text not null default 'operacional'
    check (status in ('operacional', 'manutencao', 'inativo')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.os_manutencao (
  id uuid primary key default gen_random_uuid(),
  numero text,
  ativo_id uuid references public.ativos (id) on delete set null,
  prioridade text not null default 'media'
    check (prioridade in ('baixa', 'media', 'alta', 'critica')),
  status text not null default 'aberta'
    check (status in ('aberta', 'em_andamento', 'concluida', 'cancelada')),
  descricao text not null,
  previsao date,
  conclusao date,
  responsavel text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create sequence if not exists public.os_manutencao_n_seq;

create or replace function public.os_manutencao_set_numero()
returns trigger
language plpgsql
as $$
begin
  if new.numero is null or new.numero = '' then
    new.numero := 'OS-' || lpad(nextval('public.os_manutencao_n_seq')::text, 5, '0');
  end if;
  return new;
end;
$$;

drop trigger if exists os_manutencao_numero_bi on public.os_manutencao;
create trigger os_manutencao_numero_bi
before insert on public.os_manutencao
for each row execute function public.os_manutencao_set_numero();

create trigger ativos_set_updated_at
before update on public.ativos
for each row execute function public.set_updated_at();

create trigger os_manutencao_set_updated_at
before update on public.os_manutencao
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Compliance
-- ---------------------------------------------------------------------------

create table if not exists public.checklists_compliance (
  id uuid primary key default gen_random_uuid(),
  tipo text not null default 'interno'
    check (tipo in ('portaria', 'nr', 'anp', 'interno', 'outro')),
  titulo text not null,
  terminal_id uuid references public.terminais (id) on delete set null,
  data date not null default current_date,
  resultado text not null default 'ok'
    check (resultado in ('ok', 'parcial', 'nao_ok')),
  itens jsonb not null default '[]'::jsonb,
  observacao text,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.nao_conformidades (
  id uuid primary key default gen_random_uuid(),
  origem text,
  titulo text not null,
  severidade text not null default 'media'
    check (severidade in ('baixa', 'media', 'alta', 'critica')),
  status text not null default 'aberta'
    check (status in ('aberta', 'em_tratamento', 'encerrada')),
  prazo date,
  acao_corretiva text,
  terminal_id uuid references public.terminais (id) on delete set null,
  checklist_id uuid references public.checklists_compliance (id) on delete set null,
  created_by uuid references public.usuarios (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger nao_conformidades_set_updated_at
before update on public.nao_conformidades
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------

alter table public.processos_juridicos enable row level security;
alter table public.docs_juridicos enable row level security;
alter table public.colaboradores enable row level security;
alter table public.treinamentos_rh enable row level security;
alter table public.ativos enable row level security;
alter table public.os_manutencao enable row level security;
alter table public.checklists_compliance enable row level security;
alter table public.nao_conformidades enable row level security;

drop policy if exists "processos_juridicos_all" on public.processos_juridicos;
create policy "processos_juridicos_all" on public.processos_juridicos for all to authenticated using (true) with check (true);

drop policy if exists "docs_juridicos_all" on public.docs_juridicos;
create policy "docs_juridicos_all" on public.docs_juridicos for all to authenticated using (true) with check (true);

drop policy if exists "colaboradores_all" on public.colaboradores;
create policy "colaboradores_all" on public.colaboradores for all to authenticated using (true) with check (true);

drop policy if exists "treinamentos_rh_all" on public.treinamentos_rh;
create policy "treinamentos_rh_all" on public.treinamentos_rh for all to authenticated using (true) with check (true);

drop policy if exists "ativos_all" on public.ativos;
create policy "ativos_all" on public.ativos for all to authenticated using (true) with check (true);

drop policy if exists "os_manutencao_all" on public.os_manutencao;
create policy "os_manutencao_all" on public.os_manutencao for all to authenticated using (true) with check (true);

drop policy if exists "checklists_compliance_all" on public.checklists_compliance;
create policy "checklists_compliance_all" on public.checklists_compliance for all to authenticated using (true) with check (true);

drop policy if exists "nao_conformidades_all" on public.nao_conformidades;
create policy "nao_conformidades_all" on public.nao_conformidades for all to authenticated using (true) with check (true);

-- ---------------------------------------------------------------------------
-- Cards do menu
-- ---------------------------------------------------------------------------

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo) values
  ('processos_juridicos', 'Processos', 'Jurídico', 'Processos e prazos', 'i-lucide-gavel', 10, true),
  ('docs_juridicos', 'Documentos jurídicos', 'Jurídico', 'Licenças e pareceres', 'i-lucide-file-badge', 20, true),
  ('colaboradores', 'Colaboradores', 'Recursos Humanos', 'Cadastro de pessoas', 'i-lucide-users', 10, true),
  ('treinamentos_rh', 'Treinamentos', 'Recursos Humanos', 'NRs e validade', 'i-lucide-graduation-cap', 20, true),
  ('ativos', 'Ativos', 'Manutenção e ativos', 'Cadastro de equipamentos', 'i-lucide-cog', 10, true),
  ('os_manutencao', 'Ordens de serviço', 'Manutenção e ativos', 'OS de manutenção', 'i-lucide-clipboard-check', 20, true),
  ('checklists_compliance', 'Checklists', 'Segurança & Compliance', 'Inspeções e portarias', 'i-lucide-list-checks', 10, true),
  ('nao_conformidades', 'Não conformidades', 'Segurança & Compliance', 'Tratamento de NCs', 'i-lucide-triangle-alert', 20, true)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;
