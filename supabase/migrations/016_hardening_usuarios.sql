-- Petrohub — Hardening de autorização (usuarios + cadastros_pendentes)
--
-- Contexto: a policy usuarios_update_own restringia a linha, não as colunas,
-- permitindo que qualquer autenticado executasse
--   update public.usuarios set nivel = 3 where id = auth.uid()
-- e se promovesse a administrador.

-- ---------------------------------------------------------------------------
-- Bloqueio de escalonamento de privilégio em public.usuarios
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
  then
    raise exception 'Apenas administradores podem alterar vínculo, nível ou status do usuário.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

drop trigger if exists usuarios_bloqueia_campos_sensiveis_bu on public.usuarios;
create trigger usuarios_bloqueia_campos_sensiveis_bu
before update on public.usuarios
for each row execute function public.usuarios_bloqueia_campos_sensiveis();

-- ---------------------------------------------------------------------------
-- cadastros_pendentes: admin pode aprovar/rejeitar e limpar solicitações
-- ---------------------------------------------------------------------------

drop policy if exists "cadastros_admin_update" on public.cadastros_pendentes;
create policy "cadastros_admin_update"
  on public.cadastros_pendentes for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "cadastros_admin_delete" on public.cadastros_pendentes;
create policy "cadastros_admin_delete"
  on public.cadastros_pendentes for delete to authenticated
  using (public.is_admin());

-- Insert público continua aberto (tela /cadastro), mas só como solicitação
-- pendente e com e-mail em formato válido.
drop policy if exists "cadastros_insert_anon" on public.cadastros_pendentes;
create policy "cadastros_insert_anon"
  on public.cadastros_pendentes for insert
  to anon, authenticated
  with check (
    status = 'pendente'
    and length(trim(nome)) between 3 and 120
    and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'
  );

-- ---------------------------------------------------------------------------
-- Hardening menor: search_path fixo na única função que ainda não tinha
-- ---------------------------------------------------------------------------

create or replace function public.os_manutencao_set_numero()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.numero is null or new.numero = '' then
    new.numero := 'OS-' || lpad(nextval('public.os_manutencao_n_seq')::text, 5, '0');
  end if;
  return new;
end;
$$;
