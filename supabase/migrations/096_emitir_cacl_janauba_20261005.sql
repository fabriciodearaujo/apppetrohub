-- Leituras de 05/10/2026 enviadas pela operação. A lacuna de 02–04/10
-- foi autorizada pelo usuário em 06/10/2026; não há CACL físico nesses dias.
-- O livro de estoque é conciliado na abertura de 05/10, sem incluir a lacuna
-- no resultado diário de 05/10. Tudo ocorre em uma única transação.
do $$
declare
  v_item record;
  v_anterior public.cacl%rowtype;
  v_atual public.cacl%rowtype;
  v_volume_inicial numeric;
  v_volume_final numeric;
  v_densidade_20 numeric;
  v_alcool boolean;
  v_quantidade integer := 0;
begin
  for v_item in
    select * from (values
      ('TQ-01', 405.2::numeric, 35.5::numeric, 0.802::numeric, 27::numeric, 376.6::numeric, 31.5::numeric),
      ('TQ-02', 103.9, 35, 0.783, 28, 233.2, 30),
      ('TQ-03', 569.4, 35, 0.733, 30, 589.5, 29.5),
      ('TQ-04', 412.3, 35.5, 0.870, 27.5, 403.4, 32),
      ('TQ-05', 972.0, 35.5, 0.830, 31.5, 942.5, 31),
      ('TQ-06', 917.8, 36, 0.831, 31.5, 1130.4, 31)
    ) as dados (
      referencia, altura_inicial, temperatura_inicial, densidade_observada,
      temperatura_amostra, altura_final, temperatura_final
    )
  loop
    select c.* into strict v_anterior
    from public.cacl c
    join public.tanques t on t.id = c.tanque_id
    where t.referencia = v_item.referencia
      and c.data = date '2026-10-01'
      and c.status = 'emitido';

    select c.* into v_atual
    from public.cacl c
    where c.tanque_id = v_anterior.tanque_id
      and c.data = date '2026-10-05'
      and c.status <> 'cancelado';
    if found then
      if v_atual.status = 'emitido'
        and v_atual.altura_total_cm_inicial = v_item.altura_inicial
        and v_atual.altura_total_cm_final = v_item.altura_final
        and exists (
          select 1 from public.cacl_excecoes_continuidade e
          where e.cacl_id = v_atual.id
            and e.data_fim_lacuna = date '2026-10-04'
            and (
              (e.data_cacl_anterior = date '2026-10-01'
               and e.data_inicio_lacuna = date '2026-10-02')
              or
              (e.data_cacl_anterior = date '2026-10-02'
               and e.data_inicio_lacuna = date '2026-10-03'
               and exists (
                 select 1 from public.cacl sexta
                 where sexta.tanque_id = v_atual.tanque_id
                   and sexta.data = date '2026-10-02'
                   and sexta.status = 'emitido'
               ))
            )
        ) then
        v_quantidade := v_quantidade + 1;
        continue;
      end if;
      raise exception 'CACL de 05/10 para % já existe, mas diverge da emissão esperada.', v_item.referencia;
    end if;

    if exists (
      select 1 from public.cacl c
      where c.tanque_id = v_anterior.tanque_id
        and c.data > date '2026-10-01'
        and c.data < date '2026-10-05'
        and c.status <> 'cancelado'
    ) then
      raise exception 'Já existe CACL posterior a 01/10 para %.', v_item.referencia;
    end if;

    select a.volume_l into strict v_volume_inicial
    from public.consultar_volume_arqueacao(v_anterior.tanque_id, v_item.altura_inicial * 10) a;
    select a.volume_l into strict v_volume_final
    from public.consultar_volume_arqueacao(v_anterior.tanque_id, v_item.altura_final * 10) a;

    select p.tabela_alcool into strict v_alcool
    from public.produtos p where p.id = v_anterior.produto_id;
    if v_alcool then
      select d.densid_vinte into strict v_densidade_20
      from public.lookup_tcd_alcool(v_item.temperatura_amostra, v_item.densidade_observada * 1000) d;
    else
      select d.densid_vinte into strict v_densidade_20
      from public.lookup_tcd_petroleo(v_item.temperatura_amostra, v_item.densidade_observada * 1000) d;
    end if;
    if v_densidade_20 is null then
      raise exception 'TCD sem densidade a 20 °C para %.', v_item.referencia;
    end if;

    insert into public.cacl (
      data, data_abertura, tipo, status, produto_id, tanque_id, terminal_id, empresa_id,
      horario_inicial, altura_total_cm_inicial, volume_ambiente_inicial,
      temperatura_tanque_inicial, densidade_observada_inicial,
      temperatura_amostra_inicial, densidade_20_inicial,
      horario_final, altura_total_cm_final, volume_ambiente_final,
      temperatura_tanque_final, densidade_observada_final,
      temperatura_amostra_final, densidade_20_final, observacoes
    ) values (
      date '2026-10-05', date '2026-10-06', 'verificacao', 'pendente',
      v_anterior.produto_id, v_anterior.tanque_id, v_anterior.terminal_id, v_anterior.empresa_id,
      time '06:00', v_item.altura_inicial, v_volume_inicial,
      v_item.temperatura_inicial, v_item.densidade_observada,
      v_item.temperatura_amostra, v_densidade_20,
      time '20:00', v_item.altura_final, v_volume_final,
      v_item.temperatura_final, v_item.densidade_observada,
      v_item.temperatura_amostra, v_densidade_20,
      'Medições físicas de 05/10/2026. Exceção auditável para 02–04/10 sem leitura; movimentações de 02/10 preservadas e conciliadas na abertura.'
    ) returning * into v_atual;

    insert into public.cacl_excecoes_continuidade (
      cacl_id, data_cacl_anterior, data_inicio_lacuna, data_fim_lacuna,
      motivo, autorizacao
    ) values (
      v_atual.id, date '2026-10-01', date '2026-10-02', date '2026-10-04',
      'Sem medições físicas de tanque no intervalo; há movimentações operacionais em 02/10 que permanecem no livro.',
      'Usuário confirmou em 06/10/2026: emitir seis CACLs de 05/10 com exceção auditável, sem apuração física de 02–04/10.'
    );

    perform * from public.emitir_cacl_reconciliado(v_atual.id);
    select * into strict v_atual from public.cacl where id = v_atual.id;
    if v_atual.status <> 'emitido' then
      raise exception 'Falha na emissão do CACL de %.', v_item.referencia;
    end if;
    v_quantidade := v_quantidade + 1;
  end loop;

  if v_quantidade <> 6 then
    raise exception 'Emissão incompleta: % CACLs processados.', v_quantidade;
  end if;
end;
$$;
