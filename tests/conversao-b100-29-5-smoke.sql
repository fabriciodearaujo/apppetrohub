-- Execute após as migrations e o seed TCD/TCV. Somente leitura.
begin;

do $$
declare
  v_dens20 numeric;
  v_fcv numeric;
  v_coluna numeric;
begin
  select densid_vinte into v_dens20
  from public.lookup_tcd_petroleo(29.5, 873);

  select fcv, densid_vinte into v_fcv, v_coluna
  from public.lookup_tcv_petroleo_detalhe(29.5, v_dens20);

  if v_dens20 is distinct from 879.1
    or v_fcv is distinct from 0.9928
    or v_coluna is distinct from 880 then
    raise exception 'B100: densidade %, FCV %, coluna %; esperado 879.1, 0.9928, 880',
      v_dens20, v_fcv, v_coluna;
  end if;
end;
$$;

rollback;
