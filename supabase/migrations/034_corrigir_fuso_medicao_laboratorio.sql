-- Corrige medições gravadas com datetime-local inicializado em UTC e depois
-- interpretado novamente como horário local (deslocamento de +3 horas).

drop trigger if exists temp_e_dens_auditar
  on public.temp_e_dens;

update public.temp_e_dens
set data_hora_medicao = data_hora_medicao - interval '3 hours',
    validade_ate = validade_ate - interval '3 hours'
where data_hora_medicao > created_at + interval '2 hours 30 minutes'
  and data_hora_medicao <= created_at + interval '3 hours 30 minutes';

create trigger temp_e_dens_auditar
before insert or update or delete on public.temp_e_dens
for each row
execute function public.auditar_medicao_laboratorio();

alter table public.temp_e_dens
  drop constraint if exists temp_e_dens_horario_futuro_check;

alter table public.temp_e_dens
  add constraint temp_e_dens_horario_futuro_check
    check (data_hora_medicao <= created_at + interval '5 minutes');

comment on constraint temp_e_dens_horario_futuro_check on public.temp_e_dens is
  'Impede medições oficiais com horário futuro além da tolerância operacional.';
