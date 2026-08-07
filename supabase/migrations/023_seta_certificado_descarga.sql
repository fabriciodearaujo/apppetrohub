-- Ajuste da seta informado na emissão do certificado de destino/descarga.
-- O volume ambiente apurado é capacidade_aferida + valor_seta; somente depois
-- desse ajuste o FCV é aplicado para obter o volume a 20 °C.

alter table public.ordens_analises
  add column if not exists capacidade_aferida numeric,
  add column if not exists valor_seta numeric,
  add column if not exists acao_seta text;

alter table public.ordens_analises
  drop constraint if exists ordens_analises_acao_seta_check;

alter table public.ordens_analises
  add constraint ordens_analises_acao_seta_check
  check (acao_seta is null or acao_seta in ('retirar', 'completar', 'na_seta'));

comment on column public.ordens_analises.capacidade_aferida is
  'Capacidade total aferida dos compartimentos dos reboques, em litros, usada no certificado de destino.';
comment on column public.ordens_analises.valor_seta is
  'Ajuste assinado em litros: positivo acima da seta (retirar), negativo abaixo (completar), zero na seta.';
comment on column public.ordens_analises.acao_seta is
  'Ação operacional derivada do valor da seta: retirar, completar ou na_seta.';
