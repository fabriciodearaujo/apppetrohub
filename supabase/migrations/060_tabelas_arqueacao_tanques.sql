-- Tabelas oficiais de arqueação por tanque.
-- Esta migration cria somente o cadastro e a consulta da curva. O CACL ainda
-- não é alterado e continua recebendo o volume ambiente manualmente.

create table if not exists public.tabelas_arqueacao (
  id uuid primary key default gen_random_uuid(),
  tanque_id uuid not null references public.tanques (id) on delete restrict,
  versao integer not null,
  codigo_certificado text,
  data_emissao date,
  data_validade date,
  unidade_origem text not null default 'mm'
    check (unidade_origem in ('mm', 'cm')),
  permite_interpolacao boolean not null default true,
  ativa boolean not null default true,
  observacoes text,
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (tanque_id, versao),
  check (data_validade is null or data_emissao is null or data_validade >= data_emissao)
);

create unique index if not exists tabelas_arqueacao_uma_ativa_tanque_idx
  on public.tabelas_arqueacao (tanque_id)
  where ativa;

create index if not exists tabelas_arqueacao_tanque_idx
  on public.tabelas_arqueacao (tanque_id, versao desc);

create table if not exists public.pontos_arqueacao (
  id uuid primary key default gen_random_uuid(),
  tabela_id uuid not null references public.tabelas_arqueacao (id) on delete cascade,
  -- A unidade canônica é milímetro, independentemente da unidade do arquivo.
  altura_mm numeric(14, 3) not null check (altura_mm >= 0),
  volume_l numeric(18, 3) not null check (volume_l >= 0),
  created_at timestamptz not null default now(),
  unique (tabela_id, altura_mm)
);

create index if not exists pontos_arqueacao_busca_idx
  on public.pontos_arqueacao (tabela_id, altura_mm);

drop trigger if exists tabelas_arqueacao_set_updated_at on public.tabelas_arqueacao;
create trigger tabelas_arqueacao_set_updated_at
before update on public.tabelas_arqueacao
for each row execute function public.set_updated_at();

alter table public.tabelas_arqueacao enable row level security;
alter table public.pontos_arqueacao enable row level security;

drop policy if exists "tabelas_arqueacao_select" on public.tabelas_arqueacao;
create policy "tabelas_arqueacao_select" on public.tabelas_arqueacao
  for select to authenticated
  using (
    public.usuario_ativo()
    and exists (
      select 1
      from public.tanques t
      where t.id = tanque_id
        and public.escopo_terminal(t.terminal_id)
    )
  );

drop policy if exists "tabelas_arqueacao_write" on public.tabelas_arqueacao;
create policy "tabelas_arqueacao_write" on public.tabelas_arqueacao
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('tabelas_arqueacao')
    and exists (
      select 1
      from public.tanques t
      where t.id = tanque_id
        and public.escopo_terminal(t.terminal_id)
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('tabelas_arqueacao')
    and exists (
      select 1
      from public.tanques t
      where t.id = tanque_id
        and public.escopo_terminal(t.terminal_id)
    )
  );

drop policy if exists "pontos_arqueacao_select" on public.pontos_arqueacao;
create policy "pontos_arqueacao_select" on public.pontos_arqueacao
  for select to authenticated
  using (
    public.usuario_ativo()
    and exists (
      select 1
      from public.tabelas_arqueacao ta
      join public.tanques t on t.id = ta.tanque_id
      where ta.id = tabela_id
        and public.escopo_terminal(t.terminal_id)
    )
  );

drop policy if exists "pontos_arqueacao_write" on public.pontos_arqueacao;
create policy "pontos_arqueacao_write" on public.pontos_arqueacao
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('pontos_arqueacao')
    and exists (
      select 1
      from public.tabelas_arqueacao ta
      join public.tanques t on t.id = ta.tanque_id
      where ta.id = tabela_id
        and public.escopo_terminal(t.terminal_id)
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('pontos_arqueacao')
    and exists (
      select 1
      from public.tabelas_arqueacao ta
      join public.tanques t on t.id = ta.tanque_id
      where ta.id = tabela_id
        and public.escopo_terminal(t.terminal_id)
    )
  );

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo)
values (
  'tabelas_arqueacao',
  'Tabelas de arqueação',
  'Operação',
  'Curvas oficiais dos tanques',
  'i-lucide-ruler',
  45,
  true
)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;

insert into public.card_tabela (card_tipo, tabela) values
  ('tabelas_arqueacao', 'tabelas_arqueacao'),
  ('tabelas_arqueacao', 'pontos_arqueacao'),
  -- Quem já pode gerir tanques também pode gerir suas curvas.
  ('tanques', 'tabelas_arqueacao'),
  ('tanques', 'pontos_arqueacao')
on conflict (card_tipo, tabela) do nothing;

create or replace function public.salvar_tabela_arqueacao(
  p_tabela_id uuid,
  p_tanque_id uuid,
  p_codigo_certificado text,
  p_data_emissao date,
  p_data_validade date,
  p_unidade_origem text,
  p_permite_interpolacao boolean,
  p_ativa boolean,
  p_observacoes text,
  p_pontos jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_versao integer;
  v_terminal_id uuid;
begin
  if not public.usuario_ativo()
    or not public.pode_escrever_tabela('tabelas_arqueacao')
    or not public.pode_escrever_tabela('pontos_arqueacao') then
    raise exception 'Usuário sem permissão para cadastrar tabelas de arqueação.';
  end if;

  select terminal_id into v_terminal_id
  from public.tanques
  where id = p_tanque_id;

  if not found or not public.escopo_terminal(v_terminal_id) then
    raise exception 'Tanque não encontrado ou fora do terminal permitido.';
  end if;

  if p_unidade_origem not in ('mm', 'cm') then
    raise exception 'A unidade da altura deve ser mm ou cm.';
  end if;

  if p_data_validade is not null and p_data_emissao is not null
    and p_data_validade < p_data_emissao then
    raise exception 'A validade não pode ser anterior à emissão.';
  end if;

  if p_pontos is null or jsonb_typeof(p_pontos) <> 'array'
    or jsonb_array_length(p_pontos) < 2 then
    raise exception 'Informe pelo menos dois pontos de arqueação.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    where p.altura_mm is null or p.volume_l is null
      or p.altura_mm < 0 or p.volume_l < 0
  ) then
    raise exception 'Todos os pontos devem ter altura e volume válidos.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    group by p.altura_mm
    having count(*) > 1
  ) then
    raise exception 'Existem alturas duplicadas na tabela.';
  end if;

  if exists (
    select 1
    from (
      select
        p.altura_mm,
        p.volume_l,
        lag(p.volume_l) over (order by p.altura_mm) as volume_anterior
      from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    ) ordenados
    where volume_anterior is not null and volume_l < volume_anterior
  ) then
    raise exception 'O volume não pode diminuir quando a altura aumenta.';
  end if;

  if p_tabela_id is null then
    select coalesce(max(versao), 0) + 1 into v_versao
    from public.tabelas_arqueacao
    where tanque_id = p_tanque_id;

    if p_ativa then
      update public.tabelas_arqueacao
      set ativa = false
      where tanque_id = p_tanque_id and ativa;
    end if;

    insert into public.tabelas_arqueacao (
      tanque_id, versao, codigo_certificado, data_emissao, data_validade,
      unidade_origem, permite_interpolacao, ativa, observacoes, created_by
    ) values (
      p_tanque_id, v_versao, nullif(trim(p_codigo_certificado), ''),
      p_data_emissao, p_data_validade, p_unidade_origem,
      coalesce(p_permite_interpolacao, true), coalesce(p_ativa, true),
      nullif(trim(p_observacoes), ''), auth.uid()
    ) returning id into v_id;
  else
    select id into v_id
    from public.tabelas_arqueacao
    where id = p_tabela_id and tanque_id = p_tanque_id
    for update;

    if not found then
      raise exception 'Tabela de arqueação não encontrada para este tanque.';
    end if;

    if p_ativa then
      update public.tabelas_arqueacao
      set ativa = false
      where tanque_id = p_tanque_id and ativa and id <> v_id;
    end if;

    update public.tabelas_arqueacao
    set codigo_certificado = nullif(trim(p_codigo_certificado), ''),
        data_emissao = p_data_emissao,
        data_validade = p_data_validade,
        unidade_origem = p_unidade_origem,
        permite_interpolacao = coalesce(p_permite_interpolacao, true),
        ativa = coalesce(p_ativa, false),
        observacoes = nullif(trim(p_observacoes), '')
    where id = v_id;

    delete from public.pontos_arqueacao where tabela_id = v_id;
  end if;

  insert into public.pontos_arqueacao (tabela_id, altura_mm, volume_l)
  select v_id, p.altura_mm, p.volume_l
  from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
  order by p.altura_mm;

  return v_id;
end;
$$;

create or replace function public.consultar_volume_arqueacao(
  p_tanque_id uuid,
  p_altura_mm numeric
)
returns table (
  tabela_id uuid,
  versao integer,
  altura_inferior_mm numeric,
  altura_superior_mm numeric,
  volume_l numeric,
  exato boolean,
  interpolado boolean
)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_tabela public.tabelas_arqueacao%rowtype;
  v_inferior public.pontos_arqueacao%rowtype;
  v_superior public.pontos_arqueacao%rowtype;
  v_exato public.pontos_arqueacao%rowtype;
begin
  if p_altura_mm is null or p_altura_mm < 0 then
    raise exception 'Informe uma altura válida em milímetros.';
  end if;

  select * into v_tabela
  from public.tabelas_arqueacao ta
  where ta.tanque_id = p_tanque_id and ta.ativa
  order by ta.versao desc
  limit 1;

  if not found then
    raise exception 'O tanque não possui tabela de arqueação ativa.';
  end if;

  select * into v_exato
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm = p_altura_mm;

  if found then
    return query select v_tabela.id, v_tabela.versao,
      v_exato.altura_mm, v_exato.altura_mm, v_exato.volume_l, true, false;
    return;
  end if;

  if not v_tabela.permite_interpolacao then
    raise exception 'A altura não existe na tabela e a interpolação está desativada.';
  end if;

  select * into v_inferior
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm < p_altura_mm
  order by pa.altura_mm desc limit 1;

  select * into v_superior
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm > p_altura_mm
  order by pa.altura_mm asc limit 1;

  if v_inferior.id is null or v_superior.id is null then
    raise exception 'Altura fora do intervalo coberto pela tabela de arqueação.';
  end if;

  return query select
    v_tabela.id,
    v_tabela.versao,
    v_inferior.altura_mm,
    v_superior.altura_mm,
    round(
      v_inferior.volume_l
      + (p_altura_mm - v_inferior.altura_mm)
      * (v_superior.volume_l - v_inferior.volume_l)
      / (v_superior.altura_mm - v_inferior.altura_mm),
      3
    ),
    false,
    true;
end;
$$;

revoke all on function public.salvar_tabela_arqueacao(
  uuid, uuid, text, date, date, text, boolean, boolean, text, jsonb
) from public;
grant execute on function public.salvar_tabela_arqueacao(
  uuid, uuid, text, date, date, text, boolean, boolean, text, jsonb
) to authenticated;

revoke all on function public.consultar_volume_arqueacao(uuid, numeric) from public;
grant execute on function public.consultar_volume_arqueacao(uuid, numeric) to authenticated;

comment on table public.tabelas_arqueacao is
  'Cabeçalhos versionados das tabelas oficiais de arqueação dos tanques.';
comment on table public.pontos_arqueacao is
  'Curva altura em milímetros para volume ambiente em litros.';
comment on function public.consultar_volume_arqueacao(uuid, numeric) is
  'Consulta a tabela ativa e interpola somente quando a versão permitir.';
