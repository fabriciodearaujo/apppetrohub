-- Medições laboratoriais passam a ser oficiais, auditáveis e selecionadas
-- automaticamente na emissão do certificado.

alter table public.temp_e_dens
  add column if not exists escopo text,
  add column if not exists etapa text,
  add column if not exists ordem_id uuid references public.ordens (id) on delete set null,
  add column if not exists movimentacao_id uuid references public.movimentacoes (id) on delete set null,
  add column if not exists status text,
  add column if not exists validade_ate timestamptz,
  add column if not exists densidade_20c numeric,
  add column if not exists fator_correcao numeric,
  add column if not exists cancelada_em timestamptz,
  add column if not exists cancelada_por uuid references public.usuarios (id) on delete set null,
  add column if not exists motivo_cancelamento text;

update public.temp_e_dens
set escopo = case when nullif(btrim(placa), '') is null then 'horaria' else 'veiculo' end,
    etapa = case when nullif(btrim(placa), '') is null then 'origem' else 'destino' end,
    status = 'aprovada',
    validade_ate = data_hora_medicao + case
      when nullif(btrim(placa), '') is null then interval '90 minutes'
      else interval '12 hours'
    end
where escopo is null
   or etapa is null
   or status is null
   or validade_ate is null;

-- Registros anteriores recebem um cálculo de compatibilidade. Novas medições
-- armazenam o resultado exato da tabela de conversão no momento do lançamento.
update public.temp_e_dens
set densidade_20c = round(
      (case when densid_obs < 10 then densid_obs * 1000 else densid_obs end)
      * (1 + (case
          when (case when densid_obs < 10 then densid_obs * 1000 else densid_obs end) < 780
            then 0.0011
          else 0.0009
        end) * (temp_amostra - 20)),
      1
    )
where densidade_20c is null;

update public.temp_e_dens
set fator_correcao = round(
      greatest(0.95, least(1.05,
        1 - (case when densidade_20c < 780 then 0.0011 else 0.0009 end) * (temp_ct - 20)
      )),
      4
    )
where fator_correcao is null;

alter table public.temp_e_dens
  alter column escopo set default 'horaria',
  alter column escopo set not null,
  alter column etapa set default 'origem',
  alter column etapa set not null,
  alter column status set default 'aprovada',
  alter column status set not null,
  alter column validade_ate set not null,
  alter column densidade_20c set not null,
  alter column fator_correcao set not null,
  alter column temp_amostra set not null,
  alter column densid_obs set not null,
  alter column temp_ct set not null,
  alter column produto_id set not null,
  alter column terminal_id set not null;

alter table public.temp_e_dens
  drop constraint if exists temp_e_dens_escopo_check,
  drop constraint if exists temp_e_dens_etapa_check,
  drop constraint if exists temp_e_dens_status_check,
  drop constraint if exists temp_e_dens_validade_check,
  drop constraint if exists temp_e_dens_vinculo_veiculo_check;

alter table public.temp_e_dens
  add constraint temp_e_dens_escopo_check
    check (escopo in ('horaria', 'veiculo')),
  add constraint temp_e_dens_etapa_check
    check (etapa in ('origem', 'destino')),
  add constraint temp_e_dens_status_check
    check (status in ('aprovada', 'cancelada')),
  add constraint temp_e_dens_validade_check
    check (validade_ate > data_hora_medicao),
  add constraint temp_e_dens_vinculo_veiculo_check
    check (
      escopo = 'horaria'
      or ordem_id is not null
      or movimentacao_id is not null
      or nullif(btrim(placa), '') is not null
    );

create index if not exists temp_e_dens_busca_horaria_idx
  on public.temp_e_dens (terminal_id, produto_id, etapa, data_hora_medicao desc)
  where status = 'aprovada' and escopo = 'horaria';

create index if not exists temp_e_dens_busca_veiculo_idx
  on public.temp_e_dens (ordem_id, movimentacao_id, terminal_id, produto_id, data_hora_medicao desc)
  where status = 'aprovada' and escopo = 'veiculo';

alter table public.ordens_analises
  add column if not exists medicao_laboratorio_id uuid
    references public.temp_e_dens (id) on delete restrict;

create index if not exists ordens_analises_medicao_laboratorio_idx
  on public.ordens_analises (medicao_laboratorio_id)
  where medicao_laboratorio_id is not null;

comment on column public.temp_e_dens.escopo is
  'horaria para venda/devolução de armazenagem; veiculo para descarga e transferência.';
comment on column public.temp_e_dens.etapa is
  'Lado operacional atendido pela medição: origem ou destino.';
comment on column public.temp_e_dens.validade_ate is
  'Limite de uso da medição em novos certificados.';
comment on column public.temp_e_dens.fator_correcao is
  'FCV calculado e congelado no lançamento oficial da medição.';
comment on column public.ordens_analises.medicao_laboratorio_id is
  'Medição oficial selecionada automaticamente e usada no cálculo do certificado.';

create or replace function public.buscar_medicao_laboratorio(
  p_ordem_id uuid,
  p_movimentacao_id uuid,
  p_tipo_analise text,
  p_momento timestamptz default now()
)
returns setof public.temp_e_dens
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_ordem public.ordens%rowtype;
  v_movimentacao public.movimentacoes%rowtype;
  v_terminal_id uuid;
  v_escopo text;
begin
  if p_tipo_analise not in ('origem', 'destino') then
    raise exception 'Tipo de análise inválido para buscar a medição.';
  end if;

  select * into v_ordem
  from public.ordens
  where id = p_ordem_id;

  if not found then
    raise exception 'Ordem não encontrada para buscar a medição.';
  end if;

  select * into v_movimentacao
  from public.movimentacoes
  where id = p_movimentacao_id
    and ordem_id = p_ordem_id;

  if not found then
    raise exception 'Movimentação não encontrada para buscar a medição.';
  end if;

  v_terminal_id := case
    when p_tipo_analise = 'destino' then coalesce(v_movimentacao.terminal_dest_id, v_ordem.terminal_id_dest, v_ordem.terminal_id)
    else coalesce(v_movimentacao.terminal_orig_id, v_ordem.terminal_id_orig, v_ordem.terminal_id)
  end;

  v_escopo := case
    when v_ordem.tipo = 'venda' and p_tipo_analise = 'origem' then 'horaria'
    else 'veiculo'
  end;

  return query
  select medicao.*
  from public.temp_e_dens medicao
  where medicao.status = 'aprovada'
    and medicao.escopo = v_escopo
    and medicao.etapa = p_tipo_analise
    and medicao.terminal_id = v_terminal_id
    and medicao.produto_id = v_movimentacao.produto_id
    and medicao.data_hora_medicao <= p_momento
    and medicao.validade_ate >= p_momento
    and (
      v_escopo = 'horaria'
      or medicao.movimentacao_id = v_movimentacao.id
      or medicao.ordem_id = v_ordem.id
      or exists (
        select 1
        from unnest(coalesce(v_movimentacao.placa, array[]::text[])) as placa_mov
        where upper(regexp_replace(placa_mov, '[^A-Z0-9]', '', 'g'))
          = upper(regexp_replace(coalesce(medicao.placa, ''), '[^A-Z0-9]', '', 'g'))
      )
    )
  order by
    case when medicao.movimentacao_id = v_movimentacao.id then 0 else 1 end,
    case when medicao.ordem_id = v_ordem.id then 0 else 1 end,
    medicao.data_hora_medicao desc
  limit 1;
end;
$$;

revoke all on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) from public;
grant execute on function public.buscar_medicao_laboratorio(uuid, uuid, text, timestamptz) to authenticated;

create or replace function public.aplicar_medicao_laboratorio_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_medicao public.temp_e_dens%rowtype;
begin
  if new.status = 'cancelada' then
    return new;
  end if;

  if new.ordem_id is null or new.movimentacao_id is null then
    raise exception 'O certificado precisa estar vinculado a uma ordem e movimentação para buscar a medição.';
  end if;

  select * into v_medicao
  from public.buscar_medicao_laboratorio(
    new.ordem_id,
    new.movimentacao_id,
    new.tipo_analise,
    coalesce(new.data_criacao, now())
  );

  if not found then
    raise exception
      'Nenhuma medição laboratorial válida foi encontrada para este produto, terminal e operação.';
  end if;

  new.medicao_laboratorio_id := v_medicao.id;
  new.temperatura_amostra := v_medicao.temp_amostra;
  new.densidade_observada := v_medicao.densid_obs;
  new.temperatura_ct := v_medicao.temp_ct;
  new.densidade_20c := v_medicao.densidade_20c;
  new.fator_correcao := v_medicao.fator_correcao;

  if new.tipo_analise = 'destino' and new.destino_ambiente is not null then
    new.destino_20c := round(new.destino_ambiente * v_medicao.fator_correcao);
  elsif new.tipo_analise = 'origem' and new.origem_ambiente is not null then
    new.origem_20c := round(new.origem_ambiente * v_medicao.fator_correcao);
  end if;

  return new;
end;
$$;

revoke all on function public.aplicar_medicao_laboratorio_certificado() from public;

drop trigger if exists ordens_analises_aplicar_medicao_laboratorio
  on public.ordens_analises;

create trigger ordens_analises_aplicar_medicao_laboratorio
before insert on public.ordens_analises
for each row
execute function public.aplicar_medicao_laboratorio_certificado();

create or replace function public.auditar_medicao_laboratorio()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Medições laboratoriais não podem ser excluídas. Cancele a medição para preservar a auditoria.';
  end if;

  if tg_op = 'INSERT' then
    new.usuario_id := auth.uid();
    new.status := 'aprovada';
    new.cancelada_em := null;
    new.cancelada_por := null;
    new.motivo_cancelamento := null;

    if new.usuario_id is null then
      raise exception 'Não foi possível identificar o responsável pela medição.';
    end if;
    return new;
  end if;

  if old.status = 'cancelada' then
    raise exception 'Uma medição cancelada é imutável.';
  end if;

  if new.status = 'cancelada' then
    if current_setting('petrohub.cancelamento_medicao', true) is distinct from new.id::text then
      raise exception 'Use a ação Cancelar medição para preservar a auditoria.';
    end if;
    new.cancelada_em := clock_timestamp();
    new.cancelada_por := auth.uid();
    new.motivo_cancelamento := nullif(btrim(new.motivo_cancelamento), '');
    if new.motivo_cancelamento is null or length(new.motivo_cancelamento) < 5 then
      raise exception 'Informe um motivo de cancelamento com pelo menos 5 caracteres.';
    end if;
    if exists (
      select 1 from public.ordens_analises a
      where a.medicao_laboratorio_id = old.id
        and a.status <> 'cancelada'
    ) then
      raise exception 'A medição não pode ser cancelada porque está vinculada a um certificado ativo.';
    end if;
    return new;
  end if;

  raise exception 'Uma medição aprovada não pode ser alterada. Cancele e registre uma nova medição.';
end;
$$;

drop trigger if exists temp_e_dens_auditar
  on public.temp_e_dens;

create trigger temp_e_dens_auditar
before insert or update or delete on public.temp_e_dens
for each row
execute function public.auditar_medicao_laboratorio();

create or replace function public.cancelar_medicao_laboratorio(
  p_medicao_id uuid,
  p_motivo text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if nullif(btrim(p_motivo), '') is null or length(btrim(p_motivo)) < 5 then
    raise exception 'Informe um motivo de cancelamento com pelo menos 5 caracteres.';
  end if;

  perform set_config('petrohub.cancelamento_medicao', p_medicao_id::text, true);

  update public.temp_e_dens
  set status = 'cancelada',
      motivo_cancelamento = btrim(p_motivo)
  where id = p_medicao_id
    and status = 'aprovada';

  if not found then
    raise exception 'Medição não encontrada ou já cancelada.';
  end if;
end;
$$;

revoke all on function public.cancelar_medicao_laboratorio(uuid, text) from public;
grant execute on function public.cancelar_medicao_laboratorio(uuid, text) to authenticated;
