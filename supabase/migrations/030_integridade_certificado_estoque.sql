-- Impede certificados ativos duplicados e valida o impacto físico no tanque
-- antes de a análise gerar as movimentações de estoque.

alter table public.tanques
  drop constraint if exists tanques_capacidade_valida_check;

alter table public.tanques
  add constraint tanques_capacidade_valida_check
  check (capacidade > 0 and lastro >= 0 and lastro <= capacidade);

create unique index if not exists ordens_analises_ativa_produto_idx
  on public.ordens_analises (ordem_id, tipo_analise, produto_id)
  where ordem_id is not null
    and produto_id is not null
    and status <> 'cancelada';

create unique index if not exists ordens_analises_ativa_movimentacao_idx
  on public.ordens_analises (ordem_id, tipo_analise, movimentacao_id)
  where ordem_id is not null
    and produto_id is null
    and movimentacao_id is not null
    and status <> 'cancelada';

comment on index public.ordens_analises_ativa_produto_idx is
  'Garante uma única apuração ativa por ordem, etapa e produto, mesmo com vários compartimentos.';

comment on index public.ordens_analises_ativa_movimentacao_idx is
  'Fallback de unicidade para movimentações antigas que não possuem produto vinculado.';

create or replace function public.validar_integridade_certificado_estoque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_produto_id uuid;
  v_quantidade integer := 0;
  v_volume_referencia numeric := 0;
  v_volume_ambiente numeric := 0;
  v_volume_vinte numeric := 0;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
  v_saldo_projetado_ambiente numeric := 0;
  v_saldo_projetado_vinte numeric := 0;
begin
  -- Certificados avulsos, sem ordem, não movimentam o estoque físico.
  if new.ordem_id is null or new.status = 'cancelada' then
    return new;
  end if;

  if new.tanque_id is null then
    raise exception 'Selecione o tanque que será movimentado pelo certificado.';
  end if;

  select * into v_tanque
  from public.tanques
  where id = new.tanque_id
  for update;

  if not found then
    raise exception 'O tanque selecionado não foi encontrado.';
  end if;

  if v_tanque.status <> 'Em operação' then
    raise exception 'O tanque precisa estar em operação para emitir o certificado.';
  end if;

  if v_tanque.capacidade <= 0
    or v_tanque.lastro < 0
    or v_tanque.lastro > v_tanque.capacidade then
    raise exception 'Revise a capacidade e o lastro cadastrados para o tanque %.', v_tanque.referencia;
  end if;

  if new.terminal_id is null
    or v_tanque.terminal_id is distinct from new.terminal_id then
    raise exception 'O tanque selecionado não pertence ao terminal do certificado.';
  end if;

  if new.produto_id is not null then
    v_produto_id := new.produto_id;
  elsif new.movimentacao_id is not null then
    select m.produto_id into v_produto_id
    from public.movimentacoes m
    where m.id = new.movimentacao_id;
  end if;

  if v_produto_id is null then
    raise exception 'O certificado precisa ter um produto vinculado.';
  end if;

  if v_tanque.produto_id is null then
    raise exception 'Cadastre o produto do tanque % antes de emitir o certificado.', v_tanque.referencia;
  end if;

  if v_tanque.produto_id is distinct from v_produto_id then
    raise exception 'O produto do tanque é diferente do produto do certificado.';
  end if;

  select
    count(*),
    coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_quantidade, v_volume_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id
    and (
      (new.produto_id is not null and m.produto_id = new.produto_id)
      or (new.produto_id is null and m.id = new.movimentacao_id)
    );

  if v_quantidade = 0 then
    raise exception 'Nenhuma movimentação foi encontrada para o certificado.';
  end if;

  if new.tipo_analise = 'origem' then
    v_volume_ambiente := coalesce(new.origem_ambiente, v_volume_referencia);
    v_volume_vinte := coalesce(new.origem_20c, 0);
  elsif new.tipo_analise = 'destino' then
    v_volume_ambiente := coalesce(new.destino_ambiente, v_volume_referencia);
    v_volume_vinte := coalesce(new.destino_20c, 0);
  else
    raise exception 'Tipo de análise inválido para movimentar o estoque.';
  end if;

  if v_volume_ambiente <= 0 or v_volume_vinte <= 0 then
    raise exception 'Os volumes ambiente e a 20 °C do certificado devem ser maiores que zero.';
  end if;

  -- Exclui a própria análise para que uma eventual regravação não some o
  -- mesmo certificado duas vezes. O bloqueio do tanque evita corrida entre
  -- emissões simultâneas.
  select
    coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
    coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_saldo_ambiente, v_saldo_vinte
  from public.movimentacoes_tanque mt
  where mt.tanque_id = new.tanque_id
    and mt.analise_id is distinct from new.id;

  if new.tipo_analise = 'origem' then
    v_saldo_projetado_ambiente := v_saldo_ambiente - v_volume_ambiente;
    v_saldo_projetado_vinte := v_saldo_vinte - v_volume_vinte;

    if v_saldo_projetado_ambiente < v_tanque.lastro then
      raise exception
        'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
        v_tanque.referencia,
        greatest(v_saldo_ambiente - v_tanque.lastro, 0),
        v_volume_ambiente;
    end if;

    if v_saldo_projetado_vinte < 0 then
      raise exception
        'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
        v_tanque.referencia,
        v_saldo_vinte,
        v_volume_vinte;
    end if;
  else
    v_saldo_projetado_ambiente := v_saldo_ambiente + v_volume_ambiente;

    if v_saldo_projetado_ambiente > v_tanque.capacidade then
      raise exception
        'Capacidade insuficiente no tanque %. Espaço livre: % L; entrada solicitada: % L.',
        v_tanque.referencia,
        greatest(v_tanque.capacidade - v_saldo_ambiente, 0),
        v_volume_ambiente;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.validar_integridade_certificado_estoque() from public;

drop trigger if exists ordens_analises_validar_integridade_estoque
  on public.ordens_analises;

create trigger ordens_analises_validar_integridade_estoque
before insert or update of
  ordem_id,
  tipo_analise,
  status,
  terminal_id,
  movimentacao_id,
  produto_id,
  origem_ambiente,
  origem_20c,
  destino_ambiente,
  destino_20c,
  tanque_id
on public.ordens_analises
for each row
execute function public.validar_integridade_certificado_estoque();

