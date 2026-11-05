begin;

-- Exceção restrita à criação pela RPC de programação, nunca a compras ou
-- remoção posterior de NF. O contexto é restaurado também em caso de erro.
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
      if tg_op = 'INSERT' and new.tipo_op = 'venda'
        and current_setting('petrohub.programacao_nf_opcional', true) = 'on' then
        new.nota_fiscal := null;
        return new;
      end if;
      raise exception 'Informe o número da Nota Fiscal para compras e vendas.';
    end if;
    new.nota_fiscal := btrim(new.nota_fiscal);
  end if;
  return new;
end;
$$;

do $migration$
declare fonte text;
  antigo text := $old$  if v_tipo = 'venda' then
    if exists ($old$;
  novo text := $new$  if v_tipo = 'venda' then
    if coalesce(current_setting('petrohub.programacao_nf_opcional', true), '') <> 'on' and exists ($new$;
begin
  select pg_get_functiondef('public.criar_ordens_por_alocacao(jsonb,jsonb)'::regprocedure) into fonte;
  if position(antigo in fonte) = 0 then
    raise exception 'Definição inesperada de criar_ordens_por_alocacao.';
  end if;
  execute replace(fonte, antigo, novo);
end;
$migration$;

create or replace function public.programar_vendas_com_frota(p_ordem jsonb, p_compartimentos jsonb, p_frota jsonb)
returns table(ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql security invoker set search_path = pg_catalog, public as $$
declare contexto text := coalesce(current_setting('petrohub.programacao_nf_opcional', true), '');
begin
  if auth.uid() is null or not public.usuario_ativo()
    or not public.pode_escrever_tabela('ordens')
    or not public.pode_escrever_tabela('movimentacoes')
    or not public.pode_escrever_tabela('notas_fiscais') then
    raise exception 'Sem permissão para programar vendas.';
  end if;
  if p_ordem->>'tipo_op' is distinct from 'venda' or p_ordem->>'sentido' is distinct from 'saida' then
    raise exception 'Somente programação de vendas.';
  end if;
  if not exists(select 1 from public.terminais where id=(p_ordem->>'terminal_id')::uuid
    and ativo and public.escopo_terminal(id)) then
    raise exception 'Terminal não autorizado.';
  end if;
  perform set_config('petrohub.programacao_nf_opcional', 'on', true);
  return query select * from public.criar_ordens_e_cadastrar_frota(p_ordem, p_compartimentos, p_frota);
  perform set_config('petrohub.programacao_nf_opcional', contexto, true);
exception when others then
  perform set_config('petrohub.programacao_nf_opcional', contexto, true);
  raise;
end;
$$;
revoke all on function public.programar_vendas_com_frota(jsonb,jsonb,jsonb) from public, anon;
grant execute on function public.programar_vendas_com_frota(jsonb,jsonb,jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
