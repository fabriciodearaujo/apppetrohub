-- Substitui, somente para etanol, a grade TCD/TCV incompleta pelo modelo
-- matemático da ABNT NBR 5992:2016 (Bettin e Spieweck, ITS-90).
--
-- As tabelas importadas permanecem preservadas como histórico. Petróleo,
-- biodiesel e o cálculo operacional homologado do CACL não são alterados.

create or replace function public.densidade_etanol_nbr5992(
  p_fracao_massica numeric,
  p_temperatura numeric
)
returns numeric
language plpgsql
immutable
strict
set search_path = public
as $$
declare
  v_a constant numeric[] := array[
    913.76673, -221.75948, -59.617860, 146.82019,
    -566.51750, 621.18006, 3782.4439, -9745.3133,
    -9573.4653, 32677.808, 8763.7383, -39026.437
  ];
  v_b constant numeric[] := array[
    -0.79437550, -0.0012168407, 0.0000035017833,
    0.00000017709440, -0.0000000034138828,
    -0.000000000099880242
  ];
  v_c1 constant numeric[] := array[
    -0.39158709, 1.1518337, -5.0416999, 13.381608,
    4.5899913, -118.21000, 190.54020, 339.81954,
    -900.32344, -349.32012, 1285.9318
  ];
  v_c2 constant numeric[] := array[
    -0.00012083196, -0.0057466248, 0.12030894,
    -0.23519694, -1.0362738, 2.1804505, 4.2763108,
    -6.8624848, -6.9384031, 7.4460428
  ];
  v_c3 constant numeric[] := array[
    -0.000038683211, -0.00020911429, 0.0026713888,
    0.0041042045, -0.049364385, -0.017952946,
    0.29012506, 0.023001712, -0.54150139
  ];
  v_c4 constant numeric[] := array[
    -0.00000056024906, -0.0000012649169,
    0.0000034863950, -0.0000015168726
  ];
  v_c5 constant numeric[] := array[
    -0.000000014441741, 0.000000013470542
  ];
  v_x numeric := p_fracao_massica - 0.5;
  v_y numeric := p_temperatura - 20;
  v_resultado numeric := 0;
  v_i integer;
begin
  if p_fracao_massica < 0 or p_fracao_massica > 1 then
    raise exception 'A fração mássica do etanol deve estar entre 0 e 1.';
  end if;
  if p_temperatura < -20 or p_temperatura > 50 then
    raise exception 'Temperatura % °C fora do modelo da ABNT NBR 5992:2016 (-20 a 50 °C).',
      p_temperatura;
  end if;

  for v_i in 1..array_length(v_a, 1) loop
    v_resultado := v_resultado + v_a[v_i] * power(v_x, v_i - 1);
  end loop;
  for v_i in 1..array_length(v_b, 1) loop
    v_resultado := v_resultado + v_b[v_i] * power(v_y, v_i);
  end loop;
  for v_i in 1..array_length(v_c1, 1) loop
    v_resultado := v_resultado + v_c1[v_i] * power(v_x, v_i) * v_y;
  end loop;
  for v_i in 1..array_length(v_c2, 1) loop
    v_resultado := v_resultado + v_c2[v_i] * power(v_x, v_i) * power(v_y, 2);
  end loop;
  for v_i in 1..array_length(v_c3, 1) loop
    v_resultado := v_resultado + v_c3[v_i] * power(v_x, v_i) * power(v_y, 3);
  end loop;
  for v_i in 1..array_length(v_c4, 1) loop
    v_resultado := v_resultado + v_c4[v_i] * power(v_x, v_i) * power(v_y, 4);
  end loop;
  for v_i in 1..array_length(v_c5, 1) loop
    v_resultado := v_resultado + v_c5[v_i] * power(v_x, v_i) * power(v_y, 5);
  end loop;

  return v_resultado;
end;
$$;

create or replace function public.resolver_fracao_etanol_nbr5992(
  p_temperatura numeric,
  p_densidade numeric
)
returns numeric
language plpgsql
immutable
strict
set search_path = public
as $$
declare
  v_densidade numeric := case
    when p_densidade < 10 then p_densidade * 1000
    else p_densidade
  end;
  -- A faixa cobre etanol combustível e mantém margem para amostras fora
  -- de especificação, sem introduzir uma segunda regra de cálculo.
  v_inferior numeric := 0.66;
  v_superior numeric := 1;
  v_meio numeric;
  v_dens_inferior numeric;
  v_dens_superior numeric;
  v_i integer;
begin
  if p_temperatura < -20 or p_temperatura > 50 then
    raise exception 'Temperatura % °C fora do modelo da ABNT NBR 5992:2016 (-20 a 50 °C).',
      p_temperatura;
  end if;
  if v_densidade <= 0 then
    raise exception 'Informe uma densidade observada válida para o etanol.';
  end if;

  v_dens_inferior := public.densidade_etanol_nbr5992(v_inferior, p_temperatura);
  v_dens_superior := public.densidade_etanol_nbr5992(v_superior, p_temperatura);

  if v_densidade > v_dens_inferior or v_densidade < v_dens_superior then
    raise exception
      'Densidade % kg/m³ fora da faixa calculável para etanol na temperatura % °C (% a % kg/m³).',
      v_densidade, p_temperatura,
      round(v_dens_superior, 1), round(v_dens_inferior, 1);
  end if;

  -- Na faixa de etanol combustível a massa específica diminui com o teor.
  -- O método da bisseção evita aproximação por uma grade truncada.
  for v_i in 1..80 loop
    v_meio := (v_inferior + v_superior) / 2;
    if public.densidade_etanol_nbr5992(v_meio, p_temperatura) > v_densidade then
      v_inferior := v_meio;
    else
      v_superior := v_meio;
    end if;
  end loop;

  return (v_inferior + v_superior) / 2;
end;
$$;

create or replace function public.calcular_correcao_alcool_nbr5992(
  p_temp_amostra numeric,
  p_dens numeric,
  p_temp_ct numeric
)
returns table (
  densid_vinte numeric,
  densid_ct numeric,
  fcv numeric,
  grau_alcool_inpm numeric,
  grau_alcool_gl numeric,
  fonte text
)
language plpgsql
immutable
security invoker
set search_path = public
as $$
declare
  v_fracao numeric;
  v_dens_vinte numeric;
  v_dens_ct numeric;
begin
  if p_temp_amostra is null or p_dens is null or p_temp_ct is null then
    raise exception 'Informe temperatura da amostra, densidade observada e temperatura do CT para o etanol.';
  end if;

  v_fracao := public.resolver_fracao_etanol_nbr5992(p_temp_amostra, p_dens);
  v_dens_vinte := public.densidade_etanol_nbr5992(v_fracao, 20);
  v_dens_ct := public.densidade_etanol_nbr5992(v_fracao, p_temp_ct);

  return query select
    round(v_dens_vinte, 1),
    round(v_dens_ct, 1),
    round(v_dens_ct / v_dens_vinte, 4),
    round(v_fracao * 100, 1),
    round((v_fracao * v_dens_vinte / 789.23) * 100, 1),
    'ABNT NBR 5992:2016 - Bettin e Spieweck'::text;
end;
$$;

-- Mantém as assinaturas antigas para todos os gatilhos e consumidores já
-- existentes. Ambos passam a usar a mesma fonte normativa contínua.
create or replace function public.lookup_tcd_alcool(
  p_temp numeric,
  p_dens numeric
)
returns table (densid_vinte numeric, fonte text)
language sql
immutable
security invoker
set search_path = public
as $$
  with fracao as (
    select public.resolver_fracao_etanol_nbr5992(p_temp, p_dens) as valor
  )
  select
    round(public.densidade_etanol_nbr5992(fracao.valor, 20), 1),
    'ABNT NBR 5992:2016 - Bettin e Spieweck'::text
  from fracao;
$$;

create or replace function public.lookup_tcv_alcool(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, densid_vinte numeric, grau_alcol_gl numeric, fonte text)
language sql
immutable
security invoker
set search_path = public
as $$
  with fracao as (
    select public.resolver_fracao_etanol_nbr5992(20, p_dens20) as valor
  ), calculo as (
    select
      fracao.valor,
      public.densidade_etanol_nbr5992(fracao.valor, 20) as dens_vinte,
      public.densidade_etanol_nbr5992(fracao.valor, p_temp) as dens_temp
    from fracao
  )
  select
    round(calculo.dens_temp / calculo.dens_vinte, 4),
    round(calculo.dens_vinte, 1),
    round((calculo.valor * calculo.dens_vinte / 789.23) * 100, 1),
    'ABNT NBR 5992:2016 - Bettin e Spieweck'::text
  from calculo;
$$;

revoke all on function public.densidade_etanol_nbr5992(numeric, numeric) from public;
revoke all on function public.resolver_fracao_etanol_nbr5992(numeric, numeric) from public;
revoke all on function public.calcular_correcao_alcool_nbr5992(numeric, numeric, numeric) from public;
grant execute on function public.densidade_etanol_nbr5992(numeric, numeric) to authenticated;
grant execute on function public.resolver_fracao_etanol_nbr5992(numeric, numeric) to authenticated;
grant execute on function public.calcular_correcao_alcool_nbr5992(numeric, numeric, numeric) to authenticated;
grant execute on function public.lookup_tcd_alcool(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcv_alcool(numeric, numeric) to authenticated;

comment on function public.calcular_correcao_alcool_nbr5992(numeric, numeric, numeric) is
  'Fonte única de correção de etanol do Laboratório e da Calculadora, conforme ABNT NBR 5992:2016.';

notify pgrst, 'reload schema';
