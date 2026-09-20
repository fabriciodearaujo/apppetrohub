-- Corrige a seleção das tabelas TCD/TCV sem recalcular lançamentos antigos.
--
-- Regras aplicadas:
--   * temperatura observada é levada deterministicamente à grade de 0,5 °C;
--   * TCD interpola a densidade dentro de duas colunas contíguas da tabela;
--   * TCV de petróleo aproxima a densidade para a coluna par da Tabela II;
--   * TCV de álcool usa a coluna de densidade a 20 °C mais próxima;
--   * valores fora da grade ou em lacunas não recebem aproximação silenciosa.

-- O importador antigo transformava células vazias em Number(null) = 0. Esses
-- registros não pertencem à grade carregada (18 a 38 °C) e nunca devem ser
-- usados como referência. A remoção afeta somente a tabela de consulta.
delete from public.tcd_petroleo
where temperatura_obs = 0;

create or replace function public.lookup_tcd_petroleo(
  p_temp numeric,
  p_dens numeric
)
returns table (densid_vinte numeric, fonte text)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_temp numeric;
  v_dens numeric;
  v_temp_min numeric;
  v_temp_max numeric;
  v_dens_min numeric;
  v_dens_max numeric;
  v_inferior public.tcd_petroleo%rowtype;
  v_superior public.tcd_petroleo%rowtype;
  v_resultado numeric;
begin
  if p_temp is null or p_dens is null or p_dens <= 0 then
    raise exception 'Informe temperatura e densidade observada válidas para a TCD de petróleo.';
  end if;

  v_dens := case when p_dens < 10 then p_dens * 1000 else p_dens end;

  select min(temperatura_obs), max(temperatura_obs)
    into v_temp_min, v_temp_max
  from public.tcd_petroleo
  where temperatura_obs >= 18;

  if v_temp_min is null then
    raise exception 'A TCD de petróleo não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCD de petróleo (% a % °C).', p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;

  select min(densid_obs), max(densid_obs)
    into v_dens_min, v_dens_max
  from public.tcd_petroleo
  where temperatura_obs = v_temp;

  if v_dens_min is null or v_dens < v_dens_min or v_dens > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCD de petróleo na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select * into v_inferior
  from public.tcd_petroleo
  where temperatura_obs = v_temp and densid_obs <= v_dens
  order by densid_obs desc
  limit 1;

  if v_inferior.densid_obs = v_dens then
    return query select v_inferior.densid_vinte,
      case when v_temp = p_temp then 'tabela_exata'::text else 'tabela_temperatura_arredondada'::text end;
    return;
  end if;

  select * into v_superior
  from public.tcd_petroleo
  where temperatura_obs = v_temp and densid_obs > v_dens
  order by densid_obs
  limit 1;

  if v_superior.id is null or v_superior.densid_obs - v_inferior.densid_obs > 1 then
    raise exception 'A densidade % kg/m³ está em uma lacuna não coberta pela TCD de petróleo.', v_dens;
  end if;

  v_resultado := v_inferior.densid_vinte
    + (v_dens - v_inferior.densid_obs)
      * (v_superior.densid_vinte - v_inferior.densid_vinte)
      / (v_superior.densid_obs - v_inferior.densid_obs);

  return query select round(v_resultado, 1), 'tabela_interpolada'::text;
end;
$$;

create or replace function public.lookup_tcd_alcool(
  p_temp numeric,
  p_dens numeric
)
returns table (densid_vinte numeric, fonte text)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_temp numeric;
  v_dens numeric;
  v_temp_min numeric;
  v_temp_max numeric;
  v_dens_min numeric;
  v_dens_max numeric;
  v_inferior public.tcd_alcool%rowtype;
  v_superior public.tcd_alcool%rowtype;
  v_resultado numeric;
begin
  if p_temp is null or p_dens is null or p_dens <= 0 then
    raise exception 'Informe temperatura e densidade observada válidas para a TCD de álcool.';
  end if;

  v_dens := case when p_dens < 10 then p_dens * 1000 else p_dens end;

  select min(temperatura_obs), max(temperatura_obs)
    into v_temp_min, v_temp_max
  from public.tcd_alcool;

  if v_temp_min is null then
    raise exception 'A TCD de álcool não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCD de álcool (% a % °C).', p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;

  select min(densid_obs), max(densid_obs)
    into v_dens_min, v_dens_max
  from public.tcd_alcool
  where temperatura_obs = v_temp;

  if v_dens_min is null or v_dens < v_dens_min or v_dens > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCD de álcool na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select * into v_inferior
  from public.tcd_alcool
  where temperatura_obs = v_temp and densid_obs <= v_dens
  order by densid_obs desc
  limit 1;

  if v_inferior.densid_obs = v_dens then
    return query select v_inferior.densid_vinte,
      case when v_temp = p_temp then 'tabela_exata'::text else 'tabela_temperatura_arredondada'::text end;
    return;
  end if;

  select * into v_superior
  from public.tcd_alcool
  where temperatura_obs = v_temp and densid_obs > v_dens
  order by densid_obs
  limit 1;

  if v_superior.id is null or v_superior.densid_obs - v_inferior.densid_obs > 1 then
    raise exception 'A densidade % kg/m³ está em uma lacuna não coberta pela TCD de álcool.', v_dens;
  end if;

  v_resultado := v_inferior.densid_vinte
    + (v_dens - v_inferior.densid_obs)
      * (v_superior.densid_vinte - v_inferior.densid_vinte)
      / (v_superior.densid_obs - v_inferior.densid_obs);

  return query select round(v_resultado, 1), 'tabela_interpolada'::text;
end;
$$;

create or replace function public.lookup_tcv_petroleo(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, fonte text)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_temp numeric;
  v_dens numeric;
  v_temp_min numeric;
  v_temp_max numeric;
  v_dens_min numeric;
  v_dens_max numeric;
  v_linha public.tcv_petroleo%rowtype;
begin
  if p_temp is null or p_dens20 is null or p_dens20 <= 0 then
    raise exception 'Informe temperatura e densidade a 20 °C válidas para a TCV de petróleo.';
  end if;

  v_dens := case when p_dens20 < 10 then p_dens20 * 1000 else p_dens20 end;

  select min(temperatura_obs), max(temperatura_obs)
    into v_temp_min, v_temp_max
  from public.tcv_petroleo;

  if v_temp_min is null then
    raise exception 'A TCV de petróleo não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCV de petróleo (% a % °C).', p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;

  select min(densid_vinte), max(densid_vinte)
    into v_dens_min, v_dens_max
  from public.tcv_petroleo
  where temperatura_obs = v_temp and mod(densid_vinte, 2) = 0;

  if v_dens_min is null or v_dens < v_dens_min or v_dens > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCV de petróleo na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  -- A Tabela II trabalha com colunas pares (0,002 kg/dm³). Em empate,
  -- escolhe-se deterministicamente a coluna inferior.
  select * into v_linha
  from public.tcv_petroleo
  where temperatura_obs = v_temp and mod(densid_vinte, 2) = 0
  order by abs(densid_vinte - v_dens), densid_vinte
  limit 1;

  if v_linha.id is null then
    raise exception 'A TCV de petróleo não possui a coluna necessária para % kg/m³.', v_dens;
  end if;

  return query select v_linha.fcv, 'tabela_arredondada'::text;
end;
$$;

create or replace function public.lookup_tcv_alcool(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, densid_vinte numeric, grau_alcol_gl numeric, fonte text)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_temp numeric;
  v_dens numeric;
  v_temp_min numeric;
  v_temp_max numeric;
  v_dens_min numeric;
  v_dens_max numeric;
  v_linha public.tcv_alcool%rowtype;
begin
  if p_temp is null or p_dens20 is null or p_dens20 <= 0 then
    raise exception 'Informe temperatura e densidade a 20 °C válidas para a TCV de álcool.';
  end if;

  v_dens := case when p_dens20 < 10 then p_dens20 * 1000 else p_dens20 end;

  select min(temp_obs), max(temp_obs)
    into v_temp_min, v_temp_max
  from public.tcv_alcool;

  if v_temp_min is null then
    raise exception 'A TCV de álcool não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCV de álcool (% a % °C).', p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;

  select min(t.densid_vinte), max(t.densid_vinte)
    into v_dens_min, v_dens_max
  from public.tcv_alcool t
  where t.temp_obs = v_temp;

  if v_dens_min is null or v_dens < v_dens_min or v_dens > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCV de álcool na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select * into v_linha
  from public.tcv_alcool t
  where t.temp_obs = v_temp
  order by abs(t.densid_vinte - v_dens), t.densid_vinte
  limit 1;

  if v_linha.id is null then
    raise exception 'A TCV de álcool não possui a coluna necessária para % kg/m³.', v_dens;
  end if;

  return query select v_linha.fcv, v_linha.densid_vinte,
    v_linha.grau_alcol_gl, 'tabela_arredondada'::text;
end;
$$;

grant execute on function public.lookup_tcd_petroleo(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcd_alcool(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcv_petroleo(numeric, numeric) to authenticated;
grant execute on function public.lookup_tcv_alcool(numeric, numeric) to authenticated;

comment on function public.lookup_tcd_petroleo(numeric, numeric) is
  'TCD de petróleo com grade de 0,5 °C, interpolação da densidade e bloqueio fora da tabela.';
comment on function public.lookup_tcd_alcool(numeric, numeric) is
  'TCD de álcool com grade de 0,5 °C, interpolação da densidade e bloqueio de lacunas.';
comment on function public.lookup_tcv_petroleo(numeric, numeric) is
  'TCV de petróleo com arredondamento determinístico para as colunas pares da Tabela II.';
comment on function public.lookup_tcv_alcool(numeric, numeric) is
  'TCV de álcool com seleção determinística da temperatura e coluna de densidade.';

notify pgrst, 'reload schema';
