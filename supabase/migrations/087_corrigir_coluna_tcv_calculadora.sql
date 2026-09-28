-- A coluna retornada pela função também se chama densid_vinte.
-- Qualificar as referências à tabela evita a ambiguidade do PL/pgSQL.
create or replace function public.lookup_tcv_petroleo_detalhe(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, densid_vinte numeric, fonte text)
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

  select min(t.temperatura_obs), max(t.temperatura_obs)
    into v_temp_min, v_temp_max
  from public.tcv_petroleo t;

  if v_temp_min is null then
    raise exception 'A TCV de petróleo não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCV de petróleo (% a % °C).', p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;
  v_dens_coluna := 2 * ceil((v_dens - 1) / 2);

  select min(t.densid_vinte), max(t.densid_vinte)
    into v_dens_min, v_dens_max
  from public.tcv_petroleo t
  where t.temperatura_obs = v_temp and mod(t.densid_vinte, 2) = 0;

  if v_dens_min is null or v_dens_coluna < v_dens_min or v_dens_coluna > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCV de petróleo na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select t.* into v_linha
  from public.tcv_petroleo t
  where t.temperatura_obs = v_temp and t.densid_vinte = v_dens_coluna
  limit 1;

  if v_linha.id is null then
    raise exception 'A TCV de petróleo não possui a coluna necessária para % kg/m³.', v_dens;
  end if;

  return query select v_linha.fcv, v_linha.densid_vinte, 'tabela_arredondada'::text;
end;
$$;
