-- Importa as seis tabelas oficiais de arqueação da base de Janaúba.
-- Fontes: certificados INMETRO 0.045.950 a 0.045.955 e a planilha
-- "Banco de Dados - Petroserra.xlsx". Os pontos são armazenados por
-- centímetro; a consulta aplica a interpolação oficial arredondada por mm.

alter table public.tabelas_arqueacao
  add column if not exists modo_interpolacao text not null default 'linear';

alter table public.tabelas_arqueacao
  drop constraint if exists tabelas_arqueacao_modo_interpolacao_check;

alter table public.tabelas_arqueacao
  add constraint tabelas_arqueacao_modo_interpolacao_check
  check (modo_interpolacao in ('linear', 'inmetro_mm'));

drop function if exists public.salvar_tabela_arqueacao(
  uuid, uuid, text, date, date, text, boolean, boolean, text, jsonb
);

create or replace function public.salvar_tabela_arqueacao(
  p_tabela_id uuid,
  p_tanque_id uuid,
  p_codigo_certificado text,
  p_data_emissao date,
  p_data_validade date,
  p_unidade_origem text,
  p_permite_interpolacao boolean,
  p_modo_interpolacao text,
  p_ativa boolean,
  p_observacoes text,
  p_pontos jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_versao integer;
  v_terminal_id uuid;
begin
  if not public.usuario_ativo()
    or not public.pode_escrever_tabela('tabelas_arqueacao')
    or not public.pode_escrever_tabela('pontos_arqueacao') then
    raise exception 'Usuário sem permissão para cadastrar tabelas de arqueação.';
  end if;

  select terminal_id into v_terminal_id
  from public.tanques
  where id = p_tanque_id;

  if not found or not public.escopo_terminal(v_terminal_id) then
    raise exception 'Tanque não encontrado ou fora do terminal permitido.';
  end if;

  if p_unidade_origem not in ('mm', 'cm') then
    raise exception 'A unidade da altura deve ser mm ou cm.';
  end if;

  if p_modo_interpolacao not in ('linear', 'inmetro_mm') then
    raise exception 'Modo de interpolação inválido.';
  end if;

  if p_data_validade is not null and p_data_emissao is not null
    and p_data_validade < p_data_emissao then
    raise exception 'A validade não pode ser anterior à emissão.';
  end if;

  if p_pontos is null or jsonb_typeof(p_pontos) <> 'array'
    or jsonb_array_length(p_pontos) < 2 then
    raise exception 'Informe pelo menos dois pontos de arqueação.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    where p.altura_mm is null or p.volume_l is null
      or p.altura_mm < 0 or p.volume_l < 0
  ) then
    raise exception 'Todos os pontos devem ter altura e volume válidos.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    group by p.altura_mm
    having count(*) > 1
  ) then
    raise exception 'Existem alturas duplicadas na tabela.';
  end if;

  if exists (
    select 1
    from (
      select
        p.altura_mm,
        p.volume_l,
        lag(p.volume_l) over (order by p.altura_mm) as volume_anterior
      from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
    ) ordenados
    where volume_anterior is not null and volume_l < volume_anterior
  ) then
    raise exception 'O volume não pode diminuir quando a altura aumenta.';
  end if;

  if p_tabela_id is null then
    select coalesce(max(versao), 0) + 1 into v_versao
    from public.tabelas_arqueacao
    where tanque_id = p_tanque_id;

    if p_ativa then
      update public.tabelas_arqueacao
      set ativa = false
      where tanque_id = p_tanque_id and ativa;
    end if;

    insert into public.tabelas_arqueacao (
      tanque_id, versao, codigo_certificado, data_emissao, data_validade,
      unidade_origem, permite_interpolacao, modo_interpolacao, ativa,
      observacoes, created_by
    ) values (
      p_tanque_id, v_versao, nullif(trim(p_codigo_certificado), ''),
      p_data_emissao, p_data_validade, p_unidade_origem,
      coalesce(p_permite_interpolacao, true), p_modo_interpolacao,
      coalesce(p_ativa, true), nullif(trim(p_observacoes), ''), auth.uid()
    ) returning id into v_id;
  else
    select id into v_id
    from public.tabelas_arqueacao
    where id = p_tabela_id and tanque_id = p_tanque_id
    for update;

    if not found then
      raise exception 'Tabela de arqueação não encontrada para este tanque.';
    end if;

    if p_ativa then
      update public.tabelas_arqueacao
      set ativa = false
      where tanque_id = p_tanque_id and ativa and id <> v_id;
    end if;

    update public.tabelas_arqueacao
    set codigo_certificado = nullif(trim(p_codigo_certificado), ''),
        data_emissao = p_data_emissao,
        data_validade = p_data_validade,
        unidade_origem = p_unidade_origem,
        permite_interpolacao = coalesce(p_permite_interpolacao, true),
        modo_interpolacao = p_modo_interpolacao,
        ativa = coalesce(p_ativa, false),
        observacoes = nullif(trim(p_observacoes), '')
    where id = v_id;

    delete from public.pontos_arqueacao where tabela_id = v_id;
  end if;

  insert into public.pontos_arqueacao (tabela_id, altura_mm, volume_l)
  select v_id, p.altura_mm, p.volume_l
  from jsonb_to_recordset(p_pontos) as p(altura_mm numeric, volume_l numeric)
  order by p.altura_mm;

  return v_id;
end;
$$;

create or replace function public.consultar_volume_arqueacao(
  p_tanque_id uuid,
  p_altura_mm numeric
)
returns table (
  tabela_id uuid,
  versao integer,
  altura_inferior_mm numeric,
  altura_superior_mm numeric,
  volume_l numeric,
  exato boolean,
  interpolado boolean
)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_tabela public.tabelas_arqueacao%rowtype;
  v_inferior public.pontos_arqueacao%rowtype;
  v_superior public.pontos_arqueacao%rowtype;
  v_exato public.pontos_arqueacao%rowtype;
  v_incremento numeric;
begin
  if p_altura_mm is null or p_altura_mm < 0 then
    raise exception 'Informe uma altura válida em milímetros.';
  end if;

  select * into v_tabela
  from public.tabelas_arqueacao ta
  where ta.tanque_id = p_tanque_id and ta.ativa
  order by ta.versao desc
  limit 1;

  if not found then
    raise exception 'O tanque não possui tabela de arqueação ativa.';
  end if;

  select * into v_exato
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm = p_altura_mm;

  if found then
    return query select v_tabela.id, v_tabela.versao,
      v_exato.altura_mm, v_exato.altura_mm, v_exato.volume_l, true, false;
    return;
  end if;

  if not v_tabela.permite_interpolacao then
    raise exception 'A altura não existe na tabela e a interpolação está desativada.';
  end if;

  if v_tabela.modo_interpolacao = 'inmetro_mm'
    and p_altura_mm <> trunc(p_altura_mm) then
    raise exception 'A tabela oficial aceita altura em milímetros inteiros.';
  end if;

  select * into v_inferior
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm < p_altura_mm
  order by pa.altura_mm desc limit 1;

  select * into v_superior
  from public.pontos_arqueacao pa
  where pa.tabela_id = v_tabela.id and pa.altura_mm > p_altura_mm
  order by pa.altura_mm asc limit 1;

  if v_inferior.id is null or v_superior.id is null then
    raise exception 'Altura fora do intervalo coberto pela tabela de arqueação.';
  end if;

  v_incremento :=
    (v_superior.volume_l - v_inferior.volume_l)
    * (p_altura_mm - v_inferior.altura_mm)
    / (v_superior.altura_mm - v_inferior.altura_mm);

  return query select
    v_tabela.id,
    v_tabela.versao,
    v_inferior.altura_mm,
    v_superior.altura_mm,
    case
      when v_tabela.modo_interpolacao = 'inmetro_mm'
        then round(v_inferior.volume_l + round(v_incremento), 3)
      else round(v_inferior.volume_l + v_incremento, 3)
    end,
    false,
    true;
end;
$$;

revoke all on function public.salvar_tabela_arqueacao(
  uuid, uuid, text, date, date, text, boolean, text, boolean, text, jsonb
) from public;
grant execute on function public.salvar_tabela_arqueacao(
  uuid, uuid, text, date, date, text, boolean, text, boolean, text, jsonb
) to authenticated;

-- Identificadores fixos tornam a importação auditável e idempotente.
do $$
declare
  v_faltantes text;
begin
  select string_agg(ref, ', ' order by ref) into v_faltantes
  from (values ('TQ-01'), ('TQ-02'), ('TQ-03'), ('TQ-04'), ('TQ-05'), ('TQ-06')) esperado(ref)
  where not exists (
    select 1 from public.tanques t where upper(t.referencia) = esperado.ref
  );

  if v_faltantes is not null then
    raise exception 'Importação cancelada. Tanques não encontrados: %', v_faltantes;
  end if;
end;
$$;

update public.tabelas_arqueacao ta
set ativa = false
from public.tanques t
where t.id = ta.tanque_id
  and upper(t.referencia) in ('TQ-01', 'TQ-02', 'TQ-03', 'TQ-04', 'TQ-05', 'TQ-06')
  and ta.id not in (
    'a4500001-2024-4595-0000-000000000001'::uuid,
    'a4500002-2024-4595-0000-000000000002'::uuid,
    'a4500003-2024-4595-0000-000000000003'::uuid,
    'a4500004-2024-4595-0000-000000000004'::uuid,
    'a4500005-2024-4595-0000-000000000005'::uuid,
    'a4500006-2024-4595-0000-000000000006'::uuid
  );

with fontes(id, referencia, certificado) as (
  values
    ('a4500001-2024-4595-0000-000000000001'::uuid, 'TQ-01', '0.045.950'),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 'TQ-02', '0.045.951'),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 'TQ-03', '0.045.952'),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 'TQ-04', '0.045.953'),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 'TQ-05', '0.045.954'),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 'TQ-06', '0.045.955')
), preparados as (
  select
    f.*,
    t.id as tanque_id,
    coalesce((select max(ta.versao) from public.tabelas_arqueacao ta where ta.tanque_id = t.id), 0) + 1 as versao
  from fontes f
  join public.tanques t on upper(t.referencia) = f.referencia
)
insert into public.tabelas_arqueacao (
  id, tanque_id, versao, codigo_certificado, data_emissao, data_validade,
  unidade_origem, permite_interpolacao, modo_interpolacao, ativa,
  observacoes, created_by
)
select
  p.id, p.tanque_id, p.versao, p.certificado,
  date '2024-09-03', date '2034-09-03', 'cm', true, 'inmetro_mm', true,
  'Importada da planilha Banco de Dados - Petroserra.xlsx e validada pelo certificado INMETRO do tanque.',
  null
from preparados p
on conflict (id) do update set
  tanque_id = excluded.tanque_id,
  codigo_certificado = excluded.codigo_certificado,
  data_emissao = excluded.data_emissao,
  data_validade = excluded.data_validade,
  unidade_origem = excluded.unidade_origem,
  permite_interpolacao = excluded.permite_interpolacao,
  modo_interpolacao = excluded.modo_interpolacao,
  ativa = excluded.ativa,
  observacoes = excluded.observacoes;

delete from public.pontos_arqueacao
where tabela_id in (
  'a4500001-2024-4595-0000-000000000001'::uuid,
  'a4500002-2024-4595-0000-000000000002'::uuid,
  'a4500003-2024-4595-0000-000000000003'::uuid,
  'a4500004-2024-4595-0000-000000000004'::uuid,
  'a4500005-2024-4595-0000-000000000005'::uuid,
  'a4500006-2024-4595-0000-000000000006'::uuid
);

with segmentos(tabela_id, ordem, inicio_cm, fim_cm, volume_base, fator_l_cm) as (
  values
    ('a4500001-2024-4595-0000-000000000001'::uuid, 1, 0, 40, 1529.00, 263.85),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 2, 40, 100, 12083.00, 264.65),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 3, 100, 238, 27962.00, 263.85),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 4, 238, 482, 64373.30, 263.69),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 5, 482, 728, 128713.66, 263.71),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 6, 728, 973, 193586.32, 263.55),
    ('a4500001-2024-4595-0000-000000000001'::uuid, 7, 973, 1219, 258156.07, 263.39),

    ('a4500002-2024-4595-0000-000000000002'::uuid, 1, 0, 40, 1623.00, 263.76),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 2, 40, 100, 12173.40, 264.56),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 3, 100, 239, 28047.00, 263.76),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 4, 239, 483, 64709.64, 263.78),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 5, 483, 729, 129071.96, 263.53),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 6, 729, 974, 193900.34, 263.55),
    ('a4500002-2024-4595-0000-000000000002'::uuid, 7, 974, 1220, 258470.09, 263.39),

    ('a4500003-2024-4595-0000-000000000003'::uuid, 1, 0, 40, 1465.00, 263.76),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 2, 40, 100, 12015.40, 264.56),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 3, 100, 239, 27889.00, 263.76),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 4, 239, 483, 64551.64, 263.69),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 5, 483, 729, 128892.00, 263.71),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 6, 729, 974, 193764.66, 263.55),
    ('a4500003-2024-4595-0000-000000000003'::uuid, 7, 974, 1219, 258334.41, 263.38),

    ('a4500004-2024-4595-0000-000000000004'::uuid, 1, 0, 39, 1847.00, 263.76),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 2, 39, 99, 12133.64, 264.56),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 3, 99, 237, 28007.24, 263.76),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 4, 237, 482, 64406.12, 263.87),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 5, 482, 727, 129054.27, 263.71),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 6, 727, 973, 193663.22, 263.56),
    ('a4500004-2024-4595-0000-000000000004'::uuid, 7, 973, 1217, 258498.98, 263.40),

    ('a4500005-2024-4595-0000-000000000005'::uuid, 1, 0, 40, 1692.00, 263.67),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 2, 40, 100, 12238.80, 264.47),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 3, 100, 238, 28107.00, 263.67),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 4, 238, 483, 64493.46, 263.87),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 5, 483, 729, 129141.61, 263.71),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 6, 729, 974, 194014.27, 263.55),
    ('a4500005-2024-4595-0000-000000000005'::uuid, 7, 974, 1219, 258584.02, 263.39),

    ('a4500006-2024-4595-0000-000000000006'::uuid, 1, 0, 40, 1795.00, 263.67),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 2, 40, 100, 12341.80, 264.47),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 3, 100, 238, 28210.00, 263.67),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 4, 238, 483, 64596.46, 263.87),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 5, 483, 728, 129244.61, 263.71),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 6, 728, 974, 193853.56, 263.55),
    ('a4500006-2024-4595-0000-000000000006'::uuid, 7, 974, 1220, 258686.86, 263.39)
), pontos as (
  select
    s.tabela_id,
    altura_cm * 10::numeric as altura_mm,
    round(s.volume_base + (altura_cm - s.inicio_cm) * s.fator_l_cm, 3) as volume_l
  from segmentos s
  cross join lateral generate_series(
    s.inicio_cm,
    s.fim_cm - case when s.ordem < 7 then 1 else 0 end
  ) altura_cm
)
insert into public.pontos_arqueacao (tabela_id, altura_mm, volume_l)
select tabela_id, altura_mm, volume_l
from pontos
order by tabela_id, altura_mm;

-- A migration só conclui se contagem e extremos coincidirem com a planilha.
do $$
declare
  v_erros integer;
begin
  with esperado(tabela_id, quantidade, altura_final_mm, volume_inicial, volume_final) as (
    values
      ('a4500001-2024-4595-0000-000000000001'::uuid, 1220, 12190, 1529.00, 322950.01),
      ('a4500002-2024-4595-0000-000000000002'::uuid, 1221, 12200, 1623.00, 323264.03),
      ('a4500003-2024-4595-0000-000000000003'::uuid, 1220, 12190, 1465.00, 322862.51),
      ('a4500004-2024-4595-0000-000000000004'::uuid, 1218, 12170, 1847.00, 322768.58),
      ('a4500005-2024-4595-0000-000000000005'::uuid, 1220, 12190, 1692.00, 323114.57),
      ('a4500006-2024-4595-0000-000000000006'::uuid, 1221, 12200, 1795.00, 323480.80)
  ), apurado as (
    select
      pa.tabela_id,
      count(*)::integer as quantidade,
      max(pa.altura_mm) as altura_final_mm,
      min(pa.volume_l) filter (where pa.altura_mm = 0) as volume_inicial,
      max(pa.volume_l) as volume_final
    from public.pontos_arqueacao pa
    where pa.tabela_id in (select tabela_id from esperado)
    group by pa.tabela_id
  )
  select count(*) into v_erros
  from esperado e
  left join apurado a on a.tabela_id = e.tabela_id
  where a.quantidade is distinct from e.quantidade
     or a.altura_final_mm is distinct from e.altura_final_mm
     or round(a.volume_inicial, 2) is distinct from e.volume_inicial
     or round(a.volume_final, 2) is distinct from e.volume_final;

  if v_erros <> 0 then
    raise exception 'Importação das arqueações cancelada: % tabela(s) divergiram da fonte.', v_erros;
  end if;
end;
$$;

comment on column public.tabelas_arqueacao.modo_interpolacao is
  'linear: interpolação decimal; inmetro_mm: acréscimo por mm arredondado conforme tabela do certificado.';
