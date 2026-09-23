-- A leitura de 31,5 °C de 22/09/2026 foi lançada como Diesel B S-500,
-- embora temperatura de amostra (30,5 °C), densidade observada (0,832)
-- e temperatura CT (31,5 °C) coincidam com a análise de Diesel B S-10
-- do veículo FCK1H90 na planilha operacional. Não houve venda de S-500.
-- Preserva a imagem integral do registro antes/depois e não toca nos
-- certificados nem nas movimentações existentes.

create table if not exists public.retificacoes_medicoes_laboratoriais (
  id uuid primary key default gen_random_uuid(),
  medicao_id uuid not null unique references public.temp_e_dens (id) on delete restrict,
  registro_anterior jsonb not null,
  registro_posterior jsonb not null,
  justificativa text not null,
  evidencia text not null,
  created_at timestamptz not null default now()
);

alter table public.retificacoes_medicoes_laboratoriais enable row level security;

do $$
declare
  v_medicao public.temp_e_dens%rowtype;
  v_s500 uuid := 'c4a0ca6b-f1af-459f-9689-a6e12efb80af';
  v_s10 uuid := '18d6ac91-2e09-4bb4-a0ba-654722d8110e';
begin
  select * into strict v_medicao
  from public.temp_e_dens
  where id = 'cfd81b9c-78fe-4210-a37d-3a5d45ba3c55'
  for update;

  if v_medicao.produto_id is distinct from v_s500
    or v_medicao.status <> 'aprovada'
    or v_medicao.escopo <> 'horaria'
    or v_medicao.etapa <> 'origem'
    or v_medicao.temp_amostra <> 30.5
    or v_medicao.densid_obs <> 832
    or v_medicao.temp_ct <> 31.5
    or (v_medicao.data_hora_medicao at time zone 'America/Sao_Paulo')::date <> date '2026-09-22' then
    raise exception 'A medição de 31,5 °C não corresponde ao registro conferido. Retificação abortada.';
  end if;

  if exists (
    select 1 from public.ordens_analises a
    where a.medicao_laboratorio_id = v_medicao.id
      and a.status <> 'cancelada'
  ) or exists (
    select 1 from public.ordens_analises a
    where a.componentes_estoque @> jsonb_build_array(jsonb_build_object('medicao_laboratorio_id', v_medicao.id))
      and a.status <> 'cancelada'
  ) then
    raise exception 'A medição já está vinculada a certificado ativo. Retificação abortada.';
  end if;

  insert into public.retificacoes_medicoes_laboratoriais (
    medicao_id, registro_anterior, registro_posterior, justificativa, evidencia
  ) values (
    v_medicao.id,
    to_jsonb(v_medicao),
    to_jsonb(v_medicao) || jsonb_build_object('produto_id', v_s10),
    'Produto selecionado incorretamente no lançamento horário: S-500 em vez de S-10. Apenas a classificação do produto é retificada.',
    'MOVIMENTAÇÃO (1).xls, DENSIDADE CARREG.!B25:G25; certificado #32/FCK1H90; conferência em 22/09/2026.'
  );
end;
$$;

-- O gatilho normal impede qualquer edição de uma medição aprovada. Esta
-- exceção ocorre somente nesta migration, com os pré-requisitos acima e
-- a cópia auditável já registrada na mesma transação.
alter table public.temp_e_dens disable trigger temp_e_dens_auditar;

update public.temp_e_dens
set produto_id = '18d6ac91-2e09-4bb4-a0ba-654722d8110e'
where id = 'cfd81b9c-78fe-4210-a37d-3a5d45ba3c55'
  and produto_id = 'c4a0ca6b-f1af-459f-9689-a6e12efb80af';

do $$
begin
  if not exists (
    select 1 from public.temp_e_dens m
    join public.retificacoes_medicoes_laboratoriais r on r.medicao_id = m.id
    where m.id = 'cfd81b9c-78fe-4210-a37d-3a5d45ba3c55'
      and m.produto_id = '18d6ac91-2e09-4bb4-a0ba-654722d8110e'
      and to_jsonb(m) = r.registro_posterior
  ) then
    raise exception 'A medição retificada não coincide com o registro auditado.';
  end if;
end;
$$;

alter table public.temp_e_dens enable trigger temp_e_dens_auditar;
