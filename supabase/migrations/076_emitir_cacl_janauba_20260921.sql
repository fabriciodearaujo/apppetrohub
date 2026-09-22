-- Abertura e fechamento físico de 21/09/2026 enviados pela operação de Janaúba.
-- Horários: abertura 06:00 e fechamento 20:00. O fechamento fica registrado
-- como referência de abertura de 22/09/2026.

insert into public.cacl (
  id, data, data_abertura, tipo, status,
  produto_id, tanque_id, terminal_id,
  horario_inicial, altura_total_cm_inicial, volume_ambiente_inicial, volume_20_inicial,
  temperatura_tanque_inicial, densidade_observada_inicial, temperatura_amostra_inicial,
  densidade_20_inicial, fator_correcao_inicial,
  horario_final, altura_total_cm_final, volume_ambiente_final, volume_20_final,
  temperatura_tanque_final, densidade_observada_final, temperatura_amostra_final,
  densidade_20_final, fator_correcao_final,
  observacoes
)
values
  (
    '76000001-2026-4921-8000-000000000001', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    '54ed30c0-f7d1-4fa5-89e2-9bfe02c4070f', 'e15913b4-0f64-4fba-a53e-d6ebdaf50f19',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 155.2, 42526.750, 42152.515, 28, 0.802, 27, 807.9, 0.9912,
    time '20:00', 369.2, 98969.690, 97772.157, 31, 0.802, 27, 807.9, 0.9879,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  ),
  (
    '76000002-2026-4921-8000-000000000002', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    '78184461-f3b5-4a06-8f12-ff5741771291', '3f0d5ac9-f295-4246-ab2e-b3b28121caad',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 448.6, 119997.660, 118809.683, 29, 0.783, 28, 789.7, 0.9901,
    time '20:00', 414.4, 110977.140, 109756.391, 30, 0.783, 28, 789.7, 0.9890,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  ),
  (
    '76000003-2026-4921-8000-000000000003', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    'a3d7084a-d269-4f53-9981-2121beb2b327', '96488353-60b7-4595-b614-04547b7a1449',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 802.9, 213240.810, 211108.402, 29, 0.733, 30, 741.0, 0.9900,
    time '20:00', 732.3, 194634.310, 192376.552, 30.5, 0.733, 30, 741.0, 0.9884,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  ),
  (
    '76000004-2026-4921-8000-000000000004', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    '11a831e8-b145-4180-bf3b-c0c9f6cb06a7', 'dbd6ada7-130a-4d75-b1c9-0f767ac7c440',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 274.5, 74301.310, 73706.900, 30.5, 0.870, 27.5, 874.8, 0.9920,
    time '20:00', 221.5, 60317.960, 59787.162, 31.5, 0.870, 27.5, 874.8, 0.9912,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  ),
  (
    '76000005-2026-4921-8000-000000000005', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    'df7a6ca3-3dd2-4116-be57-003f50c34f93', 'be05eed1-0817-49b8-ae6f-08470c341fcf',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 36.6, 11342.120, 11249.115, 30, 0.830, 31.5, 837.7, 0.9918,
    time '20:00', 10.5, 4460.700, 4405.833, 35, 0.830, 31.5, 837.7, 0.9877,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  ),
  (
    '76000006-2026-4921-8000-000000000006', date '2026-09-21', date '2026-09-22',
    'verificacao', 'pendente',
    '9b136a41-bcab-45e8-a59d-6c3250176715', '6d850214-37cb-418e-9a69-cbd4b7557a8f',
    'e81ac918-4ff5-49c6-8a98-a8d63cc6c355',
    time '06:00', 487.6, 130457.450, 129492.065, 29, 0.831, 31.5, 838.7, 0.9926,
    time '20:00', 445.6, 119375.550, 118110.169, 33, 0.831, 31.5, 838.7, 0.9894,
    'Abertura e fechamento de 21/09/2026 informados pela operação de Janaúba.'
  )
on conflict (id) do nothing;

do $$
declare
  v_id uuid;
  v_status text;
begin
  for v_id in
    select unnest(array[
      '76000001-2026-4921-8000-000000000001'::uuid,
      '76000002-2026-4921-8000-000000000002'::uuid,
      '76000003-2026-4921-8000-000000000003'::uuid,
      '76000004-2026-4921-8000-000000000004'::uuid,
      '76000005-2026-4921-8000-000000000005'::uuid,
      '76000006-2026-4921-8000-000000000006'::uuid
    ])
  loop
    select status into v_status from public.cacl where id = v_id;
    if v_status in ('pendente', 'aguardando') then
      perform public.emitir_cacl_reconciliado(v_id);
    elsif v_status is distinct from 'emitido' then
      raise exception 'O CACL % está em estado incompatível: %.', v_id, v_status;
    end if;
  end loop;
end;
$$;
