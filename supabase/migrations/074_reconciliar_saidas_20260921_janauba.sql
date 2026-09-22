-- Reconciliação auditável das saídas a 20 °C de 21/09/2026 em Janaúba.
--
-- Os totais abaixo foram conferidos com o fechamento operacional da base.
-- A correção não cria entradas fictícias e não altera volumes ambiente,
-- ordens, certificados ou vínculos: redistribui somente a saída a 20 °C
-- dentro de cada produto e preserva os valores anteriores para auditoria.

create table if not exists public.movimentacoes_tanque_correcoes (
  id uuid primary key default gen_random_uuid(),
  chave_correcao text not null,
  movimentacao_tanque_id uuid not null references public.movimentacoes_tanque (id) on delete restrict,
  campo text not null,
  valor_anterior numeric not null,
  valor_corrigido numeric not null,
  motivo text not null,
  detalhes jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (chave_correcao, movimentacao_tanque_id, campo)
);

alter table public.movimentacoes_tanque_correcoes enable row level security;

drop policy if exists "movimentacoes_tanque_correcoes_select" on public.movimentacoes_tanque_correcoes;
create policy "movimentacoes_tanque_correcoes_select"
on public.movimentacoes_tanque_correcoes
for select to authenticated
using (true);

do $$
declare
  v_chave constant text := 'janauba-saidas-20c-2026-09-21-v1';
  v_inicio constant timestamptz := '2026-09-21 00:00:00-03';
  v_fim constant timestamptz := '2026-09-22 00:00:00-03';
  v_alvo record;
  v_total_atual numeric;
  v_total_ambiente numeric;
begin
  -- Um fechamento físico posterior já teria absorvido essas diferenças.
  -- Nesse cenário, a migration interrompe em vez de carregar o ajuste duas vezes.
  if exists (
    select 1
    from public.cacl c
    where c.tanque_id in (
      'e15913b4-0f64-4fba-a53e-d6ebdaf50f19'::uuid,
      '3f0d5ac9-f295-4246-ab2e-b3b28121caad'::uuid,
      '96488353-60b7-4595-b614-04547b7a1449'::uuid,
      'dbd6ada7-130a-4d75-b1c9-0f767ac7c440'::uuid,
      'be05eed1-0817-49b8-ae6f-08470c341fcf'::uuid,
      '6d850214-37cb-418e-9a69-cbd4b7557a8f'::uuid
    )
      and c.status <> 'cancelado'
      and c.created_at >= v_fim
  ) then
    raise exception 'A reconciliação de 21/09/2026 não pode ser aplicada após um CACL ativo posterior.';
  end if;

  for v_alvo in
    select *
    from (values
      ('df7a6ca3-3dd2-4116-be57-003f50c34f93'::uuid, 'Diesel A S-500', 6733::numeric, 6730::numeric),
      ('a3d7084a-d269-4f53-9981-2121beb2b327'::uuid, 'Gasolina A',       18860::numeric, 18855::numeric),
      ('78184461-f3b5-4a06-8f12-ff5741771291'::uuid, 'Etanol Anidro',     8876::numeric, 8871::numeric),
      ('54ed30c0-f7d1-4fa5-89e2-9bfe02c4070f'::uuid, 'Etanol Hidratado',   3940::numeric, 3945::numeric),
      ('11a831e8-b145-4180-bf3b-c0c9f6cb06a7'::uuid, 'Biodiesel B100',    14264::numeric, 14254::numeric),
      ('9b136a41-bcab-45e8-a59d-6c3250176715'::uuid, 'Diesel A S-10',     74096::numeric, 74059::numeric)
    ) as alvo(produto_id, produto_nome, total_anterior, total_corrigido)
  loop
    select coalesce(sum(mt.saida_vinte), 0), coalesce(sum(mt.saida_amb), 0)
    into v_total_atual, v_total_ambiente
    from public.movimentacoes_tanque mt
    join public.tanques t on t.id = mt.tanque_id
    join public.terminais te on te.id = t.terminal_id
    where mt.produto_id = v_alvo.produto_id
      and mt.tipo_mov = 'saida'
      and mt.data_mov >= v_inicio
      and mt.data_mov < v_fim
      and upper(te.nome) in ('JANAÚBA', 'JANAUBA');

    -- Permite reaplicar a migration sem duplicar ou deslocar valores.
    if v_total_atual = v_alvo.total_corrigido then
      continue;
    end if;

    if v_total_atual <> v_alvo.total_anterior or v_total_ambiente <= 0 then
      raise exception
        'Totais de % divergiram da conferência. Encontrado: % L a 20 °C; esperado antes da correção: % L.',
        v_alvo.produto_nome, v_total_atual, v_alvo.total_anterior;
    end if;

    with base as (
      select
        mt.id,
        mt.saida_vinte as valor_anterior,
        round(mt.saida_amb * v_alvo.total_corrigido / v_total_ambiente, 3) as valor_preliminar,
        row_number() over (order by mt.data_mov desc, mt.id desc) as ordem_residuo
      from public.movimentacoes_tanque mt
      join public.tanques t on t.id = mt.tanque_id
      join public.terminais te on te.id = t.terminal_id
      where mt.produto_id = v_alvo.produto_id
        and mt.tipo_mov = 'saida'
        and mt.data_mov >= v_inicio
        and mt.data_mov < v_fim
        and upper(te.nome) in ('JANAÚBA', 'JANAUBA')
    ), calculado as (
      select
        id,
        valor_anterior,
        case
          when ordem_residuo = 1 then valor_preliminar
            + v_alvo.total_corrigido - sum(valor_preliminar) over ()
          else valor_preliminar
        end as valor_corrigido
      from base
    )
    insert into public.movimentacoes_tanque_correcoes (
      chave_correcao,
      movimentacao_tanque_id,
      campo,
      valor_anterior,
      valor_corrigido,
      motivo,
      detalhes
    )
    select
      v_chave,
      c.id,
      'saida_vinte',
      c.valor_anterior,
      c.valor_corrigido,
      'Reconciliação com o fechamento operacional de 21/09/2026 da base Janaúba',
      jsonb_build_object(
        'produto', v_alvo.produto_nome,
        'total_anterior', v_alvo.total_anterior,
        'total_corrigido', v_alvo.total_corrigido,
        'criterio', 'rateio proporcional ao volume ambiente, com residual na última linha'
      )
    from calculado c
    where c.valor_anterior is distinct from c.valor_corrigido
    on conflict (chave_correcao, movimentacao_tanque_id, campo) do nothing;

    update public.movimentacoes_tanque mt
    set
      saida_vinte = a.valor_corrigido,
      descricao = case
        when coalesce(mt.descricao, '') like '%reconciliado fechamento 21/09/2026%'
          then mt.descricao
        else concat_ws(' · ', mt.descricao, 'reconciliado fechamento 21/09/2026')
      end
    from public.movimentacoes_tanque_correcoes a
    where a.chave_correcao = v_chave
      and a.campo = 'saida_vinte'
      and a.movimentacao_tanque_id = mt.id
      and mt.produto_id = v_alvo.produto_id;

    select coalesce(sum(mt.saida_vinte), 0)
    into v_total_atual
    from public.movimentacoes_tanque mt
    join public.tanques t on t.id = mt.tanque_id
    join public.terminais te on te.id = t.terminal_id
    where mt.produto_id = v_alvo.produto_id
      and mt.tipo_mov = 'saida'
      and mt.data_mov >= v_inicio
      and mt.data_mov < v_fim
      and upper(te.nome) in ('JANAÚBA', 'JANAUBA');

    if v_total_atual <> v_alvo.total_corrigido then
      raise exception 'Falha ao reconciliar %. Total resultante: % L.', v_alvo.produto_nome, v_total_atual;
    end if;
  end loop;
end;
$$;

comment on table public.movimentacoes_tanque_correcoes is
  'Histórico imutável dos valores anteriores e corrigidos em reconciliações excepcionais do livro físico.';
