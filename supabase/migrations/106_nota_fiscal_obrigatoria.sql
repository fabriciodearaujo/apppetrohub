-- Novas compras/vendas exigem NF; registros legados permanecem operáveis.
create or replace function public.exigir_nota_fiscal_movimentacao()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  if new.tipo_op in ('compra', 'venda') then
    if tg_op = 'UPDATE' then
      if new.nota_fiscal is not distinct from old.nota_fiscal
        and new.tipo_op is not distinct from old.tipo_op then
        return new;
      end if;
    end if;
    if new.nota_fiscal is null or new.nota_fiscal !~ '[^[:space:]]' then
      raise exception 'Informe o número da Nota Fiscal para compras e vendas.';
    end if;
    new.nota_fiscal := btrim(new.nota_fiscal);
  end if;
  return new;
end;
$$;

create trigger exigir_nota_fiscal_movimentacao
before insert or update of nota_fiscal, tipo_op on public.movimentacoes
for each row execute function public.exigir_nota_fiscal_movimentacao();

-- Separa a programação por NF/cliente/pagamento antes da rotina existente.
-- Mantém toda a operação numa única transação, sem ordens parcialmente criadas.
do $migration$
declare
  fonte text;
  original text;
begin
  select pg_get_functiondef('public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb)'::regprocedure)
    into original;
  fonte := replace(original,
    'select (c.item->>''aditivado'')::boolean as aditivado,',
    'select (c.item->>''aditivado'')::boolean as aditivado,
      btrim(c.item->>''nota_fiscal'') as nota_fiscal,');
  fonte := replace(fonte,
    'group by (c.item->>''aditivado'')::boolean',
    'group by (c.item->>''aditivado'')::boolean,
      btrim(c.item->>''nota_fiscal''), lower(btrim(c.item->>''cliente'')),
      btrim(c.item->>''forma_pagamento'')');
  fonte := replace(fonte,
    'public.criar_ordens_por_alocacao(p_ordem, v_grupo.itens)',
    'public.criar_ordens_por_alocacao(p_ordem || jsonb_build_object(''nota_fiscal'', v_grupo.nota_fiscal), v_grupo.itens)');
  fonte := replace(fonte,
    '  for v_grupo in',
    '  if exists (select 1 from jsonb_array_elements(p_compartimentos) c(item)
      where coalesce(c.item->>''nota_fiscal'', '''') !~ ''[^[:space:]]'') then
      raise exception ''Informe a Nota Fiscal de cada venda.'';
    end if;
  for v_grupo in');
  if fonte = original or position('as nota_fiscal' in fonte) = 0
    or position('jsonb_build_object(''nota_fiscal'', v_grupo.nota_fiscal)' in fonte) = 0
    or position('Informe a Nota Fiscal de cada venda.' in fonte) = 0 then
    raise exception 'Definição inesperada da programação de vendas; migração interrompida.';
  end if;
  execute fonte;
end;
$migration$;
