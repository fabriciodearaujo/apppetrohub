begin;

-- Ausência de configuração mantém as regras globais existentes.
create table public.terminal_catalogos_comerciais (
  terminal_id uuid primary key references public.terminais(id)
);
create table public.terminal_produtos_comerciais (
  terminal_id uuid not null references public.terminal_catalogos_comerciais(terminal_id),
  produto_id uuid not null references public.produtos(id),
  permite_compra boolean not null default false,
  permite_venda boolean not null default false,
  primary key(terminal_id,produto_id)
);
alter table public.terminal_catalogos_comerciais enable row level security;
alter table public.terminal_produtos_comerciais enable row level security;
revoke all on public.terminal_catalogos_comerciais,public.terminal_produtos_comerciais from anon,authenticated;
grant select on public.terminal_catalogos_comerciais,public.terminal_produtos_comerciais to authenticated;
create policy catalogos_comerciais_ler on public.terminal_catalogos_comerciais for select to authenticated
using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy produtos_comerciais_ler on public.terminal_produtos_comerciais for select to authenticated
using(public.usuario_ativo() and public.escopo_terminal(terminal_id));

create function public.produto_permitido_terminal(p_produto_id uuid,p_terminal_id uuid,p_tipo text)
returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
  select coalesce((select p.ativo and case
    when p_tipo in ('compra','venda') and exists(select 1 from public.terminal_catalogos_comerciais t where t.terminal_id=p_terminal_id)
    then coalesce((select case when p_tipo='compra' then r.permite_compra else r.permite_venda end
      from public.terminal_produtos_comerciais r where r.terminal_id=p_terminal_id and r.produto_id=p.id),false)
    when p_tipo='compra' then p.permite_compra
    when p_tipo='venda' then p.permite_venda
    when p_tipo='transf' then p.permite_transferencia
    else false end from public.produtos p where p.id=p_produto_id),false);
$$;
revoke all on function public.produto_permitido_terminal(uuid,uuid,text) from public,anon,authenticated;

create function public.listar_produtos_operacao(p_terminal_id uuid,p_tipo text)
returns setof public.produtos language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin
  if auth.uid() is null or not public.usuario_ativo() or p_terminal_id is null or not public.escopo_terminal(p_terminal_id)
    or not exists(select 1 from public.terminais where id=p_terminal_id and ativo) then
    raise exception 'Terminal não autorizado ou inativo.';
  end if;
  if p_tipo is null or p_tipo not in ('compra','venda','transf') then raise exception 'Operação inválida.'; end if;
  return query select p.* from public.produtos p where public.produto_permitido_terminal(p.id,p_terminal_id,p_tipo) order by p.nome;
end $$;
revoke all on function public.listar_produtos_operacao(uuid,text) from public,anon;
grant execute on function public.listar_produtos_operacao(uuid,text) to authenticated;

create or replace function public.validar_produto_por_operacao() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare terminal uuid;
begin
  if tg_op='UPDATE' then
    if (new.produto_id,new.tipo_op,new.terminal_orig_id,new.terminal_dest_id,new.ordem_id)
      is not distinct from (old.produto_id,old.tipo_op,old.terminal_orig_id,old.terminal_dest_id,old.ordem_id) then return new; end if;
  end if;
  if new.produto_id is null or new.tipo_op not in ('compra','venda','transf') then return new; end if;
  terminal:=case when new.tipo_op='compra' then new.terminal_dest_id else new.terminal_orig_id end;
  if terminal is null and new.ordem_id is not null then
    select coalesce(case when new.tipo_op='compra' then o.terminal_id_dest else o.terminal_id_orig end,o.terminal_id)
    into terminal from public.ordens o where o.id=new.ordem_id;
  end if;
  if not public.produto_permitido_terminal(new.produto_id,terminal,new.tipo_op) then
    raise exception 'Produto não disponível para % neste terminal.',new.tipo_op;
  end if;
  return new;
end $$;
revoke all on function public.validar_produto_por_operacao() from public;
drop trigger movimentacoes_validar_produto_operacao on public.movimentacoes;
create trigger movimentacoes_validar_produto_operacao
before insert or update of tipo_op,produto_id,terminal_orig_id,terminal_dest_id,ordem_id on public.movimentacoes
for each row execute function public.validar_produto_por_operacao();

create function public.validar_catalogo_pedido() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare item jsonb;
begin
  -- Histórico existente não é reescrito; mudanças de estado/observação continuam possíveis.
  if tg_op='UPDATE' then
    if (new.itens,new.terminal_id) is not distinct from (old.itens,old.terminal_id) then return new; end if;
  end if;
  for item in select value from jsonb_array_elements(new.itens) loop
    if not public.produto_permitido_terminal((item->>'produto_id')::uuid,new.terminal_id,'venda') then
      raise exception 'Produto do pedido não disponível para venda neste terminal.';
    end if;
  end loop;
  return new;
end $$;
revoke all on function public.validar_catalogo_pedido() from public;
create trigger pedidos_validar_catalogo before insert or update of itens,terminal_id on public.pedidos_venda
for each row execute function public.validar_catalogo_pedido();

-- Configuração solicitada exclusivamente para Teixeira de Freitas.
do $$
declare tid uuid:='54f7f5f0-f19e-4cfd-b40e-202dda3cd14c'; total integer;
begin
  if not exists(select 1 from public.terminais where id=tid and lower(nome) like '%teixeira%') then
    raise exception 'Terminal Teixeira de Freitas não encontrado. Confirme o cadastro antes de aplicar.';
  end if;
  insert into public.terminal_catalogos_comerciais values(tid);
  insert into public.terminal_produtos_comerciais(terminal_id,produto_id,permite_compra,permite_venda)
  select tid,p.id,true,true from public.produtos p
  where p.ativo and p.nome in ('Gasolina C','Etanol Hidratado','Diesel B S-10','Diesel B S-500');
  get diagnostics total=row_count;
  if total<>4 then raise exception 'Esperados exatamente quatro produtos ativos para Teixeira; encontrados %.',total; end if;
  update public.terminais set modo_produtos_compostos='produto_misturado' where id=tid and modo_produtos_compostos is distinct from 'produto_misturado';
end $$;
notify pgrst,'reload schema';
commit;
