-- A leitura inicial da planilha de 05/10 foi confirmada pela operação como
-- fechamento físico de sexta, 02/10. Reatribui a apuração a sexta sem alterar
-- as vendas, mantendo 03–04/10 como lacuna documentada (fim de semana).
-- Os seis CACLs de segunda são reemitidos com as mesmas leituras e resultados.

create table if not exists public.cacl_retificacoes_continuidade (
  cacl_05_id uuid primary key references public.cacl(id) on delete restrict,
  cacl_05_antes jsonb not null,
  ajustes_05_antes jsonb not null,
  excecao_antes jsonb not null,
  motivo text not null,
  registrado_em timestamptz not null default now()
);
alter table public.cacl_retificacoes_continuidade enable row level security;
revoke all on public.cacl_retificacoes_continuidade from public, anon, authenticated;

do $$
declare
  v_segunda public.cacl%rowtype;
  v_quinta public.cacl%rowtype;
  v_sexta public.cacl%rowtype;
  v_total integer := 0;
begin
  -- Idempotente para aplicar via migrations após a retificação administrativa.
  if (select count(*) from public.cacl c
      join public.cacl_excecoes_continuidade e on e.cacl_id = c.id
      where c.data = date '2026-10-05' and c.status = 'emitido'
        and e.data_cacl_anterior = date '2026-10-02'
        and e.data_inicio_lacuna = date '2026-10-03'
        and e.data_fim_lacuna = date '2026-10-04') = 6
     and (select count(*) from public.cacl
          where data = date '2026-10-02' and status = 'emitido') = 6
     and (select count(*) from public.cacl_retificacoes_continuidade) >= 6 then
    return;
  end if;

  if (select count(*) from public.cacl c
      join public.cacl_excecoes_continuidade e on e.cacl_id = c.id
      where c.data = date '2026-10-05' and c.status = 'emitido'
        and e.data_cacl_anterior = date '2026-10-01'
        and e.data_inicio_lacuna = date '2026-10-02'
        and e.data_fim_lacuna = date '2026-10-04') <> 6 then
    raise exception 'Esperados seis CACLs de segunda com a exceção original de 02–04/10.';
  end if;
  if exists (
    select 1 from public.cacl c
    where c.data = date '2026-10-02' and c.status <> 'cancelado'
  ) or exists (
    select 1 from public.cacl c
    where c.data > date '2026-10-05' and c.status = 'emitido'
  ) then
    raise exception 'Há CACLs conflitantes ou posteriores; retificação manual necessária.';
  end if;

  -- Preserva o estado original antes de cancelar os ajustes derivados.
  for v_segunda in
    select * from public.cacl
    where data = date '2026-10-05' and status = 'emitido'
    order by tanque_id
  loop
    insert into public.cacl_retificacoes_continuidade (
      cacl_05_id, cacl_05_antes, ajustes_05_antes, excecao_antes, motivo
    )
    select
      v_segunda.id, to_jsonb(v_segunda),
      coalesce((select jsonb_agg(to_jsonb(mt) order by mt.data_mov, mt.id)
                from public.movimentacoes_tanque mt where mt.cacl_id = v_segunda.id), '[]'::jsonb),
      to_jsonb(e),
      'A leitura inicial de 05/10 foi confirmada como fechamento de 02/10. Reatribuição do resultado de sexta e redução da lacuna para 03–04/10.'
    from public.cacl_excecoes_continuidade e where e.cacl_id = v_segunda.id;

    perform public.cancelar_cacl_reconciliado(v_segunda.id);
  end loop;

  for v_segunda in
    select c.* from public.cacl c
    join public.cacl_retificacoes_continuidade r on r.cacl_05_id = c.id
    where c.data = date '2026-10-05' and c.status = 'cancelado'
    order by c.tanque_id
  loop
    select * into strict v_quinta from public.cacl c
    where c.tanque_id = v_segunda.tanque_id
      and c.data = date '2026-10-01' and c.status = 'emitido';

    insert into public.cacl (
      data, data_abertura, tipo, status, produto_id, tanque_id, terminal_id, empresa_id,
      horario_inicial, altura_total_cm_inicial, volume_ambiente_inicial,
      temperatura_tanque_inicial, densidade_observada_inicial,
      temperatura_amostra_inicial, densidade_20_inicial,
      horario_final, altura_total_cm_final, volume_ambiente_final,
      temperatura_tanque_final, densidade_observada_final,
      temperatura_amostra_final, densidade_20_final, observacoes
    ) values (
      date '2026-10-02', date '2026-10-03', 'verificacao', 'pendente',
      v_quinta.produto_id, v_quinta.tanque_id, v_quinta.terminal_id, v_quinta.empresa_id,
      time '06:00', v_quinta.altura_total_cm_final, v_quinta.volume_ambiente_final,
      v_quinta.temperatura_tanque_final, v_quinta.densidade_observada_final,
      v_quinta.temperatura_amostra_final, v_quinta.densidade_20_final,
      time '20:00', v_segunda.altura_total_cm_inicial, v_segunda.volume_ambiente_inicial,
      v_segunda.temperatura_tanque_inicial, v_segunda.densidade_observada_inicial,
      v_segunda.temperatura_amostra_inicial, v_segunda.densidade_20_inicial,
      'Abertura herdada do fechamento de 01/10; fechamento de sexta confirmado pela operação como as leituras iniciais da planilha de 05/10.'
    ) returning * into v_sexta;

    if v_sexta.volume_20_inicial is distinct from v_quinta.volume_20_final
      or v_sexta.volume_20_final is distinct from v_segunda.volume_20_inicial then
      raise exception 'Volumes físicos não coincidem para tanque %.', v_segunda.tanque_id;
    end if;

    perform * from public.emitir_cacl_reconciliado(v_sexta.id);
    select * into strict v_sexta from public.cacl where id = v_sexta.id;
    if v_sexta.status <> 'emitido' then
      raise exception 'CACL de sexta não foi emitido para tanque %.', v_segunda.tanque_id;
    end if;

    update public.cacl_excecoes_continuidade
    set data_cacl_anterior = date '2026-10-02',
        data_inicio_lacuna = date '2026-10-03',
        data_fim_lacuna = date '2026-10-04',
        motivo = 'Sem medição física em 03–04/10; sexta-feira 02/10 possui CACL próprio.',
        autorizacao = 'Operação confirmou em 06/10/2026 que a leitura inicial da planilha de 05/10 é o fechamento de sexta-feira 02/10. Fim de semana sem medição.'
    where cacl_id = v_segunda.id;

    update public.cacl
    set status = 'pendente',
        observacoes = observacoes || ' Retificado em 06/10/2026: sexta-feira 02/10 apurada separadamente; exceção restrita a 03–04/10.',
        entrada_saida_ambiente = null, entrada_saida_20 = null,
        total_entradas = null, total_saidas = null,
        estoque_final_calculado = null, sobra_perda = null,
        resultado_dia_ambiente = null, resultado_dia_20 = null,
        estoque_fechamento_esperado_ambiente = null,
        estoque_fechamento_esperado_20 = null,
        entradas_dia_20 = null, saidas_dia_20 = null
    where id = v_segunda.id and status = 'cancelado';

    perform * from public.emitir_cacl_reconciliado(v_segunda.id);
    select * into strict v_segunda from public.cacl where id = v_segunda.id;
    if v_segunda.status <> 'emitido'
      or v_segunda.resultado_dia_20 is distinct from
        (select (r.cacl_05_antes->>'resultado_dia_20')::numeric
         from public.cacl_retificacoes_continuidade r where r.cacl_05_id = v_segunda.id)
      or exists (select 1 from public.movimentacoes_tanque mt
                 where mt.cacl_id = v_segunda.id
                   and mt.data_mov = ((date '2026-10-05' + time '06:00') at time zone 'America/Sao_Paulo')) then
      raise exception 'Resultado de segunda mudou ou abertura criou ajuste para tanque %.', v_segunda.tanque_id;
    end if;
    v_total := v_total + 1;
  end loop;

  if v_total <> 6 then
    raise exception 'Retificação incompleta: % tanques.', v_total;
  end if;
end;
$$;
