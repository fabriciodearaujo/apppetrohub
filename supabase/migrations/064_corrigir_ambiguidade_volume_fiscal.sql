-- Qualifica as colunas da nota fiscal que têm o mesmo nome dos parâmetros de
-- saída da função. A lógica permanece idêntica à migration 063.
do $migration$
declare
  v_definicao text;
  v_corrigida text;
begin
  select pg_get_functiondef(
    'public.criar_ordens_por_alocacao(jsonb,jsonb)'::regprocedure
  ) into v_definicao;

  if position('where ordem_id = v_criada.ordem_id' in v_definicao) = 0
    or position('and produto_id is not distinct from v_criada.produto_id' in v_definicao) = 0 then
    raise exception 'Não foi possível localizar o trecho que atualiza a nota fiscal.';
  end if;

  v_corrigida := replace(
    v_definicao,
    'where ordem_id = v_criada.ordem_id',
    'where notas_fiscais.ordem_id = v_criada.ordem_id'
  );
  v_corrigida := replace(
    v_corrigida,
    'and produto_id is not distinct from v_criada.produto_id',
    'and notas_fiscais.produto_id is not distinct from v_criada.produto_id'
  );

  execute v_corrigida;
end;
$migration$;
