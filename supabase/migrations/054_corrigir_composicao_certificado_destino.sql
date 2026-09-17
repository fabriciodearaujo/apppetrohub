-- Em análises de destino a consulta de composição não é executada. O uso de
-- FOUND reaproveitava o resultado da consulta anterior e fazia qualquer
-- entrada parecer um produto composto. Verifica explicitamente se uma
-- composição foi carregada.

do $migration$
declare
  v_definicao text;
  v_trecho_antigo text := E'  if found then\n    if jsonb_array_length(new.componentes_estoque) < 2 then';
  v_trecho_novo text := E'  if v_composicao.id is not null then\n    if jsonb_array_length(new.componentes_estoque) < 2 then';
begin
  select pg_get_functiondef(
    'public.validar_integridade_certificado_estoque()'::regprocedure
  ) into v_definicao;

  if position(v_trecho_antigo in v_definicao) = 0 then
    raise exception 'Não foi possível localizar a validação antiga de composição do certificado.';
  end if;

  execute replace(v_definicao, v_trecho_antigo, v_trecho_novo);
end;
$migration$;

comment on function public.validar_integridade_certificado_estoque() is
  'Valida tanque simples ou componentes somente quando existe composição vigente na análise de origem.';

notify pgrst, 'reload schema';
