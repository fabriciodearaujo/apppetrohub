-- A densidade calculada pode estar ligeiramente acima/abaixo da última
-- coluna da Tabela II e ainda arredondar para uma coluna existente.
-- Ex.: B100 0,8784 a 20 °C -> coluna 0,878 a 32 °C -> FCV 0,9909.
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
  v_dens_coluna numeric;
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

  -- A Tabela II usa colunas pares a cada 2 kg/m³. Em empate, a coluna
  -- inferior prevalece, como na seleção anterior por distância.
  v_dens_coluna := 2 * ceil((v_dens - 1) / 2);

  select min(densid_vinte), max(densid_vinte)
    into v_dens_min, v_dens_max
  from public.tcv_petroleo
  where temperatura_obs = v_temp and mod(densid_vinte, 2) = 0;

  -- Validar a coluna arredondada, não a densidade intermediária: 878,4
  -- pertence à coluna 878 mesmo que 878 seja o limite superior da grade.
  if v_dens_min is null or v_dens_coluna < v_dens_min or v_dens_coluna > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCV de petróleo na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select * into v_linha
  from public.tcv_petroleo
  where temperatura_obs = v_temp and densid_vinte = v_dens_coluna
  limit 1;

  if v_linha.id is null then
    raise exception 'A TCV de petróleo não possui a coluna necessária para % kg/m³.', v_dens;
  end if;

  return query select v_linha.fcv, 'tabela_arredondada'::text;
end;
$$;
