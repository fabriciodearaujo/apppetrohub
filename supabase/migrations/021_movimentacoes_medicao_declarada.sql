-- Petrohub — Medição declarada por compartimento em movimentações (circuito)

alter table public.movimentacoes
  add column if not exists temperatura_declarada numeric,
  add column if not exists densidade_observada_declarada numeric,
  add column if not exists densidade_20_declarada numeric,
  add column if not exists fator_correcao_declarado numeric,
  add column if not exists n_compartimento smallint;

comment on column public.movimentacoes.temperatura_declarada is
  'Temperatura declarada/programada na criação da ordem (°C)';
comment on column public.movimentacoes.densidade_observada_declarada is
  'Densidade observada declarada na criação da ordem';
comment on column public.movimentacoes.densidade_20_declarada is
  'Densidade a 20 °C calculada/declarada na criação da ordem';
comment on column public.movimentacoes.fator_correcao_declarado is
  'FCV declarado/calculado na criação da ordem';
comment on column public.movimentacoes.n_compartimento is
  'Índice 1..N do compartimento do veículo';

create index if not exists mov_ordem_compartimento_idx
  on public.movimentacoes (ordem_id, n_compartimento);
