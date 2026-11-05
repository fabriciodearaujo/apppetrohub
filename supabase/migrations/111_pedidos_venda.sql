begin;

create table public.pedidos_venda (
  id uuid primary key default gen_random_uuid(),
  numero bigint generated always as identity unique,
  terminal_id uuid not null references public.terminais(id),
  cliente text not null check (btrim(cliente) <> ''),
  data_prevista date not null,
  observacoes text not null default '',
  status text not null default 'rascunho' check(status in ('rascunho','confirmado','cancelado')),
  itens jsonb not null,
  revisao integer not null default 1,
  motivo_revisao text not null default '',
  criado_por uuid not null references public.usuarios(id),
  vendedor_nome text not null,
  atualizado_por uuid not null references public.usuarios(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index pedidos_venda_terminal_idx on public.pedidos_venda(terminal_id, data_prevista desc);
create table public.pedidos_venda_historico (
  id uuid primary key default gen_random_uuid(),
  pedido_id uuid not null references public.pedidos_venda(id),
  revisao integer not null,
  usuario_id uuid not null,
  usuario_nome text not null,
  motivo text not null,
  antes jsonb,
  depois jsonb not null,
  created_at timestamptz not null default now(),
  unique(pedido_id,revisao)
);
create table public.pedidos_venda_programacoes (
  id uuid primary key default gen_random_uuid(),
  pedido_id uuid not null references public.pedidos_venda(id),
  movimentacao_id uuid not null unique references public.movimentacoes(id) on delete restrict,
  ordem_id uuid not null references public.ordens(id) on delete restrict,
  produto_id uuid not null references public.produtos(id),
  aditivado boolean not null,
  quantidade numeric not null check(quantidade > 0 and quantidade::text not in ('NaN','Infinity','-Infinity')),
  pedido_revisao integer not null,
  pedido_snapshot jsonb not null,
  created_at timestamptz not null default now()
);
create index pedidos_venda_programacoes_pedido_idx on public.pedidos_venda_programacoes(pedido_id);

insert into public.cards(tipo,titulo,sessao,descricao,icone,ordem) values
('pedidos_venda','Pedidos de venda','Vendas','Rascunhos, confirmação e conferência da programação','i-lucide-notebook-pen',5);
insert into public.card_tabela(card_tipo,tabela) values
('pedidos_venda','pedidos_venda'),('programacao','pedidos_venda');

alter table public.pedidos_venda enable row level security;
alter table public.pedidos_venda_historico enable row level security;
alter table public.pedidos_venda_programacoes enable row level security;
revoke all on public.pedidos_venda, public.pedidos_venda_historico, public.pedidos_venda_programacoes from anon, authenticated;
grant select on public.pedidos_venda, public.pedidos_venda_historico, public.pedidos_venda_programacoes to authenticated;
create policy pedidos_ler on public.pedidos_venda for select to authenticated
using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy pedidos_historico_ler on public.pedidos_venda_historico for select to authenticated
using(exists(select 1 from public.pedidos_venda p where p.id=pedido_id));
create policy pedidos_programacoes_ler on public.pedidos_venda_programacoes for select to authenticated
using(exists(select 1 from public.pedidos_venda p where p.id=pedido_id));

create function public.auditar_pedido_venda() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare a jsonb; d jsonb:=to_jsonb(new); nome text;
begin
  if tg_op='UPDATE' then a:=to_jsonb(old); end if;
  select u.nome into nome from public.usuarios u where u.id=auth.uid();
  insert into public.pedidos_venda_historico(pedido_id,revisao,usuario_id,usuario_nome,motivo,antes,depois)
  values(new.id,new.revisao,auth.uid(),coalesce(nome,'Usuário'),new.motivo_revisao,a,d);
  insert into public.auditoria_eventos(usuario_id,usuario_nome,origem,terminal_id,terminal_nome,tabela,registro_id,numero,acao,data_operacional,antes,depois)
  values(auth.uid(),coalesce(nome,'Usuário'),'sessao_autenticada',new.terminal_id,
    (select t.nome from public.terminais t where t.id=new.terminal_id),'pedidos_venda',new.id::text,new.numero::text,
    case when tg_op='INSERT' then 'criou' when new.status='cancelado' then 'cancelou' else 'alterou' end,new.data_prevista::text,a,d);
  return new;
end $$;
revoke all on function public.auditar_pedido_venda() from public;
create trigger pedidos_venda_auditoria after insert or update on public.pedidos_venda
for each row execute function public.auditar_pedido_venda();

create function public.salvar_pedido_venda(p_dados jsonb, p_id uuid default null, p_revisao integer default null)
returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare ant public.pedidos_venda%rowtype; tid uuid; cli text; v_itens jsonb; estado text;
  motivo text; item jsonb; quantidade numeric; resultado uuid; aloc record;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.pode_escrever_tabela('pedidos_venda') then
    raise exception 'Sem permissão para gerenciar pedidos de venda.';
  end if;
  tid:=(p_dados->>'terminal_id')::uuid; cli:=btrim(p_dados->>'cliente');
  estado:=p_dados->>'status'; v_itens:=p_dados->'itens'; motivo:=btrim(coalesce(p_dados->>'motivo',''));
  if tid is null or not public.escopo_terminal(tid) or not exists(select 1 from public.terminais where id=tid and ativo) then
    raise exception 'Terminal não autorizado ou inativo.';
  end if;
  if coalesce(cli,'')='' or length(cli)>250 or nullif(p_dados->>'data_prevista','') is null
    or estado is null or estado not in ('rascunho','confirmado','cancelado') then raise exception 'Informe cliente, data e estado válidos.'; end if;
  if jsonb_typeof(v_itens) is distinct from 'array' then raise exception 'Informe os itens do pedido.'; end if;
  if jsonb_array_length(v_itens) not between 1 and 100 then raise exception 'Informe de 1 a 100 itens.'; end if;
  for item in select value from jsonb_array_elements(v_itens) loop
    if jsonb_typeof(item->'aditivado') is distinct from 'boolean' or jsonb_typeof(item->'quantidade') is distinct from 'number' then
      raise exception 'Informe quantidade e aditivação de cada item.';
    end if;
    quantidade:=(item->>'quantidade')::numeric;
    if quantidade<=0 or quantidade::text in ('NaN','Infinity','-Infinity') or quantidade<>round(quantidade,3) then raise exception 'Quantidade inválida; use litros positivos com até 3 decimais.'; end if;
    if not exists(select 1 from public.produtos where id=(item->>'produto_id')::uuid and ativo and permite_venda) then raise exception 'Produto não disponível para venda.'; end if;
    if (item->>'aditivado')::boolean and not exists(select 1 from public.aditivo_regras where produto_id=(item->>'produto_id')::uuid and ativo) then raise exception 'Produto não permite aditivação.'; end if;
    if not (item->>'aditivado')::boolean and exists(select 1 from public.aditivo_regras where produto_id=(item->>'produto_id')::uuid and ativo and padrao_aditivado) then raise exception 'Produto exige aditivação.'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(v_itens) i group by (i->>'produto_id')::uuid,(i->>'aditivado')::boolean having count(*)>1) then raise exception 'Agrupe o mesmo produto/aditivação em um único item.'; end if;
  -- Somente os campos aceitos entram no snapshot.
  select jsonb_agg(jsonb_build_object('produto_id',(i->>'produto_id')::uuid,'aditivado',(i->>'aditivado')::boolean,'quantidade',(i->>'quantidade')::numeric)) into v_itens from jsonb_array_elements(v_itens) i;
  if p_id is null then
    if estado='cancelado' then raise exception 'Não é possível criar pedido cancelado.'; end if;
    insert into public.pedidos_venda(terminal_id,cliente,data_prevista,observacoes,status,itens,criado_por,vendedor_nome,atualizado_por,motivo_revisao)
    values(tid,cli,(p_dados->>'data_prevista')::date,left(coalesce(p_dados->>'observacoes',''),4000),estado,v_itens,auth.uid(),
      (select nome from public.usuarios where id=auth.uid()),auth.uid(),'Criação do pedido') returning id into resultado;
  else
    select * into ant from public.pedidos_venda where id=p_id for update;
    if not found or not public.escopo_terminal(ant.terminal_id) then raise exception 'Pedido não disponível.'; end if;
    if p_revisao is distinct from ant.revisao then raise exception 'Pedido alterado por outro usuário. Atualize a tela.'; end if;
    if tid<>ant.terminal_id then raise exception 'O terminal do pedido não pode ser alterado.'; end if;
    if ant.status='cancelado' then raise exception 'Pedido cancelado não pode ser alterado.'; end if;
    if ant.status='confirmado' and estado='rascunho' then raise exception 'Pedido confirmado não volta a rascunho.'; end if;
    if (ant.status='confirmado' or estado='cancelado') and motivo='' then raise exception 'Informe o motivo da revisão/cancelamento.'; end if;
    if exists(select 1 from public.pedidos_venda_programacoes where pedido_id=p_id) and cli<>ant.cliente then raise exception 'Cliente de pedido já programado não pode ser trocado.'; end if;
    for aloc in select produto_id,aditivado,sum(p.quantidade) quantidade from public.pedidos_venda_programacoes p where pedido_id=p_id group by produto_id,aditivado loop
      select (i->>'quantidade')::numeric into quantidade from jsonb_array_elements(v_itens) i
      where (i->>'produto_id')::uuid=aloc.produto_id and (i->>'aditivado')::boolean=aloc.aditivado;
      if quantidade is null or quantidade<aloc.quantidade then raise exception 'Revisão não pode remover ou reduzir o que já foi programado.'; end if;
    end loop;
    update public.pedidos_venda set cliente=cli,data_prevista=(p_dados->>'data_prevista')::date,
      observacoes=left(coalesce(p_dados->>'observacoes',''),4000),status=estado,itens=v_itens,
      revisao=ant.revisao+1,motivo_revisao=motivo,atualizado_por=auth.uid(),updated_at=now()
      where id=p_id returning id into resultado;
  end if;
  return resultado;
end $$;
revoke all on function public.salvar_pedido_venda(jsonb,uuid,integer) from public;
grant execute on function public.salvar_pedido_venda(jsonb,uuid,integer) to authenticated;

-- Preserva a implementação atual (NF/aditivação). A antiga não é exposta pela API.
alter function public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb) rename to criar_vendas_programadas_sem_conferencia_interno;
revoke all on function public.criar_vendas_programadas_sem_conferencia_interno(jsonb,jsonb) from public,anon,authenticated;

create function public.criar_vendas_programadas_com_aditivacao(p_ordem jsonb,p_compartimentos jsonb)
returns table(ordem_id uuid,n_controle bigint,produto_id uuid,movimentacao_id uuid)
language plpgsql security definer set search_path=pg_catalog,public as $$
declare p public.pedidos_venda%rowtype; grupo record; criada record; usado numeric; solicitado numeric;
  tid uuid; movimento public.movimentacoes%rowtype;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.pode_escrever_tabela('ordens')
    or not public.pode_escrever_tabela('movimentacoes') or not public.pode_escrever_tabela('notas_fiscais') then
    raise exception 'Sem permissão para programar vendas.';
  end if;
  if p_ordem->>'tipo_op' is distinct from 'venda' or p_ordem->>'sentido' is distinct from 'saida' then raise exception 'Somente programação de vendas.'; end if;
  tid:=(p_ordem->>'terminal_id')::uuid;
  if tid is null or not public.escopo_terminal(tid) or not exists(select 1 from public.terminais where id=tid and ativo) then raise exception 'Terminal não autorizado.'; end if;
  if jsonb_typeof(p_compartimentos) is distinct from 'array' then raise exception 'Informe compartimentos.'; end if;
  if jsonb_array_length(p_compartimentos)=0 then raise exception 'Informe compartimentos.'; end if;
  if exists(select 1 from jsonb_array_elements(p_compartimentos) c where nullif(c->>'pedido_id','') is null) then raise exception 'Selecione o pedido confirmado de cada compartimento.'; end if;
  if exists(select 1 from jsonb_array_elements(p_compartimentos) c group by c->>'numero' having count(*)>1) then raise exception 'Compartimento repetido.'; end if;
  -- Ordem de bloqueio determinística: duas programações nunca consomem o mesmo saldo.
  for p in select pv.* from public.pedidos_venda pv where pv.id in
    (select (c->>'pedido_id')::uuid from jsonb_array_elements(p_compartimentos) c) order by pv.id for update loop
    if p.terminal_id<>tid or p.status<>'confirmado' then raise exception 'Pedido #% não está confirmado neste terminal.',p.numero; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p_compartimentos) c where not exists(select 1 from public.pedidos_venda pv where pv.id=(c->>'pedido_id')::uuid and pv.terminal_id=tid and pv.status='confirmado')) then raise exception 'Pedido não disponível neste terminal.'; end if;
  for grupo in select (c->>'pedido_id')::uuid pedido_id,(c->>'produto_id')::uuid produto,
    (c->>'aditivado')::boolean aditivado,sum((c->>'quantidade_amb')::numeric) quantidade,
    jsonb_agg(c) itens from jsonb_array_elements(p_compartimentos) c
    group by (c->>'pedido_id')::uuid,(c->>'produto_id')::uuid,(c->>'aditivado')::boolean loop
    select * into strict p from public.pedidos_venda where id=grupo.pedido_id;
    if exists(select 1 from jsonb_array_elements(grupo.itens) c where lower(btrim(c->>'cliente')) is distinct from lower(btrim(p.cliente))) then raise exception 'Cliente diverge do pedido #%.',p.numero; end if;
    select (i->>'quantidade')::numeric into solicitado from jsonb_array_elements(p.itens) i
    where (i->>'produto_id')::uuid=grupo.produto and (i->>'aditivado')::boolean=grupo.aditivado;
    if solicitado is null then raise exception 'Produto ou aditivação diverge do pedido #%.',p.numero; end if;
    select coalesce(sum(a.quantidade),0) into usado from public.pedidos_venda_programacoes a
    where a.pedido_id=p.id and a.produto_id=grupo.produto and a.aditivado=grupo.aditivado;
    if grupo.quantidade is null or grupo.quantidade<=0 or grupo.quantidade::text in ('NaN','Infinity','-Infinity') or grupo.quantidade+usado>solicitado then raise exception 'Quantidade excede o saldo do pedido #% (saldo: % L).',p.numero,solicitado-usado; end if;
    for criada in select * from public.criar_vendas_programadas_sem_conferencia_interno(p_ordem,grupo.itens) loop
      select * into strict movimento from public.movimentacoes where id=criada.movimentacao_id;
      insert into public.pedidos_venda_programacoes(pedido_id,movimentacao_id,ordem_id,produto_id,aditivado,quantidade,pedido_revisao,pedido_snapshot)
      values(p.id,criada.movimentacao_id,criada.ordem_id,grupo.produto,grupo.aditivado,movimento.qtd_faturada,p.revisao,to_jsonb(p));
      return query select criada.ordem_id,criada.n_controle,criada.produto_id,criada.movimentacao_id;
    end loop;
  end loop;
end $$;
revoke all on function public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb) from public;
grant execute on function public.criar_vendas_programadas_com_aditivacao(jsonb,jsonb) to authenticated;

-- Não permite driblar a conferência editando depois a programação vinculada.
create function public.proteger_programacao_pedido() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if exists(select 1 from public.pedidos_venda_programacoes where movimentacao_id=old.id) and
    (new.produto_id,new.cliente,new.qtd_faturada,new.aditivado,new.compartimentos,new.terminal_orig_id,new.terminal_dest_id,new.ordem_id,new.tipo_op)
    is distinct from
    (old.produto_id,old.cliente,old.qtd_faturada,old.aditivado,old.compartimentos,old.terminal_orig_id,old.terminal_dest_id,old.ordem_id,old.tipo_op) then
    raise exception 'Programação vinculada a pedido não pode ter cliente, produto ou quantidade alterados. Preserve a conferência.';
  end if;
  return new;
end $$;
revoke all on function public.proteger_programacao_pedido() from public;
create trigger proteger_programacao_pedido before update on public.movimentacoes
for each row execute function public.proteger_programacao_pedido();
commit;
