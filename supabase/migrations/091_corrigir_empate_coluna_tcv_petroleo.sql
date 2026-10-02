-- A Tabela II da Resolução ANP 894/2022 usa colunas de densidade pares.
-- Quando a densidade a 20 °C cai exatamente numa coluna ímpar, ela está no
-- ponto médio entre duas colunas. O arredondamento comercial adotado pela
-- tabela leva o empate para a coluna par superior (ex.: 837 -> 838).
--
-- A expressão anterior levava o empate para baixo (837 -> 836). Centralizar
-- a correção neste lookup mantém Laboratório, Calculadora e certificados na
-- mesma fonte de verdade.
create or replace function public.lookup_tcv_petroleo_detalhe(
  p_temp numeric,
  p_dens20 numeric
)
returns table (fcv numeric, densid_vinte numeric, fonte text)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_temp numeric;
  v_dens numeric;
  v_dens_coluna numeric;
  v_temp_min numeric;
  v_temp_max numeric;
  v_dens_min numeric;
  v_dens_max numeric;
  v_linha public.tcv_petroleo%rowtype;
begin
  if p_temp is null or p_dens20 is null or p_dens20 <= 0 then
    raise exception 'Informe temperatura e densidade a 20 °C válidas para a TCV de petróleo.';
  end if;

  v_dens := case when p_dens20 < 10 then p_dens20 * 1000 else p_dens20 end;

  select min(t.temperatura_obs), max(t.temperatura_obs)
    into v_temp_min, v_temp_max
  from public.tcv_petroleo t;

  if v_temp_min is null then
    raise exception 'A TCV de petróleo não está carregada.';
  end if;
  if p_temp < v_temp_min or p_temp > v_temp_max then
    raise exception 'Temperatura % °C fora da TCV de petróleo (% a % °C).',
      p_temp, v_temp_min, v_temp_max;
  end if;

  v_temp := round(p_temp * 2) / 2;
  -- Dividir por dois e arredondar evita o viés para baixo nos empates:
  -- 836,9 -> 836; 837,0 -> 838; 837,1 -> 838.
  v_dens_coluna := 2 * round(v_dens / 2);

  select min(t.densid_vinte), max(t.densid_vinte)
    into v_dens_min, v_dens_max
  from public.tcv_petroleo t
  where t.temperatura_obs = v_temp and mod(t.densid_vinte, 2) = 0;

  if v_dens_min is null or v_dens_coluna < v_dens_min or v_dens_coluna > v_dens_max then
    raise exception 'Densidade % kg/m³ fora da TCV de petróleo na temperatura % °C (% a % kg/m³).',
      v_dens, v_temp, v_dens_min, v_dens_max;
  end if;

  select t.* into v_linha
  from public.tcv_petroleo t
  where t.temperatura_obs = v_temp and t.densid_vinte = v_dens_coluna
  limit 1;

  if v_linha.id is null then
    raise exception 'A TCV de petróleo não possui a coluna necessária para % kg/m³.', v_dens;
  end if;

  return query
  select v_linha.fcv, v_linha.densid_vinte, 'tabela_arredondada'::text;
end;
$$;

-- Protege a regra na própria aplicação da migration.
do $$
declare
  v_fcv numeric;
  v_coluna numeric;
begin
  select d.fcv, d.densid_vinte into v_fcv, v_coluna
  from public.lookup_tcv_petroleo_detalhe(37, 837) d;

  if v_fcv is distinct from 0.9861 or v_coluna is distinct from 838 then
    raise exception 'TCV S-10: esperado FCV 0.9861 na coluna 838; obtido FCV %, coluna %.',
      v_fcv, v_coluna;
  end if;

  select d.fcv, d.densid_vinte into v_fcv, v_coluna
  from public.lookup_tcv_petroleo_detalhe(33, 720.9) d;

  if v_fcv is distinct from 0.9847 or v_coluna is distinct from 720 then
    raise exception 'Regressão TCV gasolina: esperado FCV 0.9847 na coluna 720; obtido FCV %, coluna %.',
      v_fcv, v_coluna;
  end if;
end;
$$;

-- Retifica a medição horária de S-10 de 01/10/2026 e todos os certificados
-- que já a consumiram. Os gatilhos existentes ressincronizam automaticamente
-- as movimentações comerciais e por tanque a partir dos certificados.
do $$
declare
  v_medicao public.temp_e_dens%rowtype;
  v_fcv numeric;
  v_coluna numeric;
  v_registro_posterior jsonb;
  v_quantidade_certificados integer;
begin
  select * into v_medicao
  from public.temp_e_dens
  where id = '9a0df1f8-7e31-42de-8a2b-33075b856c8c'
  for update;

  -- Em uma instalação nova não existe dado operacional para retificar; a
  -- correção permanente do lookup acima continua sendo aplicada normalmente.
  if not found then
    return;
  end if;

  -- Permite reaplicar o arquivo em ambientes onde a correção operacional foi
  -- executada antecipadamente pelo SQL Editor.
  if v_medicao.fator_correcao = 0.9861 then
    if not exists (
      select 1 from public.retificacoes_medicoes_laboratoriais r
      where r.medicao_id = v_medicao.id
    ) then
      raise exception 'A medição já está corrigida, mas não possui registro de auditoria.';
    end if;
    return;
  end if;

  if v_medicao.temp_amostra <> 36.5
    or v_medicao.densid_obs <> 826
    or v_medicao.temp_ct <> 37
    or v_medicao.densidade_20c <> 837
    or v_medicao.fator_correcao <> 0.986
    or v_medicao.status <> 'aprovada'
    or v_medicao.escopo <> 'horaria'
    or v_medicao.etapa <> 'origem'
    or (v_medicao.data_hora_medicao at time zone 'America/Sao_Paulo')::date <> date '2026-10-01' then
    raise exception 'A medição de S-10 não corresponde ao registro conferido. Retificação abortada.';
  end if;

  select d.fcv, d.densid_vinte into v_fcv, v_coluna
  from public.lookup_tcv_petroleo_detalhe(v_medicao.temp_ct, v_medicao.densidade_20c) d;

  if v_fcv is distinct from 0.9861 or v_coluna is distinct from 838 then
    raise exception 'O novo lookup não retornou o resultado validado para a medição de S-10.';
  end if;

  select count(*) into v_quantidade_certificados
  from public.ordens_analises a
  where a.status <> 'cancelada'
    and a.medicao_laboratorio_id = v_medicao.id
    and a.componentes_estoque @> jsonb_build_array(
      jsonb_build_object('medicao_laboratorio_id', v_medicao.id)
    );

  if v_quantidade_certificados <> 5 then
    raise exception 'Esperados 5 certificados vinculados à medição; encontrados %.',
      v_quantidade_certificados;
  end if;

  v_registro_posterior := to_jsonb(v_medicao) || jsonb_build_object(
    'fator_correcao', v_fcv
  );

  insert into public.retificacoes_medicoes_laboratoriais (
    medicao_id, registro_anterior, registro_posterior, justificativa, evidencia
  ) values (
    v_medicao.id,
    to_jsonb(v_medicao),
    v_registro_posterior,
    'Correção do desempate da densidade na TCV de petróleo: 837 kg/m³ deve consultar a coluna 838 kg/m³.',
    'Tabela II da Resolução ANP 894/2022; caso S-10 de 01/10/2026 conferido com FCV 0,9861.'
  );

  alter table public.temp_e_dens disable trigger temp_e_dens_auditar;

  update public.temp_e_dens
  set fator_correcao = v_fcv
  where id = v_medicao.id;

  alter table public.temp_e_dens enable trigger temp_e_dens_auditar;

  -- Certificados emitidos são imutáveis na aplicação. Esta retificação
  -- excepcional e auditada altera somente os campos derivados do FCV; os
  -- gatilhos de sincronização das movimentações permanecem habilitados.
  alter table public.ordens_analises
    disable trigger ordens_analises_validar_integridade_estoque;

  update public.ordens_analises a
  set fator_correcao = v_fcv,
      densidade_20c = v_medicao.densidade_20c,
      origem_20c = round(a.origem_ambiente * v_fcv),
      componentes_estoque = (
        select jsonb_agg(
          jsonb_set(
            jsonb_set(item, '{fator_correcao}', to_jsonb(v_fcv), true),
            '{volume_20}',
            to_jsonb(round((item->>'volume_ambiente')::numeric * v_fcv, 3)),
            true
          )
          order by ordinalidade
        )
        from jsonb_array_elements(a.componentes_estoque) with ordinality as itens(item, ordinalidade)
      )
  where a.status <> 'cancelada'
    and a.medicao_laboratorio_id = v_medicao.id
    and a.componentes_estoque @> jsonb_build_array(
      jsonb_build_object('medicao_laboratorio_id', v_medicao.id)
    );

  alter table public.ordens_analises
    enable trigger ordens_analises_validar_integridade_estoque;

  if not exists (
    select 1
    from public.temp_e_dens m
    join public.retificacoes_medicoes_laboratoriais r on r.medicao_id = m.id
    where m.id = v_medicao.id
      and m.fator_correcao = 0.9861
      and to_jsonb(m) = r.registro_posterior
  ) then
    raise exception 'A medição retificada não coincide com o registro auditado.';
  end if;

  if exists (
    select 1
    from public.ordens_analises a
    where a.status <> 'cancelada'
      and a.medicao_laboratorio_id = v_medicao.id
      and (
        a.fator_correcao is distinct from v_fcv
        or a.origem_20c is distinct from round(a.origem_ambiente * v_fcv)
        or exists (
          select 1
          from jsonb_array_elements(a.componentes_estoque) item
          where (item->>'fator_correcao')::numeric is distinct from v_fcv
            or (item->>'volume_20')::numeric is distinct from
              round((item->>'volume_ambiente')::numeric * v_fcv, 3)
        )
      )
  ) then
    raise exception 'Um ou mais certificados não foram recalculados corretamente.';
  end if;
exception
  when others then
    -- DDL transacional restaura o estado do gatilho no rollback, mas esta
    -- tentativa mantém a sessão segura caso o erro seja capturado externamente.
    begin
      alter table public.temp_e_dens enable trigger temp_e_dens_auditar;
    exception when others then null;
    end;
    begin
      alter table public.ordens_analises
        enable trigger ordens_analises_validar_integridade_estoque;
    exception when others then null;
    end;
    raise;
end;
$$;

notify pgrst, 'reload schema';
