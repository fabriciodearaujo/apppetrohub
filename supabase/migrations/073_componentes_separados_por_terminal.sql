-- Produtos compostos podem estar armazenados prontos ou ser formados durante
-- o carregamento. No segundo caso, cada corrente física precisa ser convertida
-- com o FCV do respectivo produto antes da baixa no tanque.

alter table public.terminais
  add column if not exists modo_produtos_compostos text not null default 'produto_misturado';

alter table public.terminais
  drop constraint if exists terminais_modo_produtos_compostos_check;
alter table public.terminais
  add constraint terminais_modo_produtos_compostos_check
  check (modo_produtos_compostos in ('produto_misturado', 'componentes_separados'));

comment on column public.terminais.modo_produtos_compostos is
  'produto_misturado: o produto final possui tanque e FCV próprios; componentes_separados: a mistura ocorre no carregamento e cada componente usa seu próprio FCV.';

alter table public.ordens_analises
  add column if not exists modo_estoque_composto text;

alter table public.ordens_analises
  drop constraint if exists ordens_analises_modo_estoque_composto_check;
alter table public.ordens_analises
  add constraint ordens_analises_modo_estoque_composto_check
  check (modo_estoque_composto is null or modo_estoque_composto in ('produto_misturado', 'componentes_separados'));

comment on column public.ordens_analises.modo_estoque_composto is
  'Snapshot do modo de estoque da base na emissão. Nulo identifica certificados legados.';

-- A operação atual de Janaúba forma Gasolina C e Diesel B a partir dos
-- componentes mantidos em tanques separados.
update public.terminais
set modo_produtos_compostos = 'componentes_separados'
where upper(nome) in ('JANAÚBA', 'JANAUBA');

create or replace function public.preparar_componentes_separados_certificado()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_composicao public.produto_composicoes%rowtype;
  v_modo text;
  v_data date;
  v_momento timestamptz;
  v_componente record;
  v_item jsonb;
  v_medicao public.temp_e_dens%rowtype;
  v_tanque public.tanques%rowtype;
  v_volume_amb numeric;
  v_volume_20 numeric;
  v_total_amb numeric;
  v_snapshot jsonb := '[]'::jsonb;
  v_saldo_amb numeric;
  v_saldo_20 numeric;
begin
  if tg_op <> 'INSERT' or new.status = 'cancelada' or new.tipo_analise <> 'origem'
    or new.produto_id is null or new.terminal_id is null then
    return new;
  end if;

  v_data := coalesce(new.data_analise, current_date);
  v_momento := coalesce(new.created_at, now());

  select * into v_composicao
  from public.produto_composicoes c
  where c.produto_id = new.produto_id
    and c.ativo
    and c.vigencia_inicio <= v_data
    and (c.vigencia_fim is null or c.vigencia_fim >= v_data)
  order by c.vigencia_inicio desc
  limit 1;

  if not found then
    new.modo_estoque_composto := null;
    return new;
  end if;

  select t.modo_produtos_compostos into v_modo
  from public.terminais t where t.id = new.terminal_id;
  v_modo := coalesce(v_modo, 'produto_misturado');
  new.modo_estoque_composto := v_modo;

  if v_modo = 'produto_misturado' then
    new.componentes_estoque := '[]'::jsonb;
    return new;
  end if;

  if jsonb_array_length(new.componentes_estoque) < 2 then
    raise exception 'Selecione os tanques de todos os componentes do produto.';
  end if;

  v_total_amb := coalesce(new.origem_ambiente, 0);
  if v_total_amb <= 0 then
    raise exception 'O volume ambiente de origem deve ser maior que zero.';
  end if;

  for v_componente in
    select i.componente_produto_id, i.percentual, i.ordem
    from public.produto_composicao_itens i
    where i.composicao_id = v_composicao.id
    order by i.ordem, i.id
  loop
    select value into v_item
    from jsonb_array_elements(new.componentes_estoque)
    where value->>'produto_id' = v_componente.componente_produto_id::text
      and value->>'composicao_id' = v_composicao.id::text
    limit 1;

    if v_item is null or nullif(v_item->>'tanque_id', '') is null then
      raise exception 'Selecione o tanque de todos os componentes do produto.';
    end if;

    select * into v_tanque
    from public.tanques
    where id = (v_item->>'tanque_id')::uuid
    for update;
    if not found or v_tanque.status <> 'Em operação'
      or v_tanque.terminal_id is distinct from new.terminal_id
      or v_tanque.produto_id is distinct from v_componente.componente_produto_id then
      raise exception 'O tanque informado não corresponde ao componente e terminal da operação.';
    end if;

    -- Se o frontend enviou uma medição, ela ainda é revalidada aqui. Na
    -- ausência dela, o banco seleciona a horária vigente mais recente.
    if nullif(v_item->>'medicao_laboratorio_id', '') is not null then
      select * into v_medicao
      from public.temp_e_dens m
      where m.id = (v_item->>'medicao_laboratorio_id')::uuid
        and m.status = 'aprovada'
        and m.escopo = 'horaria'
        and m.etapa = 'origem'
        and m.terminal_id = new.terminal_id
        and m.produto_id = v_componente.componente_produto_id
        and m.data_hora_medicao <= v_momento
        and m.validade_ate >= v_momento;
    else
      select * into v_medicao
      from public.temp_e_dens m
      where m.status = 'aprovada'
        and m.escopo = 'horaria'
        and m.etapa = 'origem'
        and m.terminal_id = new.terminal_id
        and m.produto_id = v_componente.componente_produto_id
        and m.data_hora_medicao <= v_momento
        and m.validade_ate >= v_momento
      order by m.data_hora_medicao desc, m.created_at desc
      limit 1;
    end if;

    if not found then
      raise exception 'Nenhuma medição horária válida foi encontrada para o componente %.',
        (select coalesce(p.nome_dois, p.nome) from public.produtos p where p.id = v_componente.componente_produto_id);
    end if;

    v_volume_amb := round(v_total_amb * v_componente.percentual / 100, 3);
    -- Preserva a precisão do cálculo no livro. A interface arredonda apenas
    -- o total exibido; arredondar cada certificado para litros inteiros faz
    -- pequenas diferenças se acumularem no fechamento diário.
    v_volume_20 := round(v_volume_amb * v_medicao.fator_correcao, 3);

    select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0),
           coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
    into v_saldo_amb, v_saldo_20
    from public.movimentacoes_tanque mt
    where mt.tanque_id = v_tanque.id;

    if v_saldo_amb - v_volume_amb < v_tanque.lastro then
      raise exception 'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.',
        v_tanque.referencia, greatest(v_saldo_amb - v_tanque.lastro, 0), v_volume_amb;
    end if;
    if v_saldo_20 - v_volume_20 < 0 then
      raise exception 'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.',
        v_tanque.referencia, v_saldo_20, v_volume_20;
    end if;

    v_snapshot := v_snapshot || jsonb_build_array(jsonb_build_object(
      'composicao_id', v_composicao.id,
      'produto_id', v_componente.componente_produto_id,
      'tanque_id', v_tanque.id,
      'percentual', v_componente.percentual,
      'ordem', v_componente.ordem,
      'medicao_laboratorio_id', v_medicao.id,
      'fator_correcao', v_medicao.fator_correcao,
      'densidade_20c', v_medicao.densidade_20c,
      'volume_ambiente', v_volume_amb,
      'volume_20', v_volume_20
    ));
  end loop;

  new.componentes_estoque := v_snapshot;
  return new;
end;
$$;

revoke all on function public.preparar_componentes_separados_certificado() from public;

drop trigger if exists ordens_analises_preparar_componentes_fcv on public.ordens_analises;
create trigger ordens_analises_preparar_componentes_fcv
before insert on public.ordens_analises
for each row execute function public.preparar_componentes_separados_certificado();

-- A validação original continua cuidando de capacidade, produto e terminal.
-- Para produto misturado, a composição global não deve obrigar a escolha
-- dos tanques componentes; ele possui um tanque do próprio produto final.
create or replace function public.validar_integridade_certificado_estoque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tanque public.tanques%rowtype;
  v_produto_id uuid;
  v_composicao public.produto_composicoes%rowtype;
  v_item jsonb;
  v_componente record;
  v_data date;
  v_quantidade integer := 0;
  v_volume_referencia numeric := 0;
  v_volume_ambiente numeric := 0;
  v_volume_vinte numeric := 0;
  v_percentual_total numeric := 0;
  v_saldo_ambiente numeric := 0;
  v_saldo_vinte numeric := 0;
begin
  if new.ordem_id is null or new.status = 'cancelada' then return new; end if;

  if tg_op = 'UPDATE' and old.status <> 'cancelada'
    and new.componentes_estoque is distinct from old.componentes_estoque then
    raise exception 'A composição física de um certificado emitido é imutável.';
  end if;

  v_produto_id := new.produto_id;
  if v_produto_id is null and new.movimentacao_id is not null then
    select m.produto_id into v_produto_id from public.movimentacoes m where m.id = new.movimentacao_id;
  end if;
  if v_produto_id is null then raise exception 'O certificado precisa ter um produto vinculado.'; end if;

  select count(*), coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_quantidade, v_volume_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id
    and ((new.produto_id is not null and m.produto_id = new.produto_id)
      or (new.produto_id is null and m.id = new.movimentacao_id));
  if v_quantidade = 0 then raise exception 'Nenhuma movimentação foi encontrada para o certificado.'; end if;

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

  v_data := coalesce(new.data_analise, current_date);
  if new.tipo_analise = 'origem' and new.modo_estoque_composto = 'componentes_separados' then
    select * into v_composicao from public.produto_composicoes c
    where c.produto_id = v_produto_id and c.ativo and c.vigencia_inicio <= v_data
      and (c.vigencia_fim is null or c.vigencia_fim >= v_data)
    order by c.vigencia_inicio desc limit 1;
  end if;

  if v_composicao.id is not null then
    for v_componente in
      select i.componente_produto_id, i.percentual
      from public.produto_composicao_itens i where i.composicao_id = v_composicao.id
    loop
      select value into v_item from jsonb_array_elements(new.componentes_estoque)
      where value->>'produto_id' = v_componente.componente_produto_id::text limit 1;
      if v_item is null or nullif(v_item->>'fator_correcao', '') is null
        or nullif(v_item->>'volume_20', '') is null then
        raise exception 'A medição e o FCV de todos os componentes são obrigatórios.';
      end if;
      if abs((v_item->>'percentual')::numeric - v_componente.percentual) > 0.000001 then
        raise exception 'O percentual de um componente foi alterado.';
      end if;
      v_percentual_total := v_percentual_total + v_componente.percentual;
    end loop;
    if abs(v_percentual_total - 100) > 0.000001 then
      raise exception 'A composição vigente não totaliza 100 por cento.';
    end if;
    return new;
  end if;

  if jsonb_array_length(new.componentes_estoque) > 0 and new.modo_estoque_composto is distinct from 'componentes_separados' then
    raise exception 'O produto armazenado já misturado não deve movimentar tanques componentes.';
  end if;
  if new.tanque_id is null then raise exception 'Selecione o tanque que será movimentado pelo certificado.'; end if;

  select * into v_tanque from public.tanques where id = new.tanque_id for update;
  if not found or v_tanque.status <> 'Em operação' then raise exception 'O tanque selecionado não existe ou não está em operação.'; end if;
  if new.terminal_id is null or v_tanque.terminal_id is distinct from new.terminal_id then raise exception 'O tanque selecionado não pertence ao terminal do certificado.'; end if;
  if v_tanque.produto_id is distinct from v_produto_id then raise exception 'O produto do tanque é diferente do produto do certificado.'; end if;

  select coalesce(sum(mt.entrada_amb - mt.saida_amb), 0), coalesce(sum(mt.entrada_vinte - mt.saida_vinte), 0)
  into v_saldo_ambiente, v_saldo_vinte from public.movimentacoes_tanque mt
  where mt.tanque_id = new.tanque_id and mt.analise_id is distinct from new.id;

  if new.tipo_analise = 'origem' then
    if v_saldo_ambiente - v_volume_ambiente < v_tanque.lastro then
      raise exception 'Saldo insuficiente no tanque %. Disponível acima do lastro: % L; saída solicitada: % L.', v_tanque.referencia, greatest(v_saldo_ambiente - v_tanque.lastro, 0), v_volume_ambiente;
    end if;
    if v_saldo_vinte - v_volume_vinte < 0 then
      raise exception 'Saldo a 20 °C insuficiente no tanque %. Saldo atual: % L; saída solicitada: % L.', v_tanque.referencia, v_saldo_vinte, v_volume_vinte;
    end if;
  elsif v_saldo_ambiente + v_volume_ambiente > v_tanque.capacidade then
    raise exception 'Capacidade insuficiente no tanque %. Espaço livre: % L; entrada solicitada: % L.', v_tanque.referencia, greatest(v_tanque.capacidade - v_saldo_ambiente, 0), v_volume_ambiente;
  end if;
  return new;
end;
$$;

revoke all on function public.validar_integridade_certificado_estoque() from public;

-- O sincronizador legado cria as linhas e preserva toda a amarração. Este
-- segundo gatilho, executado depois dele, substitui apenas os volumes dos
-- componentes pelos valores calculados com seus FCVs individuais.
create or replace function public.aplicar_fcv_componentes_movimentacoes_tanque()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_mov public.movimentacoes%rowtype;
  v_total_referencia numeric := 0;
  v_referencia numeric;
  v_qtd integer := 0;
  v_indice integer;
  v_distribuido_amb numeric;
  v_distribuido_20 numeric;
  v_parte_amb numeric;
  v_parte_20 numeric;
begin
  if new.status = 'cancelada' or new.tipo_analise <> 'origem'
    or new.modo_estoque_composto <> 'componentes_separados' then
    return new;
  end if;

  select count(*), coalesce(sum(coalesce(m.qtd_faturada, m.saida_amb, m.entrada_amb, 0)), 0)
  into v_qtd, v_total_referencia
  from public.movimentacoes m
  where m.ordem_id = new.ordem_id and m.produto_id = new.produto_id;

  for v_item in select value from jsonb_array_elements(new.componentes_estoque)
  loop
    v_indice := 0;
    v_distribuido_amb := 0;
    v_distribuido_20 := 0;
    for v_mov in
      select m.* from public.movimentacoes m
      where m.ordem_id = new.ordem_id and m.produto_id = new.produto_id
      order by m.n_compartimento nulls last, m.created_at, m.id
    loop
      v_indice := v_indice + 1;
      v_referencia := coalesce(v_mov.qtd_faturada, v_mov.saida_amb, v_mov.entrada_amb, 0);
      if v_indice = v_qtd then
        v_parte_amb := (v_item->>'volume_ambiente')::numeric - v_distribuido_amb;
        v_parte_20 := (v_item->>'volume_20')::numeric - v_distribuido_20;
      elsif v_total_referencia > 0 then
        v_parte_amb := round((v_item->>'volume_ambiente')::numeric * v_referencia / v_total_referencia, 3);
        v_parte_20 := round((v_item->>'volume_20')::numeric * v_referencia / v_total_referencia, 3);
      else
        v_parte_amb := 0; v_parte_20 := 0;
      end if;
      v_distribuido_amb := v_distribuido_amb + v_parte_amb;
      v_distribuido_20 := v_distribuido_20 + v_parte_20;

      update public.movimentacoes_tanque
      set saida_amb = v_parte_amb,
          saida_vinte = v_parte_20,
          descricao = 'Saída por certificado #' || coalesce(new.numero_controle::text, new.id::text)
            || ' · componente com FCV próprio'
      where analise_id = new.id
        and movimentacao_id = v_mov.id
        and tanque_id = (v_item->>'tanque_id')::uuid;
    end loop;
  end loop;
  return new;
end;
$$;

revoke all on function public.aplicar_fcv_componentes_movimentacoes_tanque() from public;

drop trigger if exists ordens_analises_zz_fcv_componentes_tanque on public.ordens_analises;
create trigger ordens_analises_zz_fcv_componentes_tanque
after insert or update of tanque_id, componentes_estoque, origem_ambiente, origem_20c, status
on public.ordens_analises
for each row execute function public.aplicar_fcv_componentes_movimentacoes_tanque();
