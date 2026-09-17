-- A operação permitida é consequência da composição, não uma escolha manual:
-- puro/físico = compra + transferência; composto/comercial = venda.

alter table public.produtos
  alter column permite_compra set default true,
  alter column permite_venda set default false,
  alter column permite_transferencia set default true;

create or replace function public.sincronizar_classificacao_produto(p_produto_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_composto boolean;
begin
  select exists (
    select 1
    from public.produto_composicoes
    where produto_id = p_produto_id
      and ativo
  ) into v_composto;

  update public.produtos
  set permite_compra = not v_composto,
      permite_venda = v_composto,
      permite_transferencia = not v_composto
  where id = p_produto_id;
end;
$$;

revoke all on function public.sincronizar_classificacao_produto(uuid) from public;

create or replace function public.sincronizar_classificacao_produto_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    perform public.sincronizar_classificacao_produto(old.produto_id);
    return old;
  end if;

  perform public.sincronizar_classificacao_produto(new.produto_id);

  if tg_op = 'UPDATE' and old.produto_id is distinct from new.produto_id then
    perform public.sincronizar_classificacao_produto(old.produto_id);
  end if;

  return new;
end;
$$;

revoke all on function public.sincronizar_classificacao_produto_trigger() from public;

drop trigger if exists produto_composicoes_sincronizar_classificacao_insert_delete
  on public.produto_composicoes;
create trigger produto_composicoes_sincronizar_classificacao_insert_delete
after insert or delete on public.produto_composicoes
for each row execute function public.sincronizar_classificacao_produto_trigger();

drop trigger if exists produto_composicoes_sincronizar_classificacao_update
  on public.produto_composicoes;
create trigger produto_composicoes_sincronizar_classificacao_update
after update of produto_id, ativo on public.produto_composicoes
for each row execute function public.sincronizar_classificacao_produto_trigger();

-- Corrige imediatamente os registros existentes que a migração anterior deixou
-- habilitados nas três operações.
update public.produtos p
set permite_compra = not exists (
      select 1 from public.produto_composicoes c
      where c.produto_id = p.id and c.ativo
    ),
    permite_venda = exists (
      select 1 from public.produto_composicoes c
      where c.produto_id = p.id and c.ativo
    ),
    permite_transferencia = not exists (
      select 1 from public.produto_composicoes c
      where c.produto_id = p.id and c.ativo
    );

