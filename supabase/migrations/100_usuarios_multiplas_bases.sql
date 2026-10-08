-- Uma base (terminal) continua sendo o contexto obrigatório dos lançamentos.
-- O vínculo legado usuarios.terminal_id permanece como base principal para
-- compatibilidade; as permissões efetivas passam a vir desta relação N:N.
create table public.usuario_terminais (
  usuario_id uuid not null references public.usuarios (id) on delete cascade,
  terminal_id uuid not null references public.terminais (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (usuario_id, terminal_id)
);

create index usuario_terminais_terminal_idx
  on public.usuario_terminais (terminal_id, usuario_id);

insert into public.usuario_terminais (usuario_id, terminal_id)
select id, terminal_id from public.usuarios where terminal_id is not null
on conflict do nothing;

alter table public.usuario_terminais enable row level security;
grant select on public.usuario_terminais to authenticated;

create policy "usuario_terminais_select_own_or_admin"
  on public.usuario_terminais for select to authenticated
  using (usuario_id = auth.uid() or public.is_admin());

create policy "usuario_terminais_admin_insert"
  on public.usuario_terminais for insert to authenticated
  with check (public.usuario_ativo() and public.is_admin());

create policy "usuario_terminais_admin_delete"
  on public.usuario_terminais for delete to authenticated
  using (public.usuario_ativo() and public.is_admin());

-- Contas criadas pelos fluxos existentes já recebem acesso à base principal.
create or replace function public.vincular_base_inicial_usuario()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.terminal_id is not null then
    insert into public.usuario_terminais (usuario_id, terminal_id)
    values (new.id, new.terminal_id)
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create trigger usuarios_vincular_base_inicial
after insert on public.usuarios
for each row execute function public.vincular_base_inicial_usuario();

revoke all on function public.vincular_base_inicial_usuario() from public;

-- Alteração da lista e da base principal em uma transação. O cliente nunca
-- ganha acesso apenas por escolher outro terminal na interface.
create or replace function public.salvar_bases_usuario(
  p_usuario_id uuid,
  p_terminal_ids uuid[],
  p_terminal_principal_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_usuario public.usuarios%rowtype;
begin
  if not public.usuario_ativo() or not public.is_admin() then
    raise exception 'Somente administradores podem alterar bases autorizadas.';
  end if;

  select * into v_usuario from public.usuarios
  where id = p_usuario_id for update;
  if not found then raise exception 'Usuário não encontrado.'; end if;

  select coalesce(array_agg(distinct id), '{}'::uuid[])
  into v_ids
  from unnest(coalesce(p_terminal_ids, '{}'::uuid[])) as ids(id)
  where id is not null;

  if p_terminal_principal_id is not null
    and not p_terminal_principal_id = any(v_ids) then
    raise exception 'A base principal deve estar entre as bases autorizadas.';
  end if;
  if cardinality(v_ids) > 0 and p_terminal_principal_id is null then
    raise exception 'Selecione uma base principal.';
  end if;
  if (select count(*) from public.terminais
      where id = any(v_ids) and ativo) <> cardinality(v_ids) then
    raise exception 'Há uma base inexistente ou inativa na seleção.';
  end if;

  update public.usuarios
  set terminal_id = p_terminal_principal_id
  where id = p_usuario_id;

  delete from public.usuario_terminais
  where usuario_id = p_usuario_id
    and not terminal_id = any(v_ids);

  insert into public.usuario_terminais (usuario_id, terminal_id)
  select p_usuario_id, id from unnest(v_ids) as ids(id)
  on conflict do nothing;
end;
$$;

revoke all on function public.salvar_bases_usuario(uuid, uuid[], uuid) from public;
grant execute on function public.salvar_bases_usuario(uuid, uuid[], uuid) to authenticated;

-- A RLS passa a aceitar cada uma das bases atribuídas, sem depender da base
-- principal nem da escolha visual. Linhas sem terminal mantêm a regra legada
-- de dados corporativos para usuários que tenham ao menos uma base.
create or replace function public.escopo_terminal(p_terminal_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.usuario_ativo() and (
    public.is_admin()
    or exists (
      select 1 from public.usuario_terminais ut
      where ut.usuario_id = auth.uid()
        and (p_terminal_id is null or ut.terminal_id = p_terminal_id)
    )
  );
$$;

-- Não listar a outros usuários as bases que não podem acessar.
drop policy if exists "terminais_select_auth" on public.terminais;
create policy "terminais_select_auth" on public.terminais
for select to authenticated
using (public.usuario_ativo() and public.escopo_terminal(id));

notify pgrst, 'reload schema';
