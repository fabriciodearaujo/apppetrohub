-- Petrohub — Usuário sem terminal não vê dados operacionais
--
-- Até a 018, `escopo_terminal` tratava `current_user_terminal() is null`
-- como "enxerga todos os terminais". Isso virava atalho de privilégio:
-- bastava deixar o vínculo em branco no perfil.
--
-- Agora: só admin passa sem terminal; demais precisam de vínculo e a linha
-- tem de ser do mesmo terminal (ou sem terminal — dado corporativo).

create or replace function public.escopo_terminal(p_terminal_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_admin()
    or (
      public.current_user_terminal() is not null
      and (
        p_terminal_id is null
        or p_terminal_id = public.current_user_terminal()
      )
    );
$$;
