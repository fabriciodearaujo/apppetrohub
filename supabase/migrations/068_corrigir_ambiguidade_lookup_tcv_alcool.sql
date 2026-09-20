-- A função retorna uma coluna chamada densid_vinte; por isso, referências
-- sem alias dentro do PL/pgSQL ficam ambíguas entre a variável de saída e a
-- coluna física. Qualifica todas as referências com o alias da tabela.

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

  select min(t.temp_obs), max(t.temp_obs)
    into v_temp_min, v_temp_max
  from public.tcv_alcool t;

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

grant execute on function public.lookup_tcv_alcool(numeric, numeric) to authenticated;

comment on function public.lookup_tcv_alcool(numeric, numeric) is
  'TCV de álcool com seleção determinística e referências de coluna qualificadas.';

notify pgrst, 'reload schema';
