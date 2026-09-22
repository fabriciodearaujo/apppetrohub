-- O CACL de Janaúba segue a planilha operacional homologada pela base.
-- Esta regra é exclusiva da medição física dos tanques e não altera
-- certificados, análises de caminhão ou conversões de carga/descarga.

alter table public.produtos
  add column if not exists coeficiente_expansao_cacl numeric;

comment on column public.produtos.coeficiente_expansao_cacl is
  'Coeficiente da fórmula operacional oficial do CACL: 1 / (1 + ((temperatura do tanque - 20) * coeficiente)).';

update public.produtos
set coeficiente_expansao_cacl = case
  when id = '54ed30c0-f7d1-4fa5-89e2-9bfe02c4070f'::uuid then 0.0011025
  when id in (
    '78184461-f3b5-4a06-8f12-ff5741771291'::uuid,
    'a3d7084a-d269-4f53-9981-2121beb2b327'::uuid,
    '11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid,
    'df7a6ca3-3dd2-4116-be57-003f50c34f93'::uuid,
    '9b136a41-bcab-45e8-a59d-6c3250176715'::uuid
  ) then 0.0008006
  else coeficiente_expansao_cacl
end;

alter table public.produtos
  drop constraint if exists produtos_coeficiente_expansao_cacl_check;
alter table public.produtos
  add constraint produtos_coeficiente_expansao_cacl_check
  check (coeficiente_expansao_cacl is null or coeficiente_expansao_cacl > 0);

create or replace function public.calcular_fcv_cacl(
  p_produto_id uuid,
  p_temperatura_tanque numeric
)
returns table (fcv numeric, coeficiente numeric)
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_coeficiente numeric;
begin
  if p_temperatura_tanque is null then
    raise exception 'Informe a temperatura do tanque.';
  end if;

  select p.coeficiente_expansao_cacl into v_coeficiente
  from public.produtos p
  where p.id = p_produto_id and p.ativo;

  if v_coeficiente is null then
    raise exception 'O produto não possui coeficiente oficial configurado para o CACL.';
  end if;

  return query select
    round(1 / (1 + ((p_temperatura_tanque - 20) * v_coeficiente)), 4),
    v_coeficiente;
end;
$$;

revoke all on function public.calcular_fcv_cacl(uuid, numeric) from public;
grant execute on function public.calcular_fcv_cacl(uuid, numeric) to authenticated;

create or replace function public.normalizar_calculo_oficial_cacl()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_fcv numeric;
begin
  if new.produto_id is null then return new; end if;

  if new.temperatura_tanque_inicial is not null then
    select c.fcv into v_fcv
    from public.calcular_fcv_cacl(new.produto_id, new.temperatura_tanque_inicial) c;
    new.fator_correcao_inicial := v_fcv;
    if new.volume_ambiente_inicial is not null then
      new.volume_20_inicial := round(round(new.volume_ambiente_inicial) * v_fcv);
    end if;
  end if;

  if new.temperatura_tanque_final is not null then
    select c.fcv into v_fcv
    from public.calcular_fcv_cacl(new.produto_id, new.temperatura_tanque_final) c;
    new.fator_correcao_final := v_fcv;
    if new.volume_ambiente_final is not null then
      new.volume_20_final := round(round(new.volume_ambiente_final) * v_fcv);
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists cacl_normalizar_calculo_oficial on public.cacl;
create trigger cacl_normalizar_calculo_oficial
before insert or update of produto_id,
  temperatura_tanque_inicial, volume_ambiente_inicial,
  temperatura_tanque_final, volume_ambiente_final
on public.cacl
for each row execute function public.normalizar_calculo_oficial_cacl();

-- Reprocessa somente os CACLs administrativos de 21/09/2026. As
-- movimentações operacionais permanecem intactas; apenas os dois ajustes
-- conciliatórios vinculados a cada CACL são reconstruídos.
do $$
declare
  v_id uuid;
  v_ids constant uuid[] := array[
    '76000001-2026-4921-8000-000000000001'::uuid,
    '76000002-2026-4921-8000-000000000002'::uuid,
    '76000003-2026-4921-8000-000000000003'::uuid,
    '76000004-2026-4921-8000-000000000004'::uuid,
    '76000005-2026-4921-8000-000000000005'::uuid,
    '76000006-2026-4921-8000-000000000006'::uuid
  ];
begin
  if (select count(*) from public.cacl where id = any(v_ids) and status = 'emitido') <> 6 then
    raise exception 'Reprocessamento cancelado: os seis CACLs de 21/09/2026 não estão emitidos.';
  end if;

  if exists (
    select 1 from public.cacl posterior
    where posterior.tanque_id in (select tanque_id from public.cacl where id = any(v_ids))
      and posterior.data > date '2026-09-21'
      and posterior.status = 'emitido'
  ) then
    raise exception 'Reprocessamento cancelado: existe CACL posterior emitido.';
  end if;

  delete from public.movimentacoes_tanque where cacl_id = any(v_ids);

  update public.cacl
  set status = 'pendente',
      -- Inclui as colunas monitoradas para que o trigger recalcule FCV e
      -- volumes a 20 °C conforme a regra recém-instalada.
      volume_ambiente_inicial = volume_ambiente_inicial,
      volume_ambiente_final = volume_ambiente_final,
      total_entradas = null, total_saidas = null,
      estoque_final_calculado = null, sobra_perda = null,
      resultado_dia_ambiente = null, resultado_dia_20 = null,
      estoque_fechamento_esperado_ambiente = null,
      estoque_fechamento_esperado_20 = null,
      entradas_dia_20 = null, saidas_dia_20 = null
  where id = any(v_ids);

  foreach v_id in array v_ids loop
    perform * from public.emitir_cacl_reconciliado(v_id);
  end loop;

  if exists (
    select 1
    from public.cacl c
    where c.id = any(v_ids)
      and round(c.resultado_dia_20) is distinct from case c.tanque_id
        when 'e15913b4-0f64-4fba-a53e-d6ebdaf50f19'::uuid then 108
        when '3f0d5ac9-f295-4246-ab2e-b3b28121caad'::uuid then -163
        when '96488353-60b7-4595-b614-04547b7a1449'::uuid then 168
        when 'dbd6ada7-130a-4d75-b1c9-0f767ac7c440'::uuid then 339
        when 'be05eed1-0817-49b8-ae6f-08470c341fcf'::uuid then -114
        when '6d850214-37cb-418e-9a69-cbd4b7557a8f'::uuid then -27
      end
  ) then
    raise exception 'Reprocessamento cancelado: o resultado não coincide com a planilha oficial.';
  end if;
end;
$$;

notify pgrst, 'reload schema';
