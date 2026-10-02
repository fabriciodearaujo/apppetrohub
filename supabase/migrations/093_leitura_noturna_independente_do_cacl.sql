-- A medição bruta da manhã pode ser registrada antes da emissão do CACL.
-- Os campos convertidos a 20 °C ficam opcionais até existir o fechamento de origem.
begin;

alter table public.medicoes
  drop constraint if exists medicoes_variacao_noturna_referencia_check;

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
      and altura_total_cm is not null
      and temperatura_tanque is not null
      and bombeio_id is null
    )
  );

commit;
