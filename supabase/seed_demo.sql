-- Petrohub — seed de demonstração (opcional)
-- Rode após migrations 001–010. Seguro reexecutar (ON CONFLICT / WHERE NOT EXISTS).

-- ---------------------------------------------------------------------------
-- Tenancy
-- ---------------------------------------------------------------------------

insert into public.empresas (id, nome, nome_dois, nome_abrev) values
  ('22222222-2222-2222-2222-222222222201', 'Distribuidora Alfa', 'Alfa', 'ALF'),
  ('22222222-2222-2222-2222-222222222202', 'Distribuidora Beta', 'Beta', 'BET')
on conflict (id) do update set nome = excluded.nome, nome_dois = excluded.nome_dois;

insert into public.terminais (id, nome, nome_dois, cidade) values
  ('11111111-1111-1111-1111-111111111111', 'Terminal Demo', 'Demo', 'Salvador'),
  ('11111111-1111-1111-1111-111111111112', 'Base Norte', 'Norte', 'Recife')
on conflict (id) do update set nome = excluded.nome, nome_dois = excluded.nome_dois;

insert into public.filiais (id, nome, terminal_id) values
  ('33333333-3333-3333-3333-333333333301', 'Filial Demo', '11111111-1111-1111-1111-111111111111')
on conflict (id) do nothing;

insert into public.relacoes_terminais (terminal_id, empresa_id) values
  ('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222201'),
  ('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222202'),
  ('11111111-1111-1111-1111-111111111112', '22222222-2222-2222-2222-222222222201')
on conflict (terminal_id, empresa_id) do nothing;

-- ---------------------------------------------------------------------------
-- Frota mínima
-- ---------------------------------------------------------------------------

insert into public.transportadoras (id, nome, situacao) values
  ('44444444-4444-4444-4444-444444444401', 'Trans Demo', 'ativa')
on conflict (id) do nothing;

insert into public.veiculos (id, placa, tanques, transportadora_id, tipo, status) values
  ('55555555-5555-5555-5555-555555555501', 'ABC1D23', array[10.0, 10.0, 10.0]::numeric[], '44444444-4444-4444-4444-444444444401', 'proprio', 'ativo')
on conflict (placa) do update set
  tanques = excluded.tanques,
  transportadora_id = excluded.transportadora_id,
  status = excluded.status;

insert into public.motoristas (id, nome, cnh, situacao) values
  ('66666666-6666-6666-6666-666666666601', 'Motorista Demo', '12345678900', 'ativo')
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- Tanques
-- ---------------------------------------------------------------------------

insert into public.tanques (referencia, capacidade, lastro, produto_id, terminal_id, status)
select 'TQ-01', 5000000, 0, p.id, '11111111-1111-1111-1111-111111111111', 'Em operação'
from public.produtos p where p.codigo = 'GAS'
and not exists (
  select 1 from public.tanques t
  where t.referencia = 'TQ-01' and t.terminal_id = '11111111-1111-1111-1111-111111111111'
);

insert into public.tanques (referencia, capacidade, lastro, produto_id, terminal_id, status)
select 'TQ-02', 3000000, 0, p.id, '11111111-1111-1111-1111-111111111111', 'Em operação'
from public.produtos p where p.codigo = 'ETH'
and not exists (
  select 1 from public.tanques t
  where t.referencia = 'TQ-02' and t.terminal_id = '11111111-1111-1111-1111-111111111111'
);

insert into public.tanques (referencia, capacidade, lastro, produto_id, terminal_id, status)
select 'TQ-03', 4000000, 0, p.id, '11111111-1111-1111-1111-111111111111', 'Em operação'
from public.produtos p where p.codigo = 'DSL'
and not exists (
  select 1 from public.tanques t
  where t.referencia = 'TQ-03' and t.terminal_id = '11111111-1111-1111-1111-111111111111'
);

-- ---------------------------------------------------------------------------
-- Presets
-- ---------------------------------------------------------------------------

insert into public.presets (preset_ref, produto_id, terminal_id)
select 'P01', p.id, '11111111-1111-1111-1111-111111111111'
from public.produtos p where p.codigo = 'GAS'
and not exists (
  select 1 from public.presets pr
  where pr.preset_ref = 'P01' and pr.terminal_id = '11111111-1111-1111-1111-111111111111'
);

-- ---------------------------------------------------------------------------
-- Preço exemplo
-- ---------------------------------------------------------------------------

insert into public.tabela_precos_refinaria (terminal_id, produto_id, vigencia_inicio, preco, ativo)
select '11111111-1111-1111-1111-111111111111', p.id, current_date - 30, 3.8500, true
from public.produtos p where p.codigo = 'GAS'
and not exists (
  select 1 from public.tabela_precos_refinaria t
  where t.terminal_id = '11111111-1111-1111-1111-111111111111'
    and t.produto_id = p.id
    and t.vigencia_inicio = current_date - 30
);

-- ---------------------------------------------------------------------------
-- Movimentação de tanque (estoque inicial demo)
-- ---------------------------------------------------------------------------

insert into public.movimentacoes_tanque (
  tanque_id, produto_id, empresa_id, terminal_id, data_mov, tipo_mov, descricao,
  entrada_amb, entrada_vinte, saida_amb, saida_vinte
)
select t.id, t.produto_id, '22222222-2222-2222-2222-222222222201', t.terminal_id,
       (current_date - 7)::timestamptz, 'estoque_inicial', 'Seed demo',
       1000000, 1000000, 0, 0
from public.tanques t
where t.referencia = 'TQ-01'
  and t.terminal_id = '11111111-1111-1111-1111-111111111111'
  and not exists (
    select 1 from public.movimentacoes_tanque m
    where m.tanque_id = t.id and m.descricao = 'Seed demo'
  );

-- ---------------------------------------------------------------------------
-- Contrato exemplo
-- ---------------------------------------------------------------------------

insert into public.contratos (tipo, numero, empresa_id, produto_id, terminal_id, vigencia_inicio, vigencia_fim, volume, preco, status)
select 'etanol', 'CT-DEMO-001', '22222222-2222-2222-2222-222222222201', p.id,
       '11111111-1111-1111-1111-111111111111', current_date - 10, current_date + 355,
       5000000, 2.45, 'ativo'
from public.produtos p where p.codigo = 'ETH'
and not exists (select 1 from public.contratos c where c.numero = 'CT-DEMO-001');

-- Vincular usuário admin existente ao terminal demo (se houver)
update public.usuarios
set terminal_id = coalesce(terminal_id, '11111111-1111-1111-1111-111111111111'),
    empresa_id = coalesce(empresa_id, '22222222-2222-2222-2222-222222222201')
where nivel = 3
  and (terminal_id is null or empresa_id is null);
