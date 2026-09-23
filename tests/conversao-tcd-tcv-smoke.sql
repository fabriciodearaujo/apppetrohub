-- Execute após migrations + seed. O teste é somente leitura e não persiste dados.
begin;

do $$
declare
  v_valor numeric;
  v_bloqueou boolean := false;
begin
  -- Exemplo da Tabela I/ANP: 0,7852 g/mL a 26 °C interpola para
  -- 0,7895 g/mL a 20 °C.
  select densid_vinte into v_valor
  from public.lookup_tcd_petroleo(26, 785.2);

  if v_valor is distinct from 789.5 then
    raise exception 'TCD petróleo: esperado 789.5, obtido %', v_valor;
  end if;

  -- Exemplo da Tabela II/ANP: 0,7468 g/mL é aproximado para a coluna
  -- par 0,746 e, a 24,5 °C, resulta em FCV 0,9951.
  select fcv into v_valor
  from public.lookup_tcv_petroleo(24.5, 746.8);

  if v_valor is distinct from 0.9951 then
    raise exception 'TCV petróleo: esperado 0.9951, obtido %', v_valor;
  end if;

  -- B100: a análise observada resulta em 878,4 kg/m³ a 20 °C.
  select densid_vinte into v_valor
  from public.lookup_tcd_petroleo(31.5, 871);

  if v_valor is distinct from 878.4 then
    raise exception 'TCD petróleo/B100: esperado 878.4, obtido %', v_valor;
  end if;

  -- A densidade 878,4 arredonda para a última coluna válida, 878.
  select fcv into v_valor
  from public.lookup_tcv_petroleo(32, 878.4);

  if v_valor is distinct from 0.9909 then
    raise exception 'TCV petróleo/B100: esperado 0.9909, obtido %', v_valor;
  end if;

  -- A coluna arredondada 880 não existe: não aceitar valor realmente fora.
  v_bloqueou := false;
  begin
    perform * from public.lookup_tcv_petroleo(32, 879.1);
  exception when others then
    if sqlerrm like 'Densidade % fora da TCV de petróleo%' then
      v_bloqueou := true;
    else
      raise;
    end if;
  end;

  if not v_bloqueou then
    raise exception 'TCV petróleo aceitou densidade fora da última coluna.';
  end if;

  -- Caso operacional de etanol já conferido com a planilha da base.
  select densid_vinte into v_valor
  from public.lookup_tcd_alcool(22.5, 806);

  if v_valor is distinct from 808.2 then
    raise exception 'TCD álcool: esperado 808.2, obtido %', v_valor;
  end if;

  select fcv into v_valor
  from public.lookup_tcv_alcool(23, 808.2);

  if v_valor is distinct from 0.9967 then
    raise exception 'TCV álcool: esperado 0.9967, obtido %', v_valor;
  end if;

  -- O algoritmo antigo devolvia a linha mais próxima até fora da tabela.
  -- Agora esse cenário deve falhar explicitamente.
  begin
    perform * from public.lookup_tcd_petroleo(10, 785);
  exception when others then
    v_bloqueou := true;
  end;

  if not v_bloqueou then
    raise exception 'TCD petróleo aceitou temperatura fora da grade.';
  end if;
end;
$$;

rollback;
