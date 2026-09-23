-- As migrations 073 e 079 recriaram as funções de certificado depois da
-- liberação de lastro (072), reintroduzindo a trava em dois caminhos de venda.
-- Mantém as validações de saldo total ambiente e a 20 °C, sem alterar dados.
do $migration$
declare
  v_definicao text;
begin
  select pg_get_functiondef(
    'public.preparar_componentes_separados_certificado()'::regprocedure
  ) into v_definicao;

  -- Também pode ser aplicada novamente caso a correção tenha sido executada
  -- diretamente no SQL Editor antes da migração entrar no histórico remoto.
  if position('v_saldo_amb - v_volume_amb < 0' in v_definicao) > 0 then
    return;
  end if;

  if position(
    'v_saldo_amb - v_volume_amb < v_tanque.lastro'
    in v_definicao
  ) = 0 then
    raise exception 'A validação de lastro esperada dos componentes separados não foi encontrada.';
  end if;

  v_definicao := replace(
    v_definicao,
    'v_saldo_amb - v_volume_amb < v_tanque.lastro',
    'v_saldo_amb - v_volume_amb < 0'
  );
  v_definicao := replace(
    v_definicao,
    'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
    'Saldo insuficiente no tanque %. Saldo ambiente atual: % L; saída solicitada: % L.'
  );
  v_definicao := replace(
    v_definicao,
    'greatest(v_saldo_amb - v_tanque.lastro, 0)',
    'greatest(v_saldo_amb, 0)'
  );

  execute v_definicao;
end;
$migration$;

do $migration$
declare
  v_definicao text;
begin
  select pg_get_functiondef(
    'public.validar_integridade_certificado_estoque()'::regprocedure
  ) into v_definicao;

  if position('v_saldo_ambiente - v_volume_ambiente < 0' in v_definicao) > 0 then
    return;
  end if;

  if position(
    'v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro'
    in v_definicao
  ) = 0 then
    raise exception 'A validação de lastro esperada do certificado não foi encontrada.';
  end if;

  v_definicao := replace(
    v_definicao,
    'v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro',
    'v_saldo_ambiente - v_volume_ambiente < 0'
  );
  v_definicao := replace(
    v_definicao,
    'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
    'Saldo insuficiente no tanque %. Saldo ambiente atual: % L; saída solicitada: % L.'
  );
  v_definicao := replace(
    v_definicao,
    'greatest(v_saldo_ambiente - v_tanque.lastro, 0)',
    'greatest(v_saldo_ambiente, 0)'
  );

  execute v_definicao;
end;
$migration$;

comment on function public.preparar_componentes_separados_certificado() is
  'Permite consumir o lastro dos componentes separados sem deixar os saldos ambiente ou a 20 °C negativos.';

comment on function public.validar_integridade_certificado_estoque() is
  'Valida certificados e composições contra capacidade e saldo total; o lastro é apenas referência operacional.';
