-- Exemplo opcional após migration 005.
-- Substitua / rode após ter um usuário admin.

-- 1) Terminal
insert into public.terminais (id, nome, nome_dois, cidade)
values ('11111111-1111-1111-1111-111111111111', 'Terminal Demo', 'Demo', 'Cidade')
on conflict (id) do nothing;

-- 2) Tanque (usa primeiro produto seed da migration 004)
insert into public.tanques (referencia, capacidade, lastro, produto_id, terminal_id, status)
select
  'TQ-01',
  5000000,
  0,
  p.id,
  '11111111-1111-1111-1111-111111111111',
  'Em operação'
from public.produtos p
where p.codigo = 'GAS'
limit 1;
