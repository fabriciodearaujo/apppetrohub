-- Ajuste administrativo conforme posição física informada em 15/09/2026.
-- O relatório não separa ambiente e 20 °C; aplica o mesmo saldo em ambos.

do $$
declare
  v_encontrados integer;
  v_compativeis integer;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_ajuste_estoque_fisico_20260915'));

  if exists (
    select 1
    from public.movimentacoes_tanque
    where descricao like 'Ajuste de estoque físico conforme planilha de 15/09/2026%'
  ) then
    raise notice 'Ajuste de 15/09/2026 já registrado; nada a fazer.';
    return;
  end if;

  select count(*) into v_encontrados
  from public.tanques
  where referencia in ('TQ-01', 'TQ-02', 'TQ-03', 'TQ-04', 'TQ-05', 'TQ-06')
    and status = 'Em operação'
    and produto_id is not null
    and terminal_id is not null;

  if v_encontrados = 0 then
    raise notice 'Tanques da base operacional não encontrados; ajuste ignorado.';
    return;
  end if;
  if v_encontrados <> 6 then
    raise exception 'Ajuste cancelado: esperado encontrar os seis tanques TQ-01 a TQ-06.';
  end if;

  -- A posição física pode ficar abaixo do lastro cadastrado. A trava do livro
  -- fica suspensa somente nesta transação administrativa.
  alter table public.movimentacoes_tanque
    disable trigger movimentacoes_tanque_validar_livro;

  with alvos(referencia, saldo_novo) as (
    values
      ('TQ-01'::text,  61004::numeric),
      ('TQ-02'::text,  74233::numeric),
      ('TQ-03'::text, 190406::numeric),
      ('TQ-04'::text,  99248::numeric),
      ('TQ-05'::text,   5795::numeric),
      ('TQ-06'::text, 170522::numeric)
  ), saldos as (
    select
      t.id,
      t.referencia,
      t.produto_id,
      t.terminal_id,
      a.saldo_novo,
      coalesce(sum(mt.entrada_amb - mt.saida_amb), 0) as saldo_amb,
      coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0) as saldo_20
    from alvos a
    join public.tanques t on t.referencia = a.referencia
    left join public.movimentacoes_tanque mt on mt.tanque_id = t.id
    group by t.id, t.referencia, t.produto_id, t.terminal_id, a.saldo_novo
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
    s.id,
    s.produto_id,
    s.terminal_id,
    timestamp with time zone '2026-09-15 12:00:00-03',
    'Ajuste de estoque físico conforme planilha de 15/09/2026 - ' || s.referencia,
    case when s.saldo_novo >= s.saldo_20 then 'entrada' else 'saida' end,
    greatest(s.saldo_novo - s.saldo_amb, 0),
    greatest(s.saldo_novo - s.saldo_20, 0),
    greatest(s.saldo_amb - s.saldo_novo, 0),
    greatest(s.saldo_20 - s.saldo_novo, 0)
  from saldos s
  where s.saldo_amb <> s.saldo_novo
     or s.saldo_20 <> s.saldo_novo;

  alter table public.movimentacoes_tanque
    enable trigger movimentacoes_tanque_validar_livro;

  with alvos(referencia, saldo_novo) as (
    values
      ('TQ-01'::text,  61004::numeric),
      ('TQ-02'::text,  74233::numeric),
      ('TQ-03'::text, 190406::numeric),
      ('TQ-04'::text,  99248::numeric),
      ('TQ-05'::text,   5795::numeric),
      ('TQ-06'::text, 170522::numeric)
  ), saldos as (
    select
      t.referencia,
      a.saldo_novo,
      coalesce(sum(mt.entrada_amb - mt.saida_amb), 0) as saldo_amb,
      coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0) as saldo_20
    from alvos a
    join public.tanques t on t.referencia = a.referencia
    left join public.movimentacoes_tanque mt on mt.tanque_id = t.id
    group by t.referencia, a.saldo_novo
  )
  select count(*) into v_compativeis
  from saldos
  where saldo_amb = saldo_novo
    and saldo_20 = saldo_novo;

  if v_compativeis <> 6 then
    raise exception 'Ajuste cancelado: a validação final dos seis saldos falhou.';
  end if;
end;
$$;
