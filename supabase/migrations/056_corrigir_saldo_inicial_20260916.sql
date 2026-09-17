-- Corrige o saldo inicial após a limpeza operacional para a posição física
-- oficial informada na planilha de 16/09/2026.

do $$
declare
  v_tanques integer;
  v_saldos_corretos integer;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_saldo_inicial_20260916'));

  select count(*) into v_tanques
  from public.tanques
  where referencia in ('TQ-01', 'TQ-02', 'TQ-03', 'TQ-04', 'TQ-05', 'TQ-06')
    and produto_id is not null
    and terminal_id is not null;

  if v_tanques <> 6 then
    raise exception 'Correção cancelada: os seis tanques operacionais não foram encontrados.';
  end if;

  if exists (select 1 from public.ordens)
    or exists (select 1 from public.movimentacoes)
    or exists (select 1 from public.ordens_analises)
    or exists (select 1 from public.temp_e_dens) then
    raise exception 'Correção cancelada: já existem novos dados operacionais após a limpeza.';
  end if;

  truncate table public.movimentacoes_tanque restart identity;

  with saldos(referencia, volume) as (
    values
      ('TQ-01'::text,  55188::numeric),
      ('TQ-02'::text,  65166::numeric),
      ('TQ-03'::text, 233128::numeric),
      ('TQ-04'::text,  94066::numeric),
      ('TQ-05'::text,  40667::numeric),
      ('TQ-06'::text, 166157::numeric)
  )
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
    t.id,
    t.produto_id,
    t.terminal_id,
    timestamp with time zone '2026-09-16 23:59:59-03',
    'Saldo inicial oficial conforme posição física de 16/09/2026 - ' || t.referencia,
    'entrada',
    s.volume,
    s.volume,
    0,
    0
  from saldos s
  join public.tanques t on t.referencia = s.referencia;

  with saldos(referencia, volume) as (
    values
      ('TQ-01'::text,  55188::numeric),
      ('TQ-02'::text,  65166::numeric),
      ('TQ-03'::text, 233128::numeric),
      ('TQ-04'::text,  94066::numeric),
      ('TQ-05'::text,  40667::numeric),
      ('TQ-06'::text, 166157::numeric)
  ), atuais as (
    select
      t.referencia,
      sum(mt.entrada_amb - mt.saida_amb) as saldo_amb,
      sum(mt.entrada_vinte - mt.saida_vinte) as saldo_vinte
    from public.tanques t
    join public.movimentacoes_tanque mt on mt.tanque_id = t.id
    group by t.referencia
  )
  select count(*) into v_saldos_corretos
  from saldos s
  join atuais a on a.referencia = s.referencia
  where a.saldo_amb = s.volume
    and a.saldo_vinte = s.volume;

  if v_saldos_corretos <> 6 then
    raise exception 'Correção cancelada: a validação final dos saldos falhou.';
  end if;
end;
$$;
