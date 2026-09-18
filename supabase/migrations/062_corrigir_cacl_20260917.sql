-- Corrige os seis CACLs de 17/09/2026 após conferência das leituras físicas.
-- A densidade observada e a temperatura da amostra são repetidas entre o
-- fechamento e a abertura; altura e temperatura do tanque pertencem a cada
-- leitura. As movimentações operacionais não são alteradas.

do $$
declare
  v_item record;
  v_cacl public.cacl%rowtype;
begin
  for v_item in
    select *
    from (values
      -- id, fechamento: altura/amb/20/temp/dens20/fcv, abertura: altura/amb/20/temp/dens20/fcv
      ('c2f9fa24-1a8b-4863-9ff6-8eff1599a09f'::uuid,
        185.8::numeric, 50600.25::numeric, 50154.968::numeric, 28::numeric, 807.9::numeric, 0.9912::numeric,
        185.8::numeric, 50600.25::numeric, 50154.968::numeric, 28::numeric, 807.9::numeric, 0.9912::numeric),
      ('542b9e8a-4c8d-4f82-9a55-a2bce6547fb7'::uuid,
        240.5::numeric, 65105.42::numeric, 64389.260::numeric, 30::numeric, 789.7::numeric, 0.9890::numeric,
        239.5::numeric, 64841.64::numeric, 64271.034::numeric, 28::numeric, 789.7::numeric, 0.9912::numeric),
      ('9f833d36-26ca-42ff-a354-5d29747aacfb'::uuid,
        867.3::numeric, 230213.56::numeric, 227543.083::numeric, 30.5::numeric, 741.0::numeric, 0.9884::numeric,
        865.0::numeric, 229607.46::numeric, 227563.954::numeric, 28::numeric, 741.0::numeric, 0.9911::numeric),
      ('5ffa134a-51fd-4bfc-b688-cd1600cce09c'::uuid,
        339.4::numeric, 91426.86::numeric, 90658.874::numeric, 31::numeric, 874.8::numeric, 0.9916::numeric,
        338.7::numeric, 91241.99::numeric, 90585.048::numeric, 29.5::numeric, 874.8::numeric, 0.9928::numeric),
      ('25c13904-87b2-49ff-98af-29687379277d'::uuid,
        85.0::numeric, 24139.95::numeric, 23884.067::numeric, 33::numeric, 837.7::numeric, 0.9894::numeric,
        84.6::numeric, 24034.48::numeric, 23875.852::numeric, 28::numeric, 837.7::numeric, 0.9934::numeric),
      ('eb1ac4d8-b052-475a-bd50-b0daa9c4915c'::uuid,
        812.1::numeric, 216017.76::numeric, 214419.229::numeric, 29::numeric, 838.7::numeric, 0.9926::numeric,
        812.1::numeric, 216017.76::numeric, 214419.229::numeric, 29::numeric, 838.7::numeric, 0.9926::numeric)
    ) as x(
      id,
      altura_fechamento, ambiente_fechamento, vinte_fechamento, temp_fechamento, dens20_fechamento, fcv_fechamento,
      altura_abertura, ambiente_abertura, vinte_abertura, temp_abertura, dens20_abertura, fcv_abertura
    )
  loop
    select * into v_cacl
    from public.cacl
    where id = v_item.id
    for update;

    if not found or v_cacl.data <> date '2026-09-17'
      or v_cacl.data_abertura <> date '2026-09-18' then
      raise exception 'CACL % não encontrado ou fora do período esperado.', v_item.id;
    end if;

    -- Permite repetir a migration com segurança se o registro já estiver certo.
    if v_cacl.status = 'emitido'
      and v_cacl.volume_20_inicial = v_item.vinte_fechamento
      and v_cacl.volume_20_final = v_item.vinte_abertura then
      continue;
    end if;

    if v_cacl.status = 'emitido' then
      perform public.cancelar_cacl_reconciliado(v_item.id);
    end if;

    update public.cacl
    set status = 'pendente',
        altura_total_cm_inicial = v_item.altura_fechamento,
        volume_ambiente_inicial = v_item.ambiente_fechamento,
        volume_20_inicial = v_item.vinte_fechamento,
        temperatura_tanque_inicial = v_item.temp_fechamento,
        densidade_20_inicial = v_item.dens20_fechamento,
        fator_correcao_inicial = v_item.fcv_fechamento,
        altura_total_cm_final = v_item.altura_abertura,
        volume_ambiente_final = v_item.ambiente_abertura,
        volume_20_final = v_item.vinte_abertura,
        temperatura_tanque_final = v_item.temp_abertura,
        -- A amostra e a densidade observada permanecem iguais às do fechamento.
        temperatura_amostra_final = temperatura_amostra_inicial,
        densidade_observada_final = densidade_observada_inicial,
        densidade_20_final = v_item.dens20_abertura,
        fator_correcao_final = v_item.fcv_abertura,
        entrada_saida_ambiente = null,
        entrada_saida_20 = null,
        total_entradas = null,
        total_saidas = null,
        estoque_final_calculado = null,
        sobra_perda = null,
        resultado_dia_ambiente = null,
        resultado_dia_20 = null,
        estoque_fechamento_esperado_ambiente = null,
        estoque_fechamento_esperado_20 = null,
        entradas_dia_20 = null,
        saidas_dia_20 = null
    where id = v_item.id;

    perform public.emitir_cacl_reconciliado(v_item.id);

    if not exists (
      select 1 from public.cacl c
      where c.id = v_item.id
        and c.status = 'emitido'
        and c.volume_20_inicial = v_item.vinte_fechamento
        and c.volume_20_final = v_item.vinte_abertura
    ) then
      raise exception 'Falha ao reemitir o CACL %.', v_item.id;
    end if;
  end loop;
end;
$$;
