-- Impede que os campos de terminal nulos de uma ordem/movimentação abram o
-- escopo para qualquer terminal. Linhas corporativas sem terminal continuam
-- usando escopo_terminal(NULL) nas políticas próprias; neste bloco, porém,
-- somente terminais efetivamente preenchidos participam do OR.

drop policy if exists "ordens_select" on public.ordens;
drop policy if exists "ordens_write" on public.ordens;

create policy "ordens_select" on public.ordens
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      public.is_admin()
      or (terminal_id is not null and public.escopo_terminal(terminal_id))
      or (terminal_id_orig is not null and public.escopo_terminal(terminal_id_orig))
      or (terminal_id_dest is not null and public.escopo_terminal(terminal_id_dest))
    )
  );

create policy "ordens_write" on public.ordens
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('ordens')
    and (
      public.is_admin()
      or (terminal_id is not null and public.escopo_terminal(terminal_id))
      or (terminal_id_orig is not null and public.escopo_terminal(terminal_id_orig))
      or (terminal_id_dest is not null and public.escopo_terminal(terminal_id_dest))
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('ordens')
    and (
      public.is_admin()
      or (terminal_id is not null and public.escopo_terminal(terminal_id))
      or (terminal_id_orig is not null and public.escopo_terminal(terminal_id_orig))
      or (terminal_id_dest is not null and public.escopo_terminal(terminal_id_dest))
    )
  );

drop policy if exists "movimentacoes_select" on public.movimentacoes;
drop policy if exists "movimentacoes_write" on public.movimentacoes;

create policy "movimentacoes_select" on public.movimentacoes
  for select to authenticated
  using (
    public.usuario_ativo()
    and (
      public.is_admin()
      or (terminal_orig_id is not null and public.escopo_terminal(terminal_orig_id))
      or (terminal_dest_id is not null and public.escopo_terminal(terminal_dest_id))
    )
  );

create policy "movimentacoes_write" on public.movimentacoes
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('movimentacoes')
    and (
      public.is_admin()
      or (terminal_orig_id is not null and public.escopo_terminal(terminal_orig_id))
      or (terminal_dest_id is not null and public.escopo_terminal(terminal_dest_id))
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('movimentacoes')
    and (
      public.is_admin()
      or (terminal_orig_id is not null and public.escopo_terminal(terminal_orig_id))
      or (terminal_dest_id is not null and public.escopo_terminal(terminal_dest_id))
    )
  );

drop policy if exists "notas_fiscais_select" on public.notas_fiscais;
drop policy if exists "notas_fiscais_write" on public.notas_fiscais;

create policy "notas_fiscais_select" on public.notas_fiscais
  for select to authenticated
  using (
    public.usuario_ativo()
    and exists (
      select 1
      from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.is_admin()
          or (o.terminal_id is not null and public.escopo_terminal(o.terminal_id))
          or (o.terminal_id_orig is not null and public.escopo_terminal(o.terminal_id_orig))
          or (o.terminal_id_dest is not null and public.escopo_terminal(o.terminal_id_dest))
        )
    )
  );

create policy "notas_fiscais_write" on public.notas_fiscais
  for all to authenticated
  using (
    public.usuario_ativo()
    and public.pode_escrever_tabela('notas_fiscais')
    and exists (
      select 1
      from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.is_admin()
          or (o.terminal_id is not null and public.escopo_terminal(o.terminal_id))
          or (o.terminal_id_orig is not null and public.escopo_terminal(o.terminal_id_orig))
          or (o.terminal_id_dest is not null and public.escopo_terminal(o.terminal_id_dest))
        )
    )
  )
  with check (
    public.usuario_ativo()
    and public.pode_escrever_tabela('notas_fiscais')
    and exists (
      select 1
      from public.ordens o
      where o.id = notas_fiscais.ordem_id
        and (
          public.is_admin()
          or (o.terminal_id is not null and public.escopo_terminal(o.terminal_id))
          or (o.terminal_id_orig is not null and public.escopo_terminal(o.terminal_id_orig))
          or (o.terminal_id_dest is not null and public.escopo_terminal(o.terminal_id_dest))
        )
    )
  );
