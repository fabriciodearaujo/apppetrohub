-- Reinício dos testes solicitado em 20/09/2026.
--
-- Remove todos os dados operacionais, os saldos dos tanques e a Gestão de
-- Frota. Preserva produtos, tanques, terminais, empresas, usuários, tabelas
-- TCD/TCV e todas as tabelas/pontos de arqueação.

do $$
declare
  v_produtos_antes bigint;
  v_tanques_antes bigint;
  v_tabelas_arqueacao_antes bigint;
  v_pontos_arqueacao_antes bigint;
  v_ordens_removidas bigint;
  v_movimentacoes_removidas bigint;
  v_livro_removido bigint;
  v_cacl_removidos bigint;
  v_conjuntos_removidos bigint;
  v_veiculos_removidos bigint;
  v_motoristas_removidos bigint;
  v_transportadoras_removidas bigint;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_limpeza_operacional_e_frota_20260920'));

  select count(*) into v_produtos_antes from public.produtos;
  select count(*) into v_tanques_antes from public.tanques;
  select count(*) into v_tabelas_arqueacao_antes from public.tabelas_arqueacao;
  select count(*) into v_pontos_arqueacao_antes from public.pontos_arqueacao;
  select count(*) into v_ordens_removidas from public.ordens;
  select count(*) into v_movimentacoes_removidas from public.movimentacoes;
  select count(*) into v_livro_removido from public.movimentacoes_tanque;
  select count(*) into v_cacl_removidos from public.cacl;
  select count(*) into v_conjuntos_removidos from public.conjuntos;
  select count(*) into v_veiculos_removidos from public.veiculos;
  select count(*) into v_motoristas_removidos from public.motoristas;
  select count(*) into v_transportadoras_removidas from public.transportadoras;

  -- Uma única instrução evita que gatilhos de cancelamento gerem estornos e
  -- garante que a limpeza operacional seja atômica.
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

  -- As referências operacionais já foram removidas. A ordem abaixo respeita
  -- os vínculos internos da Gestão de Frota.
  delete from public.conjuntos;
  delete from public.veiculos;
  delete from public.motoristas;
  delete from public.transportadoras;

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
    or exists (select 1 from public.notas_fiscais)
    or exists (select 1 from public.conjuntos)
    or exists (select 1 from public.veiculos)
    or exists (select 1 from public.motoristas)
    or exists (select 1 from public.transportadoras) then
    raise exception 'Limpeza cancelada: restaram registros operacionais ou da Gestão de Frota.';
  end if;

  if (select count(*) from public.produtos) <> v_produtos_antes
    or (select count(*) from public.tanques) <> v_tanques_antes
    or (select count(*) from public.tabelas_arqueacao) <> v_tabelas_arqueacao_antes
    or (select count(*) from public.pontos_arqueacao) <> v_pontos_arqueacao_antes then
    raise exception 'Limpeza cancelada: produtos, tanques ou arqueações foram alterados.';
  end if;

  raise notice
    'Limpeza concluída: % ordens, % movimentações, % lançamentos de tanque, % CACLs, % conjuntos, % veículos, % motoristas e % transportadoras removidos.',
    v_ordens_removidas,
    v_movimentacoes_removidas,
    v_livro_removido,
    v_cacl_removidos,
    v_conjuntos_removidos,
    v_veiculos_removidos,
    v_motoristas_removidos,
    v_transportadoras_removidas;
end;
$$;
