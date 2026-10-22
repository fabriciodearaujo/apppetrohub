-- Completa a linha de 29,5 °C da Tabela II da Resolução ANP 894/2022.
-- Fonte (página impressa 346):
-- https://www.gov.br/anp/pt-br/assuntos/qualidade-de-produtos/arquivos/res-894-2022-02.pdf
-- A importação inicial da TCV parou na densidade 878 kg/m³, embora a tabela
-- oficial prossiga na coluna 880 kg/m³. O B100 de 873 kg/m³ a 29,5 °C
-- converte pela TCD para 879,1 kg/m³; a TCV arredonda à coluna par 880.
insert into public.tcv_petroleo (temperatura_obs, densid_vinte, fcv)
values (29.5, 880, 0.9928)
on conflict (temperatura_obs, densid_vinte) do nothing;

do $$
declare
  v_dens20 numeric;
  v_fcv numeric;
  v_coluna numeric;
begin
  select t.densid_vinte into v_dens20
  from public.lookup_tcd_petroleo(29.5, 873) t;

  if v_dens20 is distinct from 879.1 then
    raise exception 'TCD B100: esperado 879.1 kg/m³; obtido %', v_dens20;
  end if;

  select t.fcv, t.densid_vinte into v_fcv, v_coluna
  from public.lookup_tcv_petroleo_detalhe(29.5, v_dens20) t;

  if v_fcv is distinct from 0.9928 or v_coluna is distinct from 880 then
    raise exception 'TCV B100: esperado FCV 0.9928 na coluna 880; obtido % na coluna %',
      v_fcv, v_coluna;
  end if;
end;
$$;
