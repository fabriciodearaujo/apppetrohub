begin;

insert into public.cards(tipo,titulo,sessao,descricao,icone,ordem,ativo)
values('tanques_ao_vivo','Tanques ao vivo','Estoques','Medições automáticas e histórico dos tanques','i-lucide-radio',15,true)
on conflict(tipo) do update set titulo=excluded.titulo,sessao=excluded.sessao,
descricao=excluded.descricao,icone=excluded.icone,ordem=excluded.ordem,ativo=true;
-- Acesso inicial para quem já acompanha o estoque. Não altera outras permissões.
insert into public.permissoes(id_usuario,id_sessao,permitido)
select p.id_usuario,n.id,bool_or(p.permitido)
from public.permissoes p join public.cards a on a.id=p.id_sessao
cross join public.cards n
where a.tipo in ('estoque_geral','estoque_por_tanque') and n.tipo='tanques_ao_vivo'
group by p.id_usuario,n.id on conflict(id_usuario,id_sessao) do nothing;

create table public.telemetria_tanques (
  coletor_id uuid not null,
  terminal_id uuid not null,
  numero_tanque integer not null check(numero_tanque between 1 and 999),
  tanque_id uuid not null references public.tanques(id),
  referencia text not null,
  capacidade_litros numeric not null check(capacidade_litros>0 and capacidade_litros::text not in ('NaN','Infinity','-Infinity')),
  validado boolean not null default false,
  validado_por uuid not null references public.usuarios(id),
  atualizado_em timestamptz not null default now(),
  primary key(coletor_id,numero_tanque),
  unique(coletor_id,tanque_id),
  foreign key(coletor_id,terminal_id) references public.telemetria_coletores(id,terminal_id)
);
alter table public.telemetria_tanques enable row level security;
revoke all on public.telemetria_tanques from anon,authenticated;
grant select on public.telemetria_tanques to authenticated;
grant all on public.telemetria_tanques to service_role;
create policy telemetria_tanques_ler on public.telemetria_tanques for select to authenticated
using(public.usuario_ativo() and public.escopo_terminal(terminal_id) and public.pode_acessar_card_tipo('tanques_ao_vivo'));

-- Acesso ao painel e histórico exige a permissão do módulo, além da base.
alter policy telemetria_coletores_ler on public.telemetria_coletores
using(public.usuario_ativo() and public.escopo_terminal(terminal_id) and public.pode_acessar_card_tipo('tanques_ao_vivo'));
alter policy telemetria_leituras_ler on public.telemetria_leituras
using(public.usuario_ativo() and public.escopo_terminal(terminal_id) and public.pode_acessar_card_tipo('tanques_ao_vivo'));

create function public.validar_tanque_telemetria(p_coletor uuid,p_numero integer,p_tanque uuid,p_validado boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare c public.telemetria_coletores%rowtype; t public.tanques%rowtype;
begin
  if auth.uid() is null or not public.usuario_ativo() or not public.is_admin() then raise exception 'Somente administradores.'; end if;
  select * into c from public.telemetria_coletores where id=p_coletor;
  if not found or not public.escopo_terminal(c.terminal_id) then raise exception 'Coletor inválido.'; end if;
  select * into t from public.tanques where id=p_tanque for share;
  if not found or t.terminal_id is distinct from c.terminal_id then raise exception 'Tanque de outra base ou inexistente.'; end if;
  if t.capacidade is null or t.capacidade<=0 or t.capacidade::text in ('NaN','Infinity','-Infinity') then raise exception 'Corrija a capacidade no cadastro do tanque.'; end if;
  if not exists(select 1 from public.telemetria_leituras l,
    lateral jsonb_array_elements(l.tanques) x where l.coletor_id=c.id and (x->>'number')::integer=p_numero) then
    raise exception 'Número de tanque ainda não recebido deste coletor.';
  end if;
  insert into public.telemetria_tanques(coletor_id,terminal_id,numero_tanque,tanque_id,referencia,capacidade_litros,validado,validado_por)
  values(c.id,c.terminal_id,p_numero,t.id,t.referencia,t.capacidade,coalesce(p_validado,false),auth.uid())
  on conflict(coletor_id,numero_tanque) do update set tanque_id=excluded.tanque_id,referencia=excluded.referencia,
    capacidade_litros=excluded.capacidade_litros,validado=excluded.validado,validado_por=excluded.validado_por,atualizado_em=now();
end $$;
revoke all on function public.validar_tanque_telemetria(uuid,integer,uuid,boolean) from public,anon;
grant execute on function public.validar_tanque_telemetria(uuid,integer,uuid,boolean) to authenticated;

-- Mudanças cadastrais exigem nova conferência, sem modificar qualquer saldo.
create function public.invalidar_validacao_telemetria() returns trigger
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if new.capacidade is distinct from old.capacidade or new.terminal_id is distinct from old.terminal_id
    or new.produto_id is distinct from old.produto_id or new.referencia is distinct from old.referencia then
    update public.telemetria_tanques set validado=false,atualizado_em=now() where tanque_id=new.id;
  end if;
  return new;
end $$;
revoke all on function public.invalidar_validacao_telemetria() from public,anon,authenticated;
create trigger tanques_invalidar_telemetria after update on public.tanques
for each row execute function public.invalidar_validacao_telemetria();

-- Até 721 pontos. Invoker mantém RLS: nem histórico nem IDs de outra base são expostos.
create function public.historico_tanque_telemetria(p_coletor uuid,p_numero integer,p_horas integer default 6)
returns table(coletado_em timestamptz,volume numeric,temperatura numeric)
language plpgsql stable security invoker set search_path=pg_catalog,public as $$
declare passo integer;
begin
  if p_horas not in (1,6,24) or p_horas is null or p_numero not between 1 and 999 then raise exception 'Período ou tanque inválido.'; end if;
  passo:=case when p_horas=24 then 300 else 60 end;
  return query
  select s.coletado_em,s.volume,s.temperatura from (
    select distinct on (floor(extract(epoch from l.coletado_em)/passo))
      l.coletado_em,(x->>'volume')::numeric as volume,(x->>'temperature')::numeric as temperatura
    from public.telemetria_leituras l cross join lateral jsonb_array_elements(l.tanques) x
    where l.coletor_id=p_coletor and l.coletado_em>=now()-make_interval(hours=>p_horas)
      and l.coletado_em<=now() and (x->>'number')::integer=p_numero
    order by floor(extract(epoch from l.coletado_em)/passo),l.coletado_em desc,l.id desc
  ) s order by s.coletado_em;
end $$;
revoke all on function public.historico_tanque_telemetria(uuid,integer,integer) from public,anon;
grant execute on function public.historico_tanque_telemetria(uuid,integer,integer) to authenticated;
notify pgrst,'reload schema';
commit;
