begin;

-- Posições virtuais: nunca participam da arqueação nem do CACL físico.
create table public.rodas_posicoes (
  terminal_id uuid references public.terminais(id),
  produto_id uuid references public.produtos(id),
  capacidade_amb numeric not null default 150000 check(capacidade_amb>0),
  primary key(terminal_id,produto_id)
);
insert into public.rodas_posicoes(terminal_id,produto_id)
select terminal_id,produto_id from public.terminal_produtos_comerciais
where terminal_id='54f7f5f0-f19e-4cfd-b40e-202dda3cd14c' and permite_compra;

alter table public.ordens_analises add column recebimento_rodas jsonb not null default '[]',
  add column recebimento_efetivo timestamptz;
create table public.rodas_lotes (
  id uuid primary key default gen_random_uuid(),
  analise_id uuid not null references public.ordens_analises(id),
  movimentacao_id uuid not null references public.movimentacoes(id),
  terminal_id uuid not null references public.terminais(id),
  produto_id uuid not null references public.produtos(id),
  empresa_id uuid references public.empresas(id),
  placa text not null,
  compartimento integer not null check(compartimento>0),
  nota_fiscal text not null,
  recebido_em timestamptz not null,
  volume_amb numeric not null check(volume_amb>0),
  volume_20 numeric not null check(volume_20>0),
  cancelado boolean not null default false,
  criado_por uuid references public.usuarios(id),
  created_at timestamptz not null default now(),
  unique(analise_id,compartimento)
);
create table public.rodas_descargas (
  id uuid primary key, -- chave idempotente gerada pelo cliente
  lote_id uuid not null references public.rodas_lotes(id),
  terminal_id uuid not null references public.terminais(id),
  tanque_id uuid not null references public.tanques(id),
  data_mov timestamptz not null,
  baixa_amb_referencia numeric not null check(baixa_amb_referencia>0),
  volume_amb numeric not null check(volume_amb>0),
  volume_20 numeric not null check(volume_20>0),
  observacoes text not null,
  criado_por uuid not null references public.usuarios(id),
  created_at timestamptz not null default now()
);
create index rodas_lotes_terminal on public.rodas_lotes(terminal_id,produto_id);
create index rodas_descargas_lote on public.rodas_descargas(lote_id);
alter table public.movimentacoes_tanque add column rodas_descarga_id uuid unique references public.rodas_descargas(id);

alter table public.rodas_posicoes enable row level security;
alter table public.rodas_lotes enable row level security;
alter table public.rodas_descargas enable row level security;
revoke all on public.rodas_posicoes,public.rodas_lotes,public.rodas_descargas from anon,authenticated;
grant select on public.rodas_posicoes,public.rodas_lotes,public.rodas_descargas to authenticated;
create policy rodas_posicoes_ler on public.rodas_posicoes for select to authenticated using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy rodas_lotes_ler on public.rodas_lotes for select to authenticated using(public.usuario_ativo() and public.escopo_terminal(terminal_id));
create policy rodas_descargas_ler on public.rodas_descargas for select to authenticated using(public.usuario_ativo() and public.escopo_terminal(terminal_id));

create function public.rodas_validar_recebimento() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
declare item jsonb; m public.movimentacoes%rowtype; limite numeric; saldo numeric; limite_boca numeric; total_referencia numeric;
  total numeric:=0; total20 numeric:=0; v numeric; v20 numeric; numeros integer[]:='{}'; normalizado jsonb:='[]';
begin
  if tg_op='UPDATE' and old.recebimento_rodas<>'[]' then
    if (to_jsonb(new)-array['status','cancelada_em','cancelada_por','motivo_cancelamento'])
      is distinct from (to_jsonb(old)-array['status','cancelada_em','cancelada_por','motivo_cancelamento']) then
      raise exception 'Recebimento sobre rodas é imutável; cancele e reemita antes de descarregar o saldo.';
    end if;
    if new.status='cancelada' and exists(select 1 from public.rodas_descargas d join public.rodas_lotes l on l.id=d.lote_id where l.analise_id=old.id) then
      raise exception 'Recebimento com descarga posterior não pode ser cancelado.';
    end if;
    return new;
  end if;
  if tg_op='UPDATE' and new.recebimento_rodas is distinct from old.recebimento_rodas then
    raise exception 'Não é permitido converter certificado existente em recebimento sobre rodas.';
  end if;
  if jsonb_typeof(new.recebimento_rodas)<>'array' then raise exception 'Distribuição inválida.'; end if;
  if new.recebimento_rodas='[]' then return new; end if;
  if auth.uid() is null or not public.usuario_ativo() or not public.escopo_terminal(new.terminal_id)
    or not public.pode_escrever_tabela('ordens_analises') then raise exception 'Sem permissão para recebimento sobre rodas.'; end if;
  if new.tipo_analise<>'destino' or new.ordem_id is null or new.status='cancelada'
    or new.destino_ambiente is null or new.destino_20c is null
    or new.destino_ambiente<=0 or new.destino_20c<=0
    or new.destino_ambiente::text in ('NaN','Infinity','-Infinity') or new.destino_20c::text in ('NaN','Infinity','-Infinity') then
    raise exception 'Sobre rodas exige recebimento de compra com volumes válidos.';
  end if;
  select capacidade_amb into limite from public.rodas_posicoes
    where terminal_id=new.terminal_id and produto_id=new.produto_id for update;
  if not found then raise exception 'Estoque sobre rodas não habilitado para este terminal/produto.'; end if;
  if new.recebimento_efetivo is null or new.recebimento_efetivo>now() then raise exception 'Informe o horário efetivo do recebimento, não futuro.'; end if;
  perform 1 from public.tanques where id=new.tanque_id for update;
  if exists(select 1 from public.cacl where tanque_id=new.tanque_id and status='emitido'
    and ((data+horario_final) at time zone 'America/Sao_Paulo')>=new.recebimento_efetivo) then
    raise exception 'O recebimento está em período já fechado por CACL.';
  end if;
  for item in select value from jsonb_array_elements(new.recebimento_rodas) loop
    if (item->>'compartimento')::integer=any(numeros) then raise exception 'Compartimento repetido.'; end if;
    numeros:=array_append(numeros,(item->>'compartimento')::integer);
    select * into m from public.movimentacoes where id=(item->>'movimentacao_id')::uuid
      and ordem_id=new.ordem_id and produto_id=new.produto_id and tipo_op='compra'
      and terminal_dest_id=new.terminal_id;
    if not found then raise exception 'Movimentação não pertence à compra/terminal/produto.'; end if;
    if not (m.n_compartimento=(item->>'compartimento')::integer or exists(
      select 1 from jsonb_array_elements(coalesce(m.compartimentos,'[]')) c where (c->>'numero')::integer=(item->>'compartimento')::integer)) then
      raise exception 'Compartimento não pertence à movimentação.';
    end if;
    if nullif(btrim(item->>'placa'),'') is null or nullif(btrim(m.nota_fiscal),'') is null then raise exception 'Informe placa e NF da movimentação.'; end if;
    v:=(item->>'volume_amb')::numeric;
    if v is null or v<=0 or v::text in ('NaN','Infinity','-Infinity') then raise exception 'Volume sobre rodas inválido.'; end if;
    select sum(coalesce(qtd_faturada,entrada_amb,0)) into total_referencia from public.movimentacoes
      where ordem_id=new.ordem_id and produto_id=new.produto_id;
    select (c->>'quantidade_amb')::numeric into limite_boca from jsonb_array_elements(coalesce(m.compartimentos,'[]')) c
      where (c->>'numero')::integer=(item->>'compartimento')::integer;
    limite_boca:=coalesce(limite_boca,m.qtd_faturada);
    if total_referencia is null or total_referencia<=0 or limite_boca is null or
      v>round(new.destino_ambiente*limite_boca/total_referencia,3) then
      raise exception 'Parcela supera o volume apurado proporcional do compartimento.';
    end if;
    v20:=round(v*new.destino_20c/new.destino_ambiente,3);
    if v20<=0 then raise exception 'Volume a 20 °C insuficiente.'; end if;
    total:=total+v; total20:=total20+v20;
    normalizado:=normalizado||jsonb_build_array(jsonb_build_object('movimentacao_id',m.id,'compartimento',(item->>'compartimento')::integer,
      'placa',upper(btrim(item->>'placa')),'nota_fiscal',m.nota_fiscal,'volume_amb',v,'volume_20',v20));
  end loop;
  if total>new.destino_ambiente then raise exception 'Distribuição superior ao recebimento.'; end if;
  if total=new.destino_ambiente then
    normalizado:=jsonb_set(normalizado,array[(jsonb_array_length(normalizado)-1)::text,'volume_20'],
      to_jsonb((normalizado->-1->>'volume_20')::numeric+new.destino_20c-total20));
    total20:=new.destino_20c;
  end if;
  if total20>new.destino_20c then raise exception 'Distribuição a 20 °C superior ao recebimento.'; end if;
  select coalesce(sum(l.volume_amb-coalesce(d.baixado,0)),0) into saldo from public.rodas_lotes l
    left join lateral(select sum(baixa_amb_referencia) baixado from public.rodas_descargas where lote_id=l.id) d on true
    where l.terminal_id=new.terminal_id and l.produto_id=new.produto_id and not l.cancelado;
  if saldo+total>limite then raise exception 'Limite de estoque sobre rodas excedido.'; end if;
  new.recebimento_rodas:=normalizado;
  return new;
end $$;
revoke all on function public.rodas_validar_recebimento() from public;
create trigger ordens_analises_rodas_validar before insert or update on public.ordens_analises
for each row execute function public.rodas_validar_recebimento();

-- Preserva os fluxos existentes: só a parcela física entra na capacidade e no livro.
do $patch$
declare src text; trecho text;
begin
  select pg_get_functiondef('public.validar_integridade_certificado_estoque()'::regprocedure) into src;
  trecho:='elsif v_saldo_ambiente + v_volume_ambiente > v_tanque.capacidade then';
  if position(trecho in src)=0 then raise exception 'Validador de certificado inesperado.'; end if;
  execute replace(src,trecho,'elsif v_saldo_ambiente + v_volume_ambiente - coalesce((select sum((r->>''volume_amb'')::numeric) from jsonb_array_elements(new.recebimento_rodas) r),0) > v_tanque.capacidade then');
  select pg_get_functiondef('public.sincronizar_saida_certificado_tanque()'::regprocedure) into src;
  trecho:='v_qtd_componentes := jsonb_array_length(new.componentes_estoque);';
  if position(trecho in src)=0 then raise exception 'Sincronização de certificado inesperada.'; end if;
  execute replace(replace(src,trecho,$body$
    if new.recebimento_rodas <> '[]' then
      v_total_ambiente := v_total_ambiente - (select sum((r->>'volume_amb')::numeric) from jsonb_array_elements(new.recebimento_rodas) r);
      v_total_vinte := v_total_vinte - (select sum((r->>'volume_20')::numeric) from jsonb_array_elements(new.recebimento_rodas) r);
      if v_total_ambiente=0 then return new; end if;
    end if;
    v_qtd_componentes := jsonb_array_length(new.componentes_estoque);
  $body$),'coalesce(new.created_at, now())','coalesce(new.recebimento_efetivo,new.created_at, now())');
end $patch$;

create function public.rodas_gravar_lotes() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if new.recebimento_rodas='[]' then return new; end if;
  if new.status='cancelada' then
    update public.rodas_lotes set cancelado=true where analise_id=new.id;
    return new;
  end if;
  insert into public.rodas_lotes(analise_id,movimentacao_id,terminal_id,produto_id,empresa_id,placa,compartimento,nota_fiscal,recebido_em,volume_amb,volume_20,criado_por)
  select new.id,m.id,new.terminal_id,new.produto_id,m.empresa_id,r->>'placa',(r->>'compartimento')::integer,
    r->>'nota_fiscal',new.recebimento_efetivo,(r->>'volume_amb')::numeric,(r->>'volume_20')::numeric,auth.uid()
  from jsonb_array_elements(new.recebimento_rodas) r join public.movimentacoes m on m.id=(r->>'movimentacao_id')::uuid
  on conflict(analise_id,compartimento) do nothing;
  return new;
end $$;
revoke all on function public.rodas_gravar_lotes() from public;
create trigger ordens_analises_zzz_rodas after insert or update of status on public.ordens_analises
for each row execute function public.rodas_gravar_lotes();

create function public.descarregar_sobre_rodas(p_id uuid,p_lote uuid,p_tanque uuid,p_data timestamptz,p_volume_amb numeric,p_volume_20 numeric,p_observacoes text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare l public.rodas_lotes%rowtype; t public.tanques%rowtype; d public.rodas_descargas%rowtype;
  saldo20 numeric; saldoamb numeric; baixa numeric;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.pode_escrever_tabela('ordens_analises') then raise exception 'Sem permissão para descarregar.'; end if;
  -- Mesma ordem de bloqueios do cancelamento: certificado antes do lote.
  perform 1 from public.ordens_analises where id=(select analise_id from public.rodas_lotes where id=p_lote) for update;
  select * into l from public.rodas_lotes where id=p_lote for update;
  if not found or l.cancelado or not public.escopo_terminal(l.terminal_id) then raise exception 'Lote indisponível.'; end if;
  select * into d from public.rodas_descargas where id=p_id;
  if found then
    if (d.lote_id,d.tanque_id,d.data_mov,d.volume_amb,d.volume_20,d.observacoes) is distinct from
      (p_lote,p_tanque,p_data,p_volume_amb,p_volume_20,p_observacoes) then raise exception 'Chave já utilizada com outros dados.'; end if;
    return d.id;
  end if;
  if p_volume_amb is null or p_volume_20 is null or p_volume_amb<=0 or p_volume_20<=0
    or p_volume_amb::text in ('NaN','Infinity','-Infinity') or p_volume_20::text in ('NaN','Infinity','-Infinity') then raise exception 'Volumes inválidos.'; end if;
  if p_data is null or p_data<l.recebido_em or p_data>now() or nullif(btrim(p_observacoes),'') is null then raise exception 'Informe horário válido e referência da apuração da descarga.'; end if;
  if exists(select 1 from public.rodas_descargas where lote_id=l.id and data_mov>p_data) then raise exception 'Registre as descargas em ordem cronológica.'; end if;
  select * into t from public.tanques where id=p_tanque for update;
  if not found or t.terminal_id<>l.terminal_id or t.produto_id<>l.produto_id or t.status<>'Em operação' then raise exception 'Tanque incompatível.'; end if;
  if exists(select 1 from public.cacl where tanque_id=t.id and status='emitido' and ((data+horario_final) at time zone 'America/Sao_Paulo')>=p_data) then raise exception 'Período já fechado por CACL.'; end if;
  select l.volume_20-coalesce(sum(volume_20),0),l.volume_amb-coalesce(sum(baixa_amb_referencia),0) into saldo20,saldoamb
    from public.rodas_descargas where lote_id=l.id;
  if p_volume_20>saldo20 then raise exception 'Volume superior ao saldo a 20 °C.'; end if;
  baixa:=case when p_volume_20=saldo20 then saldoamb else round(saldoamb*p_volume_20/saldo20,3) end;
  insert into public.rodas_descargas values(p_id,l.id,l.terminal_id,t.id,p_data,baixa,p_volume_amb,p_volume_20,p_observacoes,auth.uid(),now());
  insert into public.movimentacoes_tanque(tanque_id,produto_id,empresa_id,terminal_id,movimentacao_id,rodas_descarga_id,data_mov,tipo_mov,descricao,entrada_amb,entrada_vinte,saida_amb,saida_vinte)
    values(t.id,l.produto_id,l.empresa_id,l.terminal_id,l.movimentacao_id,p_id,p_data,'entrada',
      'Transferência sobre rodas · '||l.placa||' · NF '||l.nota_fiscal,p_volume_amb,p_volume_20,0,0);
  return p_id;
end $$;
revoke all on function public.descarregar_sobre_rodas(uuid,uuid,uuid,timestamptz,numeric,numeric,text) from public;
grant execute on function public.descarregar_sobre_rodas(uuid,uuid,uuid,timestamptz,numeric,numeric,text) to authenticated;

create function public.rodas_proteger_livro() returns trigger language plpgsql as $$
begin
  if current_user not in ('postgres','supabase_admin') and
    ((tg_op<>'INSERT' and old.rodas_descarga_id is not null) or (tg_op<>'DELETE' and new.rodas_descarga_id is not null)) then
    raise exception 'Descargas sobre rodas são controladas pela rotina própria.';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
revoke all on function public.rodas_proteger_livro() from public;
create trigger movimentacoes_tanque_rodas_proteger before insert or update or delete on public.movimentacoes_tanque
for each row execute function public.rodas_proteger_livro();
create trigger auditoria_operacional after insert or update or delete on public.rodas_lotes for each row execute function public.registrar_auditoria_operacional();
create trigger auditoria_operacional after insert or update or delete on public.rodas_descargas for each row execute function public.registrar_auditoria_operacional();

create function public.consultar_sobre_rodas(p_terminal uuid,p_ate timestamptz default now()) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare resultado jsonb;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.escopo_terminal(p_terminal) then raise exception 'Terminal não autorizado.'; end if;
  with lotes as (
    select l.*,p.nome produto_nome,a.numero_controle certificado,
      l.volume_20-coalesce(d.v20,0) saldo_20,l.volume_amb-coalesce(d.amb,0) saldo_amb_referencia
    from public.rodas_lotes l join public.produtos p on p.id=l.produto_id
    join public.ordens_analises a on a.id=l.analise_id
    left join lateral(select sum(volume_20) v20,sum(baixa_amb_referencia) amb from public.rodas_descargas
      where lote_id=l.id and data_mov<=p_ate) d on true
    where l.terminal_id=p_terminal and l.recebido_em<=p_ate
      and (not l.cancelado or a.cancelada_em>p_ate)
  ), posicoes as (
    select r.produto_id,p.nome produto_nome,r.capacidade_amb,
      coalesce((select sum(saldo_20) from lotes l where l.produto_id=r.produto_id),0) sobre_rodas_20,
      coalesce((select sum(mt.entrada_vinte-mt.saida_vinte) from public.movimentacoes_tanque mt
        where mt.terminal_id=p_terminal and mt.produto_id=r.produto_id and mt.data_mov<=p_ate),0) tanques_20
    from public.rodas_posicoes r join public.produtos p on p.id=r.produto_id where r.terminal_id=p_terminal
  ) select jsonb_build_object('posicoes',coalesce((select jsonb_agg(to_jsonb(p) order by produto_nome) from posicoes p),'[]'),
    'lotes',coalesce((select jsonb_agg(to_jsonb(l) order by recebido_em,placa,compartimento) from lotes l),'[]'),
    'descargas',coalesce((select jsonb_agg(to_jsonb(d) order by data_mov desc) from public.rodas_descargas d where terminal_id=p_terminal and data_mov<=p_ate),'[]')) into resultado;
  return resultado;
end $$;
revoke all on function public.consultar_sobre_rodas(uuid,timestamptz) from public;
grant execute on function public.consultar_sobre_rodas(uuid,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
