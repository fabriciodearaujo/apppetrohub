-- Abertura e fechamento físicos de 22/09/2026 informados pela operação.
-- Altura inicial = fechamento emitido de 21/09; altura final = leitura da foto.
-- A foto não contém horas: segue o intervalo 06:00–20:00 dos CACLs de 21/09.
-- Todos os seis lançamentos e reconciliações ocorrem na mesma transação.

do $$
declare
  v_item record;
  v_anterior public.cacl%rowtype;
  v_atual public.cacl%rowtype;
  v_volume_inicial numeric;
  v_volume_final numeric;
  v_quantidade integer := 0;
begin
  for v_item in
    select * from (values
      ('83000001-2026-4922-8000-000000000001'::uuid,
       'e15913b4-0f64-4fba-a53e-d6ebdaf50f19'::uuid,
       '54ed30c0-f7d1-4fa5-89e2-9bfe02c4070f'::uuid,
       369.2::numeric, 31::numeric, 0.802::numeric, 27::numeric,
       359.9::numeric, 31.5::numeric, 0.802::numeric, 27::numeric, 2468::numeric),
      ('83000002-2026-4922-8000-000000000002'::uuid,
       '3f0d5ac9-f295-4246-ab2e-b3b28121caad'::uuid,
       '78184461-f3b5-4a06-8f12-ff5741771291'::uuid,
       414.4, 30, 0.783, 28,
       405.2, 31, 0.783, 28, 2377),
      ('83000003-2026-4922-8000-000000000003'::uuid,
       '96488353-60b7-4595-b614-04547b7a1449'::uuid,
       'a3d7084a-d269-4f53-9981-2121beb2b327'::uuid,
       732.3, 30.5, 0.733, 30,
       712.0, 28.5, 0.733, 30, 5053),
      ('83000004-2026-4922-8000-000000000004'::uuid,
       'dbd6ada7-130a-4d75-b1c9-0f767ac7c440'::uuid,
       '11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid,
       221.5, 31.5, 0.870, 27.5,
       216.2, 32.5, 0.870, 27.5, 1485),
      ('83000005-2026-4922-8000-000000000005'::uuid,
       'be05eed1-0817-49b8-ae6f-08470c341fcf'::uuid,
       'df7a6ca3-3dd2-4116-be57-003f50c34f93'::uuid,
       10.5, 35, 0.830, 31.5,
       10.5, 35, 0.830, 31.5, 0),
      ('83000006-2026-4922-8000-000000000006'::uuid,
       '6d850214-37cb-418e-9a69-cbd4b7557a8f'::uuid,
       '9b136a41-bcab-45e8-a59d-6c3250176715'::uuid,
       445.6, 33, 0.831, 31.5,
       413.2, 31, 0.831, 31.5, 8417)
    ) as dados (
      id, tanque_id, produto_id,
      altura_inicial, temperatura_inicial, densidade_inicial, amostra_inicial,
      altura_final, temperatura_final, densidade_final, amostra_final,
      saida_20_esperada
    )
  loop
    select * into strict v_anterior
    from public.cacl c
    where c.tanque_id = v_item.tanque_id
      and c.data = date '2026-09-21'
      and c.status = 'emitido';

    if v_anterior.produto_id is distinct from v_item.produto_id
      or v_anterior.terminal_id is distinct from 'e81ac918-4ff5-49c6-8a98-a8d63cc6c355'::uuid
      or v_anterior.altura_total_cm_final is distinct from v_item.altura_inicial
      or v_anterior.temperatura_tanque_final is distinct from v_item.temperatura_inicial
      or v_anterior.densidade_observada_final is distinct from v_item.densidade_inicial
      or v_anterior.temperatura_amostra_final is distinct from v_item.amostra_inicial then
      raise exception 'A abertura do tanque % não coincide com o CACL emitido de 21/09.', v_item.tanque_id;
    end if;

    if exists (
      select 1 from public.cacl c
      where c.tanque_id = v_item.tanque_id
        and c.data = date '2026-09-22'
        and c.status <> 'cancelado'
    ) then
      raise exception 'Já existe CACL não cancelado para o tanque % em 22/09.', v_item.tanque_id;
    end if;

    select a.volume_l into strict v_volume_inicial
    from public.consultar_volume_arqueacao(v_item.tanque_id, v_item.altura_inicial * 10) a;
    select a.volume_l into strict v_volume_final
    from public.consultar_volume_arqueacao(v_item.tanque_id, v_item.altura_final * 10) a;

    if v_volume_inicial is distinct from v_anterior.volume_ambiente_final then
      raise exception 'A arqueação da abertura do tanque % não coincide com o fechamento de 21/09.', v_item.tanque_id;
    end if;

    insert into public.cacl (
      id, data, data_abertura, tipo, status,
      produto_id, tanque_id, terminal_id,
      horario_inicial, altura_total_cm_inicial, volume_ambiente_inicial,
      temperatura_tanque_inicial, densidade_observada_inicial,
      temperatura_amostra_inicial, densidade_20_inicial,
      horario_final, altura_total_cm_final, volume_ambiente_final,
      temperatura_tanque_final, densidade_observada_final,
      temperatura_amostra_final, densidade_20_final,
      observacoes
    ) values (
      v_item.id, date '2026-09-22', date '2026-09-23', 'verificacao', 'pendente',
      v_item.produto_id, v_item.tanque_id, v_anterior.terminal_id,
      time '06:00', v_item.altura_inicial, v_volume_inicial,
      v_item.temperatura_inicial, v_item.densidade_inicial,
      v_item.amostra_inicial, v_anterior.densidade_20_final,
      time '20:00', v_item.altura_final, v_volume_final,
      v_item.temperatura_final, v_item.densidade_final,
      v_item.amostra_final, v_anterior.densidade_20_final,
      'Abertura e fechamento informados pela operação para 22/09/2026. Horários 06:00 e 20:00 adotados conforme CACL de 21/09; a imagem não informa horas.'
    ) returning * into v_atual;

    -- O trigger oficial calcula FCV e litros a 20 °C. A abertura deve
    -- continuar exatamente do fechamento físico do dia anterior.
    if v_atual.volume_20_inicial is distinct from v_anterior.volume_20_final then
      raise exception 'A abertura a 20 °C do tanque % difere do fechamento de 21/09.', v_item.tanque_id;
    end if;

    perform * from public.emitir_cacl_reconciliado(v_item.id);

    select * into strict v_atual from public.cacl where id = v_item.id;
    if v_atual.status <> 'emitido'
      or v_atual.saidas_dia_20 is distinct from v_item.saida_20_esperada then
      raise exception 'CACL do tanque % divergiu na emissão: status %, saídas % L (esperado % L).',
        v_item.tanque_id, v_atual.status, v_atual.saidas_dia_20, v_item.saida_20_esperada;
    end if;

    v_quantidade := v_quantidade + 1;
  end loop;

  if v_quantidade <> 6 then
    raise exception 'Emissão incompleta: % CACL(s) processados.', v_quantidade;
  end if;
end;
$$;
