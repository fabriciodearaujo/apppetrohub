-- Dias sem operação não exigem medições fictícias. A validação ocorre
-- dentro da emissão, após os bloqueios de tanque e de ordem cronológica.
do $migration$
declare
  v_definition text;
  v_old text := 'if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1 and not public.cacl_tem_excecao_continuidade(p_cacl_id, v_ultima_data, v_cacl.data) then';
  v_new text := $condition$if v_ultima_data is not null and v_ultima_data <> v_cacl.data - 1
    and not public.cacl_tem_excecao_continuidade(p_cacl_id, v_ultima_data, v_cacl.data)
    and not exists (
      select 1 from public.cacl anterior
      where anterior.tanque_id = v_cacl.tanque_id
        and anterior.terminal_id = v_cacl.terminal_id
        and anterior.produto_id = v_cacl.produto_id
        and anterior.data = v_ultima_data and anterior.status = 'emitido'
        and anterior.horario_final is not null
        and anterior.volume_ambiente_final is not null
        and anterior.volume_20_final is not null
        and not exists (
          select 1 from public.movimentacoes_tanque mt
          where mt.tanque_id = v_cacl.tanque_id
            and mt.cacl_id is null
            and mt.data_mov > ((anterior.data + anterior.horario_final) at time zone 'America/Sao_Paulo')
            and mt.data_mov <= ((v_cacl.data + v_cacl.horario_inicial) at time zone 'America/Sao_Paulo')
        )
    ) then$condition$;
begin
  select pg_get_functiondef('public.emitir_cacl_reconciliado_impl(uuid)'::regprocedure) into v_definition;
  if position(v_new in v_definition) > 0 then return; end if;
  if length(v_definition) - length(replace(v_definition, v_old, '')) <> length(v_old) then
    raise exception 'Implementação do CACL inesperada; migração não aplicada.';
  end if;
  execute replace(v_definition, v_old, v_new);
end;
$migration$;
