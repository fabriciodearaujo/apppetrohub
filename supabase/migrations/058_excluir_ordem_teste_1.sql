-- Remove exclusivamente a ordem de teste nº 1 e todos os seus vínculos.

do $$
declare
  v_ordem_id uuid;
begin
  perform pg_advisory_xact_lock(hashtext('petrohub_excluir_ordem_teste_1'));

  select id into v_ordem_id
  from public.ordens
  where n_controle = 1;

  if v_ordem_id is null then
    raise notice 'Ordem nº 1 não encontrada; nada a excluir.';
    return;
  end if;

  alter table public.movimentacoes_tanque
    disable trigger movimentacoes_tanque_validar_livro;
  alter table public.temp_e_dens
    disable trigger temp_e_dens_auditar;

  delete from public.movimentacoes_tanque mt
  where mt.movimentacao_id in (
      select m.id from public.movimentacoes m where m.ordem_id = v_ordem_id
    )
    or mt.analise_id in (
      select a.id from public.ordens_analises a where a.ordem_id = v_ordem_id
    );

  delete from public.ordens_analises a
  where a.ordem_id = v_ordem_id
     or a.movimentacao_id in (
       select m.id from public.movimentacoes m where m.ordem_id = v_ordem_id
     );

  delete from public.temp_e_dens medicao
  where medicao.ordem_id = v_ordem_id
     or medicao.movimentacao_id in (
       select m.id from public.movimentacoes m where m.ordem_id = v_ordem_id
     );

  delete from public.notas_fiscais nf
  where nf.ordem_id = v_ordem_id;

  delete from public.movimentacoes m
  where m.ordem_id = v_ordem_id;

  delete from public.ordens o
  where o.id = v_ordem_id;

  alter table public.temp_e_dens
    enable trigger temp_e_dens_auditar;
  alter table public.movimentacoes_tanque
    enable trigger movimentacoes_tanque_validar_livro;

  if exists (select 1 from public.ordens where id = v_ordem_id)
    or exists (select 1 from public.movimentacoes where ordem_id = v_ordem_id)
    or exists (select 1 from public.ordens_analises where ordem_id = v_ordem_id)
    or exists (select 1 from public.temp_e_dens where ordem_id = v_ordem_id) then
    raise exception 'A exclusão completa da ordem nº 1 falhou.';
  end if;

  if not exists (select 1 from public.ordens) then
    alter sequence if exists public.ordens_n_controle_seq restart with 1;
  end if;
end;
$$;
