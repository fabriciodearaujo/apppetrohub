-- Consolida as saídas do período do CACL pelo método da planilha oficial.
--
-- Os certificados e suas análises permanecem imutáveis. No fechamento do
-- CACL, o livro físico passa a usar uma única temperatura média diária e um
-- único FCV por produto/tanque. A diferença é rateada entre os lançamentos
-- existentes, sem criar movimentações operacionais fictícias.

alter table public.produtos
  add column if not exists coeficiente_expansao_saida numeric,
  add column if not exists metodo_media_temperatura_saida text not null default 'todas_medicoes';

comment on column public.produtos.coeficiente_expansao_saida is
  'Coeficiente da planilha oficial para converter o total diário de saídas: 1 / (1 + ((temperatura média - 20) * coeficiente)).';
comment on column public.produtos.metodo_media_temperatura_saida is
  'todas_medicoes: média de todas as leituras dos produtos comerciais de origem; media_por_produto: média das médias diárias por produto comercial.';

update public.produtos
set
  coeficiente_expansao_saida = case id
    when 'a3d7084a-d269-4f53-9981-2121beb2b327'::uuid then 0.0011025 -- Gasolina A
    when '78184461-f3b5-4a06-8f12-ff5741771291'::uuid then 0.001122  -- AEAC
    when '54ed30c0-f7d1-4fa5-89e2-9bfe02c4070f'::uuid then 0.001118  -- AEHC
    when '11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid then 0.0008006 -- B100
    when 'df7a6ca3-3dd2-4116-be57-003f50c34f93'::uuid then 0.0008006 -- S-500 A
    when '9b136a41-bcab-45e8-a59d-6c3250176715'::uuid then 0.0008006 -- S-10 A
    else coeficiente_expansao_saida
  end,
  metodo_media_temperatura_saida = case
    when id = '11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid then 'media_por_produto'
    else metodo_media_temperatura_saida
  end;

alter table public.produtos
  drop constraint if exists produtos_coeficiente_expansao_saida_check,
  drop constraint if exists produtos_metodo_media_temperatura_saida_check;
alter table public.produtos
  add constraint produtos_coeficiente_expansao_saida_check
    check (coeficiente_expansao_saida is null or coeficiente_expansao_saida > 0),
  add constraint produtos_metodo_media_temperatura_saida_check
    check (metodo_media_temperatura_saida in ('todas_medicoes', 'media_por_produto'));

create table if not exists public.fechamentos_conversao_saida (
  id uuid primary key default gen_random_uuid(),
  cacl_id uuid not null references public.cacl (id) on delete restrict,
  terminal_id uuid not null references public.terminais (id) on delete restrict,
  tanque_id uuid not null references public.tanques (id) on delete restrict,
  produto_id uuid not null references public.produtos (id) on delete restrict,
  data date not null,
  periodo_inicio timestamptz not null,
  periodo_fim timestamptz not null,
  temperatura_media numeric not null,
  coeficiente numeric not null,
  fator_correcao numeric not null,
  total_ambiente numeric not null,
  total_20_anterior numeric not null,
  total_20_oficial numeric not null,
  quantidade_movimentacoes integer not null,
  produtos_fonte uuid[] not null,
  medicoes_fonte uuid[] not null,
  metodo_media text not null,
  created_at timestamptz not null default now(),
  unique (cacl_id)
);

create index if not exists fechamentos_conversao_saida_terminal_data_idx
  on public.fechamentos_conversao_saida (terminal_id, data);
create index if not exists fechamentos_conversao_saida_tanque_data_idx
  on public.fechamentos_conversao_saida (tanque_id, data);

alter table public.fechamentos_conversao_saida enable row level security;

drop policy if exists "fechamentos_conversao_saida_select" on public.fechamentos_conversao_saida;
create policy "fechamentos_conversao_saida_select"
on public.fechamentos_conversao_saida
for select to authenticated
using (public.usuario_ativo() and public.escopo_terminal(terminal_id));

comment on table public.fechamentos_conversao_saida is
  'Memória auditável da conversão consolidada das saídas realizada ao emitir cada CACL.';

create or replace function public.reconciliar_saidas_diarias_oficiais(p_cacl_id uuid)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cacl public.cacl%rowtype;
  v_coeficiente numeric;
  v_metodo text;
  v_inicio timestamptz;
  v_fim timestamptz;
  v_fontes uuid[];
  v_medicoes uuid[];
  v_temperatura_media numeric;
  v_fcv numeric;
  v_total_ambiente numeric := 0;
  v_total_20_anterior numeric := 0;
  v_total_20_oficial numeric := 0;
  v_total_20_atual numeric := 0;
  v_quantidade integer := 0;
  v_chave text;
  v_fechamento public.fechamentos_conversao_saida%rowtype;
begin
  if current_setting('petrohub.cacl', true) is distinct from p_cacl_id::text then
    raise exception 'A conversão diária das saídas só pode ocorrer durante a emissão do CACL.';
  end if;

  select * into v_cacl
  from public.cacl
  where id = p_cacl_id
  for update;

  if not found then raise exception 'CACL não encontrado.'; end if;
  if v_cacl.status not in ('pendente', 'aguardando') then
    raise exception 'Somente um CACL pendente pode consolidar as saídas do período.';
  end if;
  if v_cacl.tanque_id is null or v_cacl.terminal_id is null or v_cacl.produto_id is null
    or v_cacl.horario_inicial is null or v_cacl.horario_final is null then
    raise exception 'O CACL não possui tanque, terminal, produto ou horários completos.';
  end if;

  v_inicio := (v_cacl.data + v_cacl.horario_inicial) at time zone 'America/Sao_Paulo';
  v_fim := (v_cacl.data + v_cacl.horario_final) at time zone 'America/Sao_Paulo';

  select
    coalesce(sum(mt.saida_amb), 0),
    coalesce(sum(mt.saida_vinte), 0),
    count(*)::integer
  into v_total_ambiente, v_total_20_anterior, v_quantidade
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and mt.data_mov > v_inicio
    and mt.data_mov <= v_fim
    and mt.cacl_id is null
    and mt.saida_amb > 0;

  -- Sem saída ambiente não há total diário a converter.
  if v_total_ambiente <= 0 then return 0; end if;

  select * into v_fechamento
  from public.fechamentos_conversao_saida f
  where f.cacl_id = p_cacl_id;

  if found then
    select coalesce(sum(mt.saida_vinte), 0)
    into v_total_20_atual
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_cacl.tanque_id
      and mt.data_mov > v_inicio
      and mt.data_mov <= v_fim
      and mt.cacl_id is null
      and mt.saida_amb > 0;

    if v_total_20_atual is distinct from v_fechamento.total_20_oficial then
      raise exception 'As saídas deste CACL foram alteradas depois da consolidação oficial.';
    end if;
    return v_fechamento.total_20_oficial;
  end if;

  select p.coeficiente_expansao_saida, p.metodo_media_temperatura_saida
  into v_coeficiente, v_metodo
  from public.produtos p
  where p.id = v_cacl.produto_id and p.ativo;

  if v_coeficiente is null then
    raise exception 'O produto não possui coeficiente configurado para a conversão diária das saídas.';
  end if;

  -- Para bases com componentes separados, a temperatura de cada corrente
  -- física vem dos produtos comerciais que a consomem. Para produto puro
  -- vendido diretamente, a fonte é o próprio produto.
  select array_agg(f.produto_id order by f.produto_id)
  into v_fontes
  from (
    select distinct c.produto_id
    from public.produto_composicoes c
    join public.produto_composicao_itens i on i.composicao_id = c.id
    where i.componente_produto_id = v_cacl.produto_id
      and c.ativo
      and c.vigencia_inicio <= v_cacl.data
      and (c.vigencia_fim is null or c.vigencia_fim >= v_cacl.data)
  ) f;

  if coalesce(cardinality(v_fontes), 0) = 0 then
    v_fontes := array[v_cacl.produto_id];
  end if;

  select array_agg(m.id order by m.data_hora_medicao, m.id)
  into v_medicoes
  from public.temp_e_dens m
  where m.terminal_id = v_cacl.terminal_id
    and m.produto_id = any(v_fontes)
    and m.escopo = 'horaria'
    and m.etapa = 'origem'
    and m.status = 'aprovada'
    and m.temp_ct > 0
    and (m.data_hora_medicao at time zone 'America/Sao_Paulo')::date = v_cacl.data;

  if coalesce(cardinality(v_medicoes), 0) = 0 then
    raise exception 'Nenhuma medição horária aprovada foi encontrada para calcular a temperatura média diária de saída.';
  end if;

  if v_metodo = 'media_por_produto' then
    -- A planilha calcula B100 pela média das médias de S-500 B e S-10 B,
    -- dando o mesmo peso a cada família de diesel que teve leitura no dia.
    select round(avg(s.media_produto), 1)
    into v_temperatura_media
    from (
      select round(avg(m.temp_ct), 1) as media_produto
      from public.temp_e_dens m
      where m.id = any(v_medicoes)
      group by m.produto_id
    ) s;
  else
    select round(avg(m.temp_ct), 1)
    into v_temperatura_media
    from public.temp_e_dens m
    where m.id = any(v_medicoes);
  end if;

  v_fcv := 1 / (1 + ((v_temperatura_media - 20) * v_coeficiente));
  v_total_20_oficial := round(v_total_ambiente * v_fcv);
  v_chave := 'cacl-saidas-oficiais-' || p_cacl_id::text;

  with base as (
    select
      mt.id,
      mt.saida_vinte as valor_anterior,
      round(mt.saida_amb * v_total_20_oficial / v_total_ambiente, 3) as valor_preliminar,
      row_number() over (order by mt.data_mov desc, mt.id desc) as ordem_residuo
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_cacl.tanque_id
      and mt.data_mov > v_inicio
      and mt.data_mov <= v_fim
      and mt.cacl_id is null
      and mt.saida_amb > 0
  ), calculado as (
    select
      id,
      valor_anterior,
      case
        when ordem_residuo = 1 then
          valor_preliminar + v_total_20_oficial - sum(valor_preliminar) over ()
        else valor_preliminar
      end as valor_corrigido
    from base
  )
  insert into public.movimentacoes_tanque_correcoes (
    chave_correcao, movimentacao_tanque_id, campo,
    valor_anterior, valor_corrigido, motivo, detalhes
  )
  select
    v_chave,
    c.id,
    'saida_vinte',
    c.valor_anterior,
    c.valor_corrigido,
    'Conversão consolidada pelo método oficial da planilha no fechamento do CACL',
    jsonb_build_object(
      'cacl_id', p_cacl_id,
      'data', v_cacl.data,
      'temperatura_media', v_temperatura_media,
      'coeficiente', v_coeficiente,
      'fator_correcao', v_fcv,
      'total_ambiente', v_total_ambiente,
      'total_20_anterior', v_total_20_anterior,
      'total_20_oficial', v_total_20_oficial,
      'criterio', 'rateio proporcional ao volume ambiente, com residual na última linha'
    )
  from calculado c
  where c.valor_anterior is distinct from c.valor_corrigido;

  update public.movimentacoes_tanque mt
  set saida_vinte = a.valor_corrigido
  from public.movimentacoes_tanque_correcoes a
  where a.chave_correcao = v_chave
    and a.campo = 'saida_vinte'
    and a.movimentacao_tanque_id = mt.id;

  select coalesce(sum(mt.saida_vinte), 0)
  into v_total_20_atual
  from public.movimentacoes_tanque mt
  where mt.tanque_id = v_cacl.tanque_id
    and mt.data_mov > v_inicio
    and mt.data_mov <= v_fim
    and mt.cacl_id is null
    and mt.saida_amb > 0;

  if v_total_20_atual is distinct from v_total_20_oficial then
    raise exception 'Falha ao consolidar as saídas do CACL. Obtido: % L; esperado: % L.',
      v_total_20_atual, v_total_20_oficial;
  end if;

  insert into public.fechamentos_conversao_saida (
    cacl_id, terminal_id, tanque_id, produto_id, data,
    periodo_inicio, periodo_fim, temperatura_media, coeficiente,
    fator_correcao, total_ambiente, total_20_anterior, total_20_oficial,
    quantidade_movimentacoes, produtos_fonte, medicoes_fonte, metodo_media
  ) values (
    p_cacl_id, v_cacl.terminal_id, v_cacl.tanque_id, v_cacl.produto_id, v_cacl.data,
    v_inicio, v_fim, v_temperatura_media, v_coeficiente,
    v_fcv, v_total_ambiente, v_total_20_anterior, v_total_20_oficial,
    v_quantidade, v_fontes, v_medicoes, v_metodo
  );

  return v_total_20_oficial;
end;
$$;

revoke all on function public.reconciliar_saidas_diarias_oficiais(uuid) from public;
grant execute on function public.reconciliar_saidas_diarias_oficiais(uuid) to authenticated;

-- Mantém toda a implementação atual do CACL. A única etapa nova acontece
-- antes dela, depois que o contexto protegido do CACL já foi configurado.
create or replace function public.emitir_cacl_reconciliado(p_cacl_id uuid)
returns table (
  ajuste_ambiente numeric,
  ajuste_vinte numeric,
  estoque_esperado_ambiente numeric,
  estoque_esperado_vinte numeric
)
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform set_config('petrohub.cacl', p_cacl_id::text, true);
  perform public.reconciliar_saidas_diarias_oficiais(p_cacl_id);
  return query
  select * from public.emitir_cacl_reconciliado_impl(p_cacl_id);
end;
$$;

revoke all on function public.emitir_cacl_reconciliado(uuid) from public;
grant execute on function public.emitir_cacl_reconciliado(uuid) to authenticated;

notify pgrst, 'reload schema';
