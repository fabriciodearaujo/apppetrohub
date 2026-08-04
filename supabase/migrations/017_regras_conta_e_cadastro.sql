-- Petrohub — Regras de conta e de solicitação de cadastro
--
-- Fecha três brechas remanescentes da 016:
--   1. o próprio usuário zerava senha_temporaria e pulava a troca obrigatória;
--   2. o único admin ativo podia se rebaixar e deixar o sistema sem gestão;
--   3. o rate limit de /cadastro só existia no frontend (time_bucket vinha do
--      cliente, que podia mandar qualquer valor).

-- ---------------------------------------------------------------------------
-- 1. senha_temporaria só muda por admin ou pela chave de serviço
-- ---------------------------------------------------------------------------

create or replace function public.usuarios_bloqueia_campos_sensiveis()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Chave de serviço e alterações internas do banco não passam por esta regra.
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
    or new.email is distinct from old.email
    or new.nivel is distinct from old.nivel
    or new.status is distinct from old.status
    or new.empresa_id is distinct from old.empresa_id
    or new.terminal_id is distinct from old.terminal_id
    or new.filial_id is distinct from old.filial_id
    or new.senha_temporaria is distinct from old.senha_temporaria
  then
    raise exception 'Apenas administradores podem alterar vínculo, nível, status ou senha temporária do usuário.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. O sistema nunca fica sem administrador ativo
-- ---------------------------------------------------------------------------

create or replace function public.usuarios_protege_ultimo_admin()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  continua_admin_ativo boolean;
  outros_admins integer;
begin
  if old.nivel >= 3 and old.status = 'ativo' then
    if tg_op = 'DELETE' then
      continua_admin_ativo := false;
    else
      continua_admin_ativo := new.nivel >= 3 and new.status = 'ativo';
    end if;

    if not continua_admin_ativo then
      select count(*) into outros_admins
      from public.usuarios
      where nivel >= 3
        and status = 'ativo'
        and id <> old.id;

      if outros_admins = 0 then
        raise exception 'Este é o último administrador ativo: promova outro antes de rebaixar, inativar ou remover.'
          using errcode = '42501';
      end if;
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;

  return new;
end;
$$;

drop trigger if exists usuarios_protege_ultimo_admin_bud on public.usuarios;
create trigger usuarios_protege_ultimo_admin_bud
before update or delete on public.usuarios
for each row execute function public.usuarios_protege_ultimo_admin();

-- ---------------------------------------------------------------------------
-- 3. Rate limit de cadastros_pendentes calculado no servidor
-- ---------------------------------------------------------------------------

-- Janela de 10 minutos, igual à usada pelo frontend em app/stores/auth.ts.
create or replace function public.cadastros_pendentes_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  bucket bigint;
  tentativas integer;
begin
  bucket := floor(extract(epoch from now()) / 600)::bigint;

  -- O valor enviado pelo cliente é descartado.
  new.time_bucket := bucket;
  new.client_id := nullif(trim(coalesce(new.client_id, '')), '');
  new.email := lower(trim(new.email));

  select count(*) into tentativas
  from public.cadastros_pendentes cp
  where cp.time_bucket = bucket
    and (
      lower(cp.email) = new.email
      or (new.client_id is not null and cp.client_id = new.client_id)
    );

  if tentativas >= 3 then
    raise exception 'Muitas solicitações de cadastro. Tente novamente em alguns minutos.'
      using errcode = '54000';
  end if;

  return new;
end;
$$;

drop trigger if exists cadastros_pendentes_rate_limit_bi on public.cadastros_pendentes;
create trigger cadastros_pendentes_rate_limit_bi
before insert on public.cadastros_pendentes
for each row execute function public.cadastros_pendentes_rate_limit();

create index if not exists cadastros_pendentes_bucket_idx
  on public.cadastros_pendentes (time_bucket);
