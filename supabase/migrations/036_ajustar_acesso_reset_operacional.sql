-- A permissão EXECUTE exclusiva de service_role é a barreira de acesso.
-- Chaves secretas modernas não preenchem request.jwt.claim.role como as chaves JWT legadas.

create or replace function public.resetar_dados_operacionais()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ordens bigint;
  v_movimentacoes bigint;
  v_movimentacoes_tanque bigint;
  v_tanques bigint;
  v_certificados bigint;
  v_medicoes_laboratorio bigint;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_reset_operacional'));

  select count(*) into v_ordens from public.ordens;
  select count(*) into v_movimentacoes from public.movimentacoes;
  select count(*) into v_movimentacoes_tanque from public.movimentacoes_tanque;
  select count(*) into v_tanques from public.tanques;
  select count(*) into v_certificados from public.ordens_analises;
  select count(*) into v_medicoes_laboratorio from public.temp_e_dens;

  truncate table
    public.notas_fiscais,
    public.movimentacoes_tanque,
    public.ordens_analises,
    public.temp_e_dens,
    public.medicoes,
    public.bombeios,
    public.cacl,
    public.movimentacoes,
    public.ordens,
    public.tanques
  restart identity;

  alter sequence if exists public.ordens_n_controle_seq restart with 1;
  alter sequence if exists public.ordens_analises_n_controle_seq restart with 1;
  alter sequence if exists public.cacl_n_controle_seq restart with 1;
  alter sequence if exists public.bombeios_n_controle_seq restart with 1;
  alter sequence if exists public.medicoes_n_controle_seq restart with 1;

  return jsonb_build_object(
    'ordens', v_ordens,
    'movimentacoes', v_movimentacoes,
    'movimentacoes_tanque', v_movimentacoes_tanque,
    'tanques', v_tanques,
    'certificados', v_certificados,
    'medicoes_laboratorio', v_medicoes_laboratorio
  );
end;
$$;

revoke all on function public.resetar_dados_operacionais() from public;
revoke all on function public.resetar_dados_operacionais() from anon;
revoke all on function public.resetar_dados_operacionais() from authenticated;
grant execute on function public.resetar_dados_operacionais() to service_role;
