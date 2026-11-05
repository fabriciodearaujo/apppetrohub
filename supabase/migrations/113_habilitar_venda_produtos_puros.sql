begin;

-- Habilita a venda direta dos produtos puros ativos já cadastrados.
-- Preserva composições, produtos inativos e a validação por operação.
-- O trigger da migration 046 sincroniza permite_venda/compra/transferencia.
update public.produtos p
set venda_direta = true
where p.ativo
  and not p.venda_direta
  and not exists (
    select 1 from public.produto_composicoes c
    where c.produto_id = p.id and c.ativo
  );

do $$
begin
  if exists (
    select 1 from public.produtos p
    where p.ativo and not p.permite_venda
      and not exists (
        select 1 from public.produto_composicoes c
        where c.produto_id = p.id and c.ativo
      )
  ) then
    raise exception 'Produtos puros ativos continuam sem venda habilitada. Verifique o sincronizador da migration 046.';
  end if;
end $$;

commit;
