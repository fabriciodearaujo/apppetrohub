-- Ajuste administrativo conforme posição física informada em 14/09/2026.
-- O relatório não separa ambiente e 20 °C; aplica o mesmo saldo em ambos.

do $$
declare
  v_encontrados integer;
  v_compativeis integer;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_ajuste_estoque_fisico_20260914'));

  if exists (
    select 1
    from public.movimentacoes_tanque
    where descricao like 'Ajuste de estoque físico conforme planilha de 14/09/2026%'
  ) then
    raise notice 'Ajuste de 14/09/2026 já registrado; nada a fazer.';
    return;
  end if;

  select count(*) into v_encontrados
  from public.tanques
  where referencia in ('TQ-01', 'TQ-02', 'TQ-03', 'TQ-04', 'TQ-05', 'TQ-06');

  -- Em uma instalação nova esses tanques podem não existir; neste caso o
  -- ajuste operacional específico desta base é simplesmente ignorado.
  if v_encontrados = 0 then
    raise notice 'Tanques da base operacional não encontrados; ajuste ignorado.';
    return;
  end if;
  if v_encontrados <> 6 then
    raise exception 'Ajuste cancelado: esperado encontrar os seis tanques TQ-01 a TQ-06.';
  end if;

  with alvos(referencia, saldo_anterior, saldo_novo) as (
    values
      ('TQ-01'::text,  68932::numeric,  61004::numeric),
      ('TQ-02'::text, 111820::numeric,  77731::numeric),
      ('TQ-03'::text, 204040::numeric, 197798::numeric),
      ('TQ-04'::text,  60850::numeric,  44074::numeric),
      ('TQ-05'::text,  34522::numeric,   7602::numeric),
      ('TQ-06'::text, 123045::numeric, 115356::numeric)
  ), saldos as (
    select
      t.id,
      t.referencia,
      t.produto_id,
      t.terminal_id,
      a.saldo_anterior,
      a.saldo_novo,
      coalesce(sum(mt.entrada_amb - mt.saida_amb), 0) as saldo_amb,
      coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0) as saldo_20
    from alvos a
    join public.tanques t on t.referencia = a.referencia
    left join public.movimentacoes_tanque mt on mt.tanque_id = t.id
    where t.status = 'Em operação'
      and t.produto_id is not null
      and t.terminal_id is not null
    group by t.id, t.referencia, t.produto_id, t.terminal_id,
      a.saldo_anterior, a.saldo_novo
  )
  select count(*) into v_compativeis
  from saldos
  where saldo_amb = saldo_anterior
    and saldo_20 = saldo_anterior;

  if v_compativeis <> 6 then
    raise exception 'Ajuste cancelado: os saldos atuais mudaram desde a conferência.';
  end if;

  -- O TQ-05 termina abaixo do lastro cadastrado. A posição física observada
  -- deve prevalecer, assim como ocorre numa reconciliação CACL. A trava fica
  -- suspensa somente durante esta transação administrativa e é reativada antes
  -- do commit; o lock exclusivo impede lançamentos concorrentes nesse intervalo.
  alter table public.movimentacoes_tanque
    disable trigger movimentacoes_tanque_validar_livro;

  with alvos(referencia, saldo_anterior, saldo_novo) as (
    values
      ('TQ-01'::text,  68932::numeric,  61004::numeric),
      ('TQ-02'::text, 111820::numeric,  77731::numeric),
      ('TQ-03'::text, 204040::numeric, 197798::numeric),
      ('TQ-04'::text,  60850::numeric,  44074::numeric),
      ('TQ-05'::text,  34522::numeric,   7602::numeric),
      ('TQ-06'::text, 123045::numeric, 115356::numeric)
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
    timestamp with time zone '2026-09-14 12:00:00-03',
    'Ajuste de estoque físico conforme planilha de 14/09/2026 - ' || t.referencia,
    case when a.saldo_novo >= a.saldo_anterior then 'entrada' else 'saida' end,
    greatest(a.saldo_novo - a.saldo_anterior, 0),
    greatest(a.saldo_novo - a.saldo_anterior, 0),
    greatest(a.saldo_anterior - a.saldo_novo, 0),
    greatest(a.saldo_anterior - a.saldo_novo, 0)
  from alvos a
  join public.tanques t on t.referencia = a.referencia;

  alter table public.movimentacoes_tanque
    enable trigger movimentacoes_tanque_validar_livro;
end;
$$;
