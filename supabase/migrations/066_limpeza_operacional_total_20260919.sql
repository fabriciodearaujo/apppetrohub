-- Reinício operacional solicitado em 19/09/2026.
--
-- Remove ordens, movimentações, certificados, medições laboratoriais,
-- bombeios e CACLs. Preserva todos os cadastros mestres, os tanques e suas
-- tabelas/pontos de arqueação. Como o saldo é calculado exclusivamente pelo
-- livro movimentacoes_tanque, esvaziar o livro deixa todos os tanques em zero.

do $$
declare
  v_tanques_antes bigint;
  v_tabelas_arqueacao_antes bigint;
  v_pontos_arqueacao_antes bigint;
  v_ordens_removidas bigint;
  v_movimentacoes_removidas bigint;
  v_livro_removido bigint;
  v_cacl_removidos bigint;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_limpeza_operacional_total_20260919'));

  select count(*) into v_tanques_antes from public.tanques;
  select count(*) into v_tabelas_arqueacao_antes from public.tabelas_arqueacao;
  select count(*) into v_pontos_arqueacao_antes from public.pontos_arqueacao;
  select count(*) into v_ordens_removidas from public.ordens;
  select count(*) into v_movimentacoes_removidas from public.movimentacoes;
  select count(*) into v_livro_removido from public.movimentacoes_tanque;
  select count(*) into v_cacl_removidos from public.cacl;

  -- TRUNCATE em uma única instrução evita que os gatilhos de cancelamento
  -- criem estornos durante a limpeza e mantém a operação atômica.
  truncate table
    public.notas_fiscais,
    public.movimentacoes_tanque,
    public.ordens_analises,
    public.temp_e_dens,
    public.medicoes,
    public.bombeios,
    public.cacl,
    public.movimentacoes,
    public.ordens
  restart identity;

  alter sequence if exists public.ordens_n_controle_seq restart with 1;
  alter sequence if exists public.ordens_analises_n_controle_seq restart with 1;
  alter sequence if exists public.cacl_n_controle_seq restart with 1;
  alter sequence if exists public.bombeios_n_controle_seq restart with 1;
  alter sequence if exists public.medicoes_n_controle_seq restart with 1;

  if exists (select 1 from public.ordens)
    or exists (select 1 from public.movimentacoes)
    or exists (select 1 from public.movimentacoes_tanque)
    or exists (select 1 from public.ordens_analises)
    or exists (select 1 from public.temp_e_dens)
    or exists (select 1 from public.medicoes)
    or exists (select 1 from public.bombeios)
    or exists (select 1 from public.cacl)
    or exists (select 1 from public.notas_fiscais) then
    raise exception 'Limpeza operacional cancelada: restaram registros operacionais.';
  end if;

  if (select count(*) from public.tanques) <> v_tanques_antes
    or (select count(*) from public.tabelas_arqueacao) <> v_tabelas_arqueacao_antes
    or (select count(*) from public.pontos_arqueacao) <> v_pontos_arqueacao_antes then
    raise exception 'Limpeza operacional cancelada: tanques ou arqueações foram alterados.';
  end if;

  raise notice
    'Limpeza concluída: % ordens, % movimentações, % lançamentos de tanque e % CACLs removidos. % tanques, % tabelas e % pontos de arqueação preservados.',
    v_ordens_removidas,
    v_movimentacoes_removidas,
    v_livro_removido,
    v_cacl_removidos,
    v_tanques_antes,
    v_tabelas_arqueacao_antes,
    v_pontos_arqueacao_antes;
end;
$$;
