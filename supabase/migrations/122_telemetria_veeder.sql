begin;

-- Telemetria isolada: não tem triggers para estoque/CACL nem vínculo automático por número.
create table public.telemetria_coletores (
  id uuid primary key default gen_random_uuid(),
  terminal_id uuid not null references public.terminais(id),
  nome text not null check(length(nome) between 1 and 100),
  ativo boolean not null default true,
  token_hash text not null unique check(length(token_hash)=64),
  criado_por uuid not null references public.usuarios(id),
  created_at timestamptz not null default now(),
  unique(id,terminal_id)
);
create table public.telemetria_leituras (
  coletor_id uuid not null,
  terminal_id uuid not null,
  id uuid not null,
  coletado_em timestamptz not null,
  recebido_em timestamptz not null default now(),
  relogio_equipamento text not null,
  tanques jsonb not null check(jsonb_typeof(tanques)='array'),
  relatorio text not null check(octet_length(relatorio)<=65536),
  primary key(coletor_id,id),
  foreign key(coletor_id,terminal_id) references public.telemetria_coletores(id,terminal_id)
);
create index telemetria_ultima_leitura on public.telemetria_leituras(coletor_id,coletado_em desc);
alter table public.telemetria_coletores enable row level security;
alter table public.telemetria_leituras enable row level security;
revoke all on public.telemetria_coletores,public.telemetria_leituras from anon,authenticated;
-- Hash da credencial nunca é visível ao navegador.
grant select(id,terminal_id,nome,ativo,created_at) on public.telemetria_coletores to authenticated;
grant select on public.telemetria_leituras to authenticated;
grant all on public.telemetria_coletores,public.telemetria_leituras to service_role;
create policy telemetria_coletores_ler on public.telemetria_coletores for select to authenticated
  using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy telemetria_leituras_ler on public.telemetria_leituras for select to authenticated
  using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
commit;
