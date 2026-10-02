-- A leitura final da noite é independente da abertura do CACL do dia seguinte.
-- Reutiliza a tabela de medições e suas políticas de acesso por terminal.
alter table public.medicoes
  add column if not exists finalidade text,
  add column if not exists data_referencia date;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'medicoes_variacao_noturna_referencia_check'
      and conrelid = 'public.medicoes'::regclass
  ) then
    alter table public.medicoes
      add constraint medicoes_variacao_noturna_referencia_check
      check (
        finalidade is distinct from 'variacao_noturna'
        or (
          data_referencia is not null
          and data = data_referencia + 1
          and horario is not null
          and tanque_id is not null
          and terminal_id is not null
          and produto_id is not null
          and altura_total_cm is not null
          and temperatura_tanque is not null
          and densidade_observada is not null
          and temperatura_amostra is not null
          and densidade_20 is not null
          and fcv is not null
          and volume_ambiente is not null
          and volume_20 is not null
          and bombeio_id is null
        )
      );
  end if;
end;
$$;

create unique index if not exists medicoes_variacao_noturna_tanque_dia_uidx
  on public.medicoes (data_referencia, tanque_id)
  where finalidade = 'variacao_noturna';

create index if not exists medicoes_variacao_noturna_terminal_dia_idx
  on public.medicoes (terminal_id, data_referencia)
  where finalidade = 'variacao_noturna';

comment on column public.medicoes.finalidade is
  'variacao_noturna identifica leitura final da noite; null preserva medições anteriores.';
comment on column public.medicoes.data_referencia is
  'Para variação noturna, data do fechamento do CACL que inicia a noite.';
