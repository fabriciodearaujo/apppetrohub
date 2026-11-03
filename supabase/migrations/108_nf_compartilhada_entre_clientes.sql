-- Permite repetir a referência de NF em ordens de clientes distintos.
-- Não altera agrupamentos, volumes, permissões nem a obrigatoriedade da NF.
do $migration$
declare
  original text;
  fonte text;
begin
  select pg_get_functiondef('public.criar_ordens_por_alocacao(jsonb,jsonb)'::regprocedure)
    into original;
  fonte := replace(original,
    'and (v_nota_fiscal is not null or v_valor_unit is not null or v_valor_nf is not null) then',
    'and (v_valor_unit is not null or v_valor_nf is not null) then');
  fonte := replace(fonte,
    'Para clientes ou pagamentos diferentes, informe a nota fiscal separadamente em cada ordem.',
    'Para clientes ou pagamentos diferentes, informe os valores financeiros separadamente em cada ordem.');
  if fonte = original or position('and (v_nota_fiscal is not null or' in fonte) > 0
    or position('Para clientes ou pagamentos diferentes, informe os valores financeiros separadamente em cada ordem.' in fonte) = 0 then
    raise exception 'Definição inesperada de criar_ordens_por_alocacao; migração interrompida.';
  end if;
  execute fonte;
end;
$migration$;
