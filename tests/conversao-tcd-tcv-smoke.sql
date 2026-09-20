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
