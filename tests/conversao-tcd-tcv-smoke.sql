-- Execute após migrations + seed. O teste é somente leitura e não persiste dados.
begin;

do $$
declare
  v_valor numeric;
  v_densidade_tcv numeric;
  v_fcv_legado numeric;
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

  -- Calculadora de Correção: a consulta detalhada devolve a coluna usada,
  -- mas o lookup do Laboratório continua retornando o mesmo FCV.
  select densid_vinte into v_valor
  from public.lookup_tcd_petroleo(29.5, 713);
  if v_valor is distinct from 720.9 then
    raise exception 'TCD gasolina: esperado 720.9, obtido %', v_valor;
  end if;

  select d.fcv, d.densid_vinte into v_valor, v_densidade_tcv
  from public.lookup_tcv_petroleo_detalhe(33, 720.9) d;
  select fcv into v_fcv_legado
  from public.lookup_tcv_petroleo(33, 720.9);
  if v_valor is distinct from 0.9847 or v_densidade_tcv is distinct from 720
    or v_fcv_legado is distinct from v_valor then
    raise exception 'TCV gasolina: FCV %, coluna %, FCV laboratório %',
      v_valor, v_densidade_tcv, v_fcv_legado;
  end if;
  if round(62350 * v_valor, 3) is distinct from 61396.045 then
    raise exception 'Volume a 20 °C da calculadora não confere.';
  end if;

  -- Empate entre colunas pares: 837 kg/m³ fica exatamente entre 836 e 838.
  -- A regra tabular leva o empate para a coluna superior, retornando 0,9861.
  select d.fcv, d.densid_vinte into v_valor, v_densidade_tcv
  from public.lookup_tcv_petroleo_detalhe(37, 837) d;
  if v_valor is distinct from 0.9861 or v_densidade_tcv is distinct from 838 then
    raise exception 'TCV S-10/desempate: FCV %, coluna %',
      v_valor, v_densidade_tcv;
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

  -- Caso operacional de etanol conferido pelo modelo da ABNT NBR 5992:2016.
  select densid_vinte into v_valor
  from public.lookup_tcd_alcool(22.5, 806);

  if v_valor is distinct from 808.2 then
    raise exception 'TCD álcool: esperado 808.2, obtido %', v_valor;
  end if;

  select fcv into v_valor
  from public.lookup_tcv_alcool(23, 808.2);

  if v_valor is distinct from 0.9968 then
    raise exception 'TCV álcool: esperado 0.9968, obtido %', v_valor;
  end if;

  -- Caso que a grade importada recusava em 35,5 °C por terminar em
  -- 776 kg/m³. O modelo contínuo deve aceitar e calcular sem extrapolação.
  select c.densid_vinte, c.fcv into v_densidade_tcv, v_valor
  from public.calcular_correcao_alcool_nbr5992(35.3, 798, 37) c;
  if v_densidade_tcv is distinct from 811.4 or v_valor is distinct from 0.9816 then
    raise exception 'NBR 5992/etanol hidratado: densidade %, FCV %',
      v_densidade_tcv, v_valor;
  end if;

  -- O algoritmo antigo devolvia a linha mais próxima até fora da tabela.
  -- Agora esse cenário deve falhar explicitamente.
  v_bloqueou := false;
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
