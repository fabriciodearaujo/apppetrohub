-- Identificação do compartimento quando a análise abrange somente um tanque.

alter table public.ordens_analises
  add column if not exists n_compartimento integer;

comment on column public.ordens_analises.n_compartimento is
  'Número do compartimento quando a análise abrange apenas um tanque; nulo quando reúne mais de um compartimento do mesmo produto.';
comment on column public.ordens_analises.capacidade_aferida is
  'Campo legado da primeira implementação da seta; o cálculo atual usa origem_ambiente como referência.';
