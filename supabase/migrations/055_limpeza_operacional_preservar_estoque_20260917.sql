-- Consolida o estoque atual e remove os dados operacionais usados nos testes.
-- Cadastros mestres (produtos, tanques, frota, pessoas e empresas) são preservados.

do $$
declare
  v_tanques_snapshot integer;
  v_tanques_validados integer;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_limpeza_operacional_20260917'));

  create temporary table estoque_snapshot_20260917
  on commit drop
  as
  select
    t.id as tanque_id,
    t.produto_id,
    t.terminal_id,
    t.referencia,
    t.capacidade,
    coalesce(sum(mt.entrada_amb - mt.saida_amb), 0)::numeric as saldo_amb,
    coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)::numeric as saldo_vinte
  from public.tanques t
  left join public.movimentacoes_tanque mt on mt.tanque_id = t.id
  group by t.id, t.produto_id, t.terminal_id, t.referencia, t.capacidade;

  select count(*) into v_tanques_snapshot
  from estoque_snapshot_20260917;

  if v_tanques_snapshot = 0 then
    raise exception 'Limpeza cancelada: nenhum tanque foi encontrado.';
  end if;

  if exists (
    select 1
    from estoque_snapshot_20260917
    where produto_id is null
       or terminal_id is null
       or saldo_amb < 0
       or saldo_vinte < 0
       or saldo_amb > capacidade
  ) then
    raise exception 'Limpeza cancelada: o estoque atual contém tanque sem vínculo ou saldo inválido.';
  end if;

  -- Todas as tabelas abaixo são operacionais. TRUNCATE evita que gatilhos de
  -- cancelamento gerem lançamentos inversos durante a limpeza.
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

  -- O saldo consolidado fica imediatamente anterior ao dia 17/09 para ser a
  -- abertura correta do dia, sem aparecer como carga ou descarga operacional.
  insert into public.movimentacoes_tanque (
    tanque_id,
    produto_id,
    terminal_id,
    data_mov,
    descricao,
    tipo_mov,
    entrada_amb,
    entrada_vinte,
    saida_amb,
    saida_vinte
  )
  select
    tanque_id,
    produto_id,
    terminal_id,
    timestamp with time zone '2026-09-16 23:59:59-03',
    'Saldo inicial consolidado após limpeza operacional de 17/09/2026 - ' || referencia,
    'entrada',
    saldo_amb,
    saldo_vinte,
    0,
    0
  from estoque_snapshot_20260917
  where saldo_amb <> 0 or saldo_vinte <> 0;

  select count(*) into v_tanques_validados
  from estoque_snapshot_20260917 s
  where not exists (
    select 1
    from public.movimentacoes_tanque mt
    where mt.tanque_id = s.tanque_id
    group by mt.tanque_id
    having sum(mt.entrada_amb - mt.saida_amb) = s.saldo_amb
       and sum(mt.entrada_vinte - mt.saida_vinte) = s.saldo_vinte
  )
  and (s.saldo_amb <> 0 or s.saldo_vinte <> 0);

  if v_tanques_validados <> 0 then
    raise exception 'Limpeza cancelada: a validação dos saldos consolidados falhou.';
  end if;

  alter sequence if exists public.ordens_n_controle_seq restart with 1;
  alter sequence if exists public.ordens_analises_n_controle_seq restart with 1;
  alter sequence if exists public.cacl_n_controle_seq restart with 1;
  alter sequence if exists public.bombeios_n_controle_seq restart with 1;
  alter sequence if exists public.medicoes_n_controle_seq restart with 1;
end;
$$;

-- A antiga RPC também apagava os tanques. Depois desta limpeza controlada ela
-- não deve continuar disponível para uma execução acidental.
drop function if exists public.resetar_dados_operacionais();
