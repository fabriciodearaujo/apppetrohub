-- Permite consumir o volume marcado como lastro em saídas operacionais.
-- O lastro continua cadastrado e visível como referência, mas deixa de ser
-- reserva indisponível. Permanecem proibidos saldos negativos em ambiente e
-- a 20 °C, além das demais proteções de capacidade e integridade do livro.

do $migration$
declare
  v_definicao text;
  v_atualizada text;
begin
  select pg_get_functiondef('public.validar_livro_estoque()'::regprocedure)
  into v_definicao;

  if position(
    'v_delta_ambiente < 0 and v_projetado_ambiente < v_tanque.lastro'
    in v_definicao
  ) = 0 then
    raise exception 'A validação esperada de lastro do livro não foi encontrada.';
  end if;

  v_atualizada := replace(
    v_definicao,
    'v_delta_ambiente < 0 and v_projetado_ambiente < v_tanque.lastro',
    'v_delta_ambiente < 0 and v_projetado_ambiente < 0'
  );
  v_atualizada := replace(
    v_atualizada,
    'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
    'Saldo insuficiente no tanque %. Saldo ambiente atual: % L; saída solicitada: % L.'
  );
  v_atualizada := replace(
    v_atualizada,
    'greatest(v_saldo_ambiente - v_tanque.lastro, 0)',
    'greatest(v_saldo_ambiente, 0)'
  );

  execute v_atualizada;

  select pg_get_functiondef(
    'public.validar_integridade_certificado_estoque()'::regprocedure
  ) into v_definicao;

  if position(
    'v_saldo_ambiente - v_volume_item_amb < v_tanque.lastro'
    in v_definicao
  ) = 0 or position(
    'v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro'
    in v_definicao
  ) = 0 then
    raise exception 'As validações esperadas de lastro do certificado não foram encontradas.';
  end if;

  v_atualizada := replace(
    v_definicao,
    'v_saldo_ambiente - v_volume_item_amb < v_tanque.lastro',
    'v_saldo_ambiente - v_volume_item_amb < 0'
  );
  v_atualizada := replace(
    v_atualizada,
    'v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro',
    'v_saldo_ambiente - v_volume_ambiente < 0'
  );
  v_atualizada := replace(
    v_atualizada,
    'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
    'Saldo insuficiente no tanque %. Saldo ambiente atual: % L; saída solicitada: % L.'
  );
  v_atualizada := replace(
    v_atualizada,
    'greatest(v_saldo_ambiente - v_tanque.lastro, 0)',
    'greatest(v_saldo_ambiente, 0)'
  );

  execute v_atualizada;
end;
$migration$;

comment on function public.validar_livro_estoque() is
  'Protege o livro físico, permitindo consumir o lastro sem deixar os saldos ambiente ou a 20 °C negativos.';

comment on function public.validar_integridade_certificado_estoque() is
  'Valida certificados e composições contra capacidade e saldo total; o lastro é apenas referência operacional.';
