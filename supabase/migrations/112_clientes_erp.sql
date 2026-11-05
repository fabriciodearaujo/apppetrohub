begin;
create table public.clientes (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique check(btrim(codigo)<>''),
  nome text not null check(btrim(nome)<>''),
  nome_fantasia text not null default '',
  documento text not null default '' check(documento ~ '^[0-9]*$'),
  documento_valido boolean not null default false,
  inscricao_estadual text not null default '',
  tipo_pessoa_codigo text not null default '',
  tipo_pessoa_descricao text not null default '',
  uf text not null default '',
  cidade text not null default '',
  telefone text not null default '',
  agente_codigo text not null default '',
  agente_nome text not null default '',
  ativo boolean not null default true,
  origem_importacao text,
  created_at timestamptz not null default now()
);
comment on table public.clientes is 'Cadastro corporativo compartilhado pelas bases; código da pessoa no ERP é a chave de importação. CPF/CNPJ não é único pois o ERP pode possuir códigos distintos.';
create index clientes_documento_idx on public.clientes(documento);
alter table public.clientes enable row level security;
revoke all on public.clientes from anon,authenticated;
grant select,insert,update on public.clientes to authenticated;
create policy clientes_ler on public.clientes for select to authenticated using(public.usuario_ativo());
create policy clientes_inserir on public.clientes for insert to authenticated with check(public.usuario_ativo() and public.is_admin());
create policy clientes_editar on public.clientes for update to authenticated using(public.usuario_ativo() and public.is_admin()) with check(public.usuario_ativo() and public.is_admin());

create function public.buscar_clientes(p_busca text) returns setof public.clientes
language sql stable security invoker set search_path=pg_catalog,public as $$
  with consulta as (
    select translate(lower(left(btrim(coalesce(p_busca,'')),150)),'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc') q,
      regexp_replace(left(btrim(coalesce(p_busca,'')),150),'[^0-9]','','g') digitos
  )
  select c.* from public.clientes c cross join consulta b
  where c.ativo and b.q<>'' and (
    c.codigo=b.q or (length(b.q)>=2 and (
      starts_with(c.codigo,b.q)
      or strpos(translate(lower(c.nome||' '||c.nome_fantasia),'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc'),b.q)>0
      or (length(b.digitos)>=3 and b.q ~ '^[0-9./ -]+$' and strpos(c.documento,b.digitos)>0)
    ))
  ) order by (c.codigo=b.q) desc,(c.documento=b.digitos) desc,c.nome,c.codigo limit 30;
$$;
revoke all on function public.buscar_clientes(text) from public,anon;
grant execute on function public.buscar_clientes(text) to authenticated;
insert into public.cards(tipo,titulo,sessao,descricao,icone,ordem)
values('clientes','Clientes','Vendas','Consulta por código ERP, nome e CPF/CNPJ','i-lucide-contact-round',3);
commit;
