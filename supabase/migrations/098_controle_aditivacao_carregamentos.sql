-- Aditivação comercial é independente da composição/estoque físico do combustível.
-- Cada formulação (gasolina/diesel) tem saldo em litros por terminal.

create table public.aditivo_insumos (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  nome text not null,
  frasco_ml numeric(12,3) not null default 500 check (frasco_ml > 0),
  ativo boolean not null default true
);

insert into public.aditivo_insumos (codigo, nome, frasco_ml) values
  ('GAS', 'Aditivo para gasolina', 500),
  ('DSL', 'Aditivo para diesel', 500)
on conflict (codigo) do nothing;

create table public.aditivo_regras (
  produto_id uuid primary key references public.produtos(id),
  insumo_id uuid not null references public.aditivo_insumos(id),
  dose_ml_por_1000_l numeric(12,4) not null check (dose_ml_por_1000_l > 0),
  padrao_aditivado boolean not null default false,
  ativo boolean not null default true
);

insert into public.aditivo_regras (produto_id, insumo_id, dose_ml_por_1000_l, padrao_aditivado)
select p.id, i.id, 100, lower(p.nome) = 'gasolina c aditivada'
from public.produtos p
join public.aditivo_insumos i on i.codigo = case
  when lower(p.nome) in ('gasolina c', 'gasolina c aditivada') then 'GAS'
  else 'DSL' end
where lower(p.nome) in ('gasolina c', 'gasolina c aditivada', 'diesel b s-10', 'diesel b s-500')
on conflict (produto_id) do nothing;

alter table public.movimentacoes
  add column aditivado boolean not null default false;

comment on column public.movimentacoes.aditivado is
  'Escolha comercial da venda: o aditivo será consumido na emissão do certificado de origem, não na criação da ordem.';

create or replace function public.definir_aditivacao_padrao_movimentacao()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.tipo_op = 'venda' and exists (
    select 1 from public.aditivo_regras r
    where r.produto_id = new.produto_id and r.ativo and r.padrao_aditivado
  ) then
    new.aditivado := true;
  end if;
  return new;
end;
$$;

create trigger movimentacoes_definir_aditivacao_padrao
before insert on public.movimentacoes
for each row execute function public.definir_aditivacao_padrao_movimentacao();

create or replace function public.validar_aditivacao_movimentacao()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.aditivado and (
    new.tipo_op <> 'venda' or not exists (
      select 1 from public.aditivo_regras r
      where r.produto_id = new.produto_id and r.ativo
    )
  ) then
    raise exception 'Aditivação permitida apenas para venda de produto configurado.';
  end if;
  if tg_op = 'UPDATE' and new.aditivado is distinct from old.aditivado
    and exists (
      select 1 from public.ordens_analises a
      where a.ordem_id = old.ordem_id and a.produto_id = old.produto_id
        and a.tipo_analise = 'origem' and a.status <> 'cancelada'
    ) then
    raise exception 'A aditivação não pode mudar após a emissão do certificado.';
  end if;
  return new;
end;
$$;

create trigger movimentacoes_validar_aditivacao
before insert or update of aditivado, produto_id, tipo_op on public.movimentacoes
for each row execute function public.validar_aditivacao_movimentacao();

create table public.aditivo_lancamentos (
  id uuid primary key default gen_random_uuid(),
  terminal_id uuid not null references public.terminais(id),
  insumo_id uuid not null references public.aditivo_insumos(id),
  empresa_id uuid references public.empresas(id),
  movimentacao_id uuid references public.movimentacoes(id),
  analise_id uuid references public.ordens_analises(id),
  tipo text not null check (tipo in ('entrada', 'consumo', 'estorno', 'ajuste')),
  quantidade_l numeric(18,6) not null check (quantidade_l <> 0),
  volume_carregado_l numeric(18,3) check (volume_carregado_l is null or volume_carregado_l >= 0),
  dose_ml_por_1000_l numeric(12,4) check (dose_ml_por_1000_l is null or dose_ml_por_1000_l > 0),
  observacoes text,
  usuario_id uuid references public.usuarios(id),
  created_at timestamptz not null default now(),
  constraint aditivo_lancamentos_sinal check (
    (tipo = 'entrada' and quantidade_l > 0)
    or (tipo = 'consumo' and quantidade_l < 0)
    or (tipo = 'estorno' and quantidade_l > 0)
    or tipo = 'ajuste'
  )
);

create index aditivo_lancamentos_terminal_data_idx
  on public.aditivo_lancamentos (terminal_id, insumo_id, created_at desc);
create index aditivo_lancamentos_analise_idx
  on public.aditivo_lancamentos (analise_id, movimentacao_id);

alter table public.aditivo_insumos enable row level security;
alter table public.aditivo_regras enable row level security;
alter table public.aditivo_lancamentos enable row level security;

create policy aditivo_insumos_leitura on public.aditivo_insumos
for select to authenticated using (public.usuario_ativo());
create policy aditivo_regras_leitura on public.aditivo_regras
for select to authenticated using (public.usuario_ativo());
create policy aditivo_lancamentos_leitura on public.aditivo_lancamentos
for select to authenticated
using (public.usuario_ativo() and public.escopo_terminal(terminal_id));

revoke all on public.aditivo_lancamentos from public, anon, authenticated;
grant select on public.aditivo_insumos, public.aditivo_regras, public.aditivo_lancamentos to authenticated;

insert into public.card_tabela (card_tipo, tabela) values
  ('controle_aditivo', 'aditivo_lancamentos')
on conflict do nothing;

-- A tela antiga só consultava movimentações; a permissão de escrita nelas
-- não é mais necessária para controlar o insumo.
delete from public.card_tabela
where card_tipo = 'controle_aditivo' and tabela = 'movimentacoes';

-- Serializa lançamentos do mesmo insumo/base para impedir saldo negativo por corrida.
create or replace function public.lancar_aditivo(
  p_terminal_id uuid, p_insumo_id uuid, p_empresa_id uuid, p_movimentacao_id uuid,
  p_analise_id uuid, p_tipo text, p_quantidade_l numeric,
  p_observacoes text, p_usuario_id uuid,
  p_volume_carregado_l numeric default null,
  p_dose_ml_por_1000_l numeric default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_saldo numeric;
begin
  if p_terminal_id is null or p_insumo_id is null
    or p_quantidade_l is null or p_quantidade_l = 0
    or p_quantidade_l::text in ('NaN', 'Infinity', '-Infinity') then
    raise exception 'Lançamento de aditivo inválido.';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'petrohub-aditivo-' || p_terminal_id::text || '-' || p_insumo_id::text, 0));
  select coalesce(sum(quantidade_l), 0) into v_saldo
  from public.aditivo_lancamentos
  where terminal_id = p_terminal_id and insumo_id = p_insumo_id;
  if v_saldo + p_quantidade_l < 0 then
    raise exception 'Aditivo insuficiente na base: saldo % L; consumo solicitado % L.',
      v_saldo, abs(p_quantidade_l);
  end if;
  insert into public.aditivo_lancamentos (
    terminal_id, insumo_id, empresa_id, movimentacao_id, analise_id, tipo,
    quantidade_l, volume_carregado_l, dose_ml_por_1000_l, observacoes, usuario_id
  ) values (
    p_terminal_id, p_insumo_id, p_empresa_id, p_movimentacao_id, p_analise_id, p_tipo,
    p_quantidade_l, p_volume_carregado_l, p_dose_ml_por_1000_l,
    p_observacoes, p_usuario_id
  );
end;
$$;

revoke all on function public.lancar_aditivo(uuid, uuid, uuid, uuid, uuid, text, numeric, text, uuid, numeric, numeric) from public;

create or replace function public.registrar_entrada_aditivo(
  p_terminal_id uuid, p_insumo_id uuid, p_empresa_id uuid,
  p_quantidade_l numeric, p_observacoes text
)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.usuario_ativo()
    or not public.pode_escrever_tabela('aditivo_lancamentos')
    or not public.escopo_terminal(p_terminal_id) then
    raise exception 'Sem permissão para registrar aditivo nesta base.';
  end if;
  if p_quantidade_l is null or p_quantidade_l <= 0
    or p_quantidade_l::text in ('NaN', 'Infinity', '-Infinity') then
    raise exception 'Informe uma entrada positiva em litros.';
  end if;
  if not exists (select 1 from public.terminais where id = p_terminal_id and ativo) then
    raise exception 'Selecione uma base ativa.';
  end if;
  if not exists (select 1 from public.aditivo_insumos where id = p_insumo_id and ativo) then
    raise exception 'Selecione o aditivo de gasolina ou de diesel.';
  end if;
  perform public.lancar_aditivo(
    p_terminal_id, p_insumo_id, p_empresa_id, null, null, 'entrada', p_quantidade_l,
    nullif(btrim(p_observacoes), ''), auth.uid()
  );
end;
$$;

revoke all on function public.registrar_entrada_aditivo(uuid, uuid, uuid, numeric, text) from public;
grant execute on function public.registrar_entrada_aditivo(uuid, uuid, uuid, numeric, text) to authenticated;

create or replace function public.saldo_aditivo(p_terminal_id uuid, p_insumo_id uuid)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare v_saldo numeric;
begin
  if not public.usuario_ativo() or not public.escopo_terminal(p_terminal_id) then
    raise exception 'Sem acesso ao saldo desta base.';
  end if;
  select coalesce(sum(quantidade_l), 0) into v_saldo
  from public.aditivo_lancamentos
  where terminal_id = p_terminal_id and insumo_id = p_insumo_id;
  return v_saldo;
end;
$$;

revoke all on function public.saldo_aditivo(uuid, uuid) from public;
grant execute on function public.saldo_aditivo(uuid, uuid) to authenticated;

-- Mantém a RPC pública existente e separa comum/aditivado em ordens diferentes.
create or replace function public.criar_ordens_e_cadastrar_frota(
  p_ordem jsonb, p_compartimentos jsonb, p_frota jsonb
)
returns table (ordem_id uuid, n_controle bigint, produto_id uuid, movimentacao_id uuid)
language plpgsql security invoker set search_path = public as $$
declare
  v_grupo record;
  v_criada record;
begin
  if jsonb_typeof(p_compartimentos) is distinct from 'array'
    or jsonb_array_length(p_compartimentos) = 0 then
    raise exception 'Informe os compartimentos da ordem.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_compartimentos) c
    where c ? 'aditivado' and jsonb_typeof(c->'aditivado') <> 'boolean'
  ) then
    raise exception 'A escolha de aditivação deve ser sim ou não.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_compartimentos) c
    where coalesce((c->>'aditivado')::boolean, false)
      and ((p_ordem->>'tipo_op') is distinct from 'venda'
        or not exists (
          select 1 from public.aditivo_regras r
          where r.produto_id = (c->>'produto_id')::uuid and r.ativo
        ))
  ) then
    raise exception 'Aditivação permitida apenas para venda de produto configurado.';
  end if;
  if (nullif(p_ordem->>'valor_unit', '') is not null
      or nullif(p_ordem->>'valor_nf', '') is not null)
    and (
      (select count(distinct c->>'produto_id') from jsonb_array_elements(p_compartimentos) c) > 1
      or (select count(distinct coalesce((c->>'aditivado')::boolean, false))
          from jsonb_array_elements(p_compartimentos) c) > 1
    ) then
    raise exception 'Informe os valores financeiros separadamente para produtos ou tipos de aditivação diferentes.';
  end if;
  if (p_ordem->>'tipo_op') = 'venda' and exists (
    select 1 from jsonb_array_elements(p_compartimentos) c
    join public.aditivo_regras r on r.produto_id = (c->>'produto_id')::uuid
    where r.ativo and r.padrao_aditivado
      and not coalesce((c->>'aditivado')::boolean, false)
  ) then
    raise exception 'Este produto exige aditivação.';
  end if;

  perform public.cadastrar_frota_da_ordem(p_frota);
  for v_grupo in
    select coalesce((c->>'aditivado')::boolean, false) as aditivado,
      jsonb_agg(c order by (c->>'numero')::integer) as itens
    from jsonb_array_elements(p_compartimentos) c
    group by coalesce((c->>'aditivado')::boolean, false)
    order by aditivado
  loop
    for v_criada in
      select * from public.criar_ordens_por_alocacao(p_ordem, v_grupo.itens)
    loop
      update public.movimentacoes
      set aditivado = v_grupo.aditivado
      where id = v_criada.movimentacao_id;
      return query select v_criada.ordem_id, v_criada.n_controle,
        v_criada.produto_id, v_criada.movimentacao_id;
    end loop;
  end loop;
end;
$$;

revoke all on function public.criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb) from public;
grant execute on function public.criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb) to authenticated;

-- Executa após o trigger de estoque (ordem alfabética do nome do trigger).
-- Recalcula o delta, logo reprocessamentos não duplicam o consumo.
create or replace function public.sincronizar_aditivo_certificado()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_mov record;
  v_insumo_id uuid;
  v_dose numeric;
  v_alvo numeric;
  v_atual numeric;
  v_delta numeric;
begin
  if new.tipo_analise <> 'origem' or new.ordem_id is null then return new; end if;
  for v_mov in
    select m.id, m.produto_id, m.empresa_id, m.terminal_orig_id, m.saida_amb
    from public.movimentacoes m
    where m.ordem_id = new.ordem_id and m.tipo_op = 'venda' and m.aditivado
      and (new.produto_id is null or m.produto_id = new.produto_id)
    order by m.id
  loop
    v_insumo_id := null;
    v_dose := null;
    select l.insumo_id, l.dose_ml_por_1000_l into v_insumo_id, v_dose
    from public.aditivo_lancamentos l
    where l.analise_id = new.id and l.movimentacao_id = v_mov.id and l.tipo = 'consumo'
    order by l.created_at, l.id
    limit 1;
    if v_insumo_id is null and new.status = 'concluida' then
      select r.insumo_id, r.dose_ml_por_1000_l into v_insumo_id, v_dose
      from public.aditivo_regras r where r.produto_id = v_mov.produto_id and r.ativo;
      if v_insumo_id is null then raise exception 'Produto sem regra ativa de aditivação.'; end if;
    end if;
    if v_insumo_id is null then continue; end if;
    v_alvo := case when new.status <> 'concluida' then 0
      else -round(v_mov.saida_amb * v_dose / 1000000, 6) end;
    select coalesce(sum(l.quantidade_l), 0) into v_atual
    from public.aditivo_lancamentos l
    where l.analise_id = new.id and l.movimentacao_id = v_mov.id;
    v_delta := v_alvo - v_atual;
    if v_delta <> 0 then
      perform public.lancar_aditivo(
        v_mov.terminal_orig_id, v_insumo_id, v_mov.empresa_id, v_mov.id, new.id,
        case when v_delta < 0 then 'consumo' else 'estorno' end,
        v_delta,
        case when new.status = 'cancelada' then 'Estorno por cancelamento de certificado'
          else 'Dosagem por certificado de origem' end,
        new.usuario_id, v_mov.saida_amb, v_dose
      );
    end if;
  end loop;
  return new;
end;
$$;

revoke all on function public.sincronizar_aditivo_certificado() from public;

create trigger ordens_analises_zz_sincronizar_aditivo
after insert or update of origem_ambiente, origem_20c, status
on public.ordens_analises
for each row execute function public.sincronizar_aditivo_certificado();

notify pgrst, 'reload schema';
