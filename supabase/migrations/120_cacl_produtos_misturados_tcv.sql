-- Produtos armazenados já misturados usam a mesma TCD/TCV do laboratório.
-- Não altera coeficientes nem reprocessa CACLs ou movimentos históricos.
alter table public.produtos add column metodo_correcao_cacl text not null
  default 'coeficiente_operacional'
  check (metodo_correcao_cacl in ('coeficiente_operacional', 'tabela_petroleo'));

update public.produtos set metodo_correcao_cacl = 'tabela_petroleo'
where nome in ('Diesel B S-10', 'Diesel B S-500', 'Gasolina C')
  and coeficiente_expansao_cacl is null;

create or replace function public.calcular_correcao_cacl(
  p_produto_id uuid, p_temp_amostra numeric, p_dens_obs numeric, p_temp_tanque numeric
)
returns table(dens20 numeric, fcv numeric, coeficiente numeric, fonte text)
language plpgsql stable security invoker set search_path = public
as $$
declare
  v_produto public.produtos%rowtype;
  v_dens numeric;
  v_dens20 numeric;
  v_fcv numeric;
  v_coef numeric;
begin
  select * into v_produto from public.produtos where id = p_produto_id and ativo;
  if not found then raise exception 'Produto do CACL inexistente ou inativo.'; end if;
  if p_temp_amostra is null or p_dens_obs is null or p_dens_obs <= 0 or p_temp_tanque is null then
    raise exception 'Informe temperatura da amostra, densidade e temperatura do tanque.';
  end if;
  v_dens := case when p_dens_obs < 10 then p_dens_obs * 1000 else p_dens_obs end;
  if v_produto.tabela_alcool then
    select t.densid_vinte into v_dens20 from public.lookup_tcd_alcool(p_temp_amostra, v_dens) t;
  else
    select t.densid_vinte into v_dens20 from public.lookup_tcd_petroleo(p_temp_amostra, v_dens) t;
  end if;
  if v_dens20 is null then raise exception 'A TCD não cobre a amostra do CACL.'; end if;
  if v_produto.metodo_correcao_cacl = 'tabela_petroleo' then
    select t.fcv into v_fcv from public.lookup_tcv_petroleo(p_temp_tanque, v_dens20) t;
    if v_fcv is null then raise exception 'A TCV não cobre os dados do CACL.'; end if;
    return query select v_dens20, v_fcv, null::numeric, 'TCD + TCV do laboratório'::text;
  else
    select c.fcv, c.coeficiente into v_fcv, v_coef
    from public.calcular_fcv_cacl(p_produto_id, p_temp_tanque) c;
    return query select v_dens20, v_fcv, v_coef, 'TCD + fórmula operacional CACL'::text;
  end if;
end;
$$;
revoke all on function public.calcular_correcao_cacl(uuid,numeric,numeric,numeric) from public;
grant execute on function public.calcular_correcao_cacl(uuid,numeric,numeric,numeric) to authenticated;

create or replace function public.normalizar_calculo_oficial_cacl()
returns trigger language plpgsql security invoker set search_path = public
as $$
declare
  v_fcv numeric;
  v_tabela boolean;
begin
  if new.produto_id is null then return new; end if;
  select metodo_correcao_cacl = 'tabela_petroleo' into v_tabela
  from public.produtos where id = new.produto_id;
  if new.temperatura_tanque_inicial is not null then
    if v_tabela then
      select c.fcv, c.dens20 into v_fcv, new.densidade_20_inicial
      from public.calcular_correcao_cacl(new.produto_id, new.temperatura_amostra_inicial,
        new.densidade_observada_inicial, new.temperatura_tanque_inicial) c;
    else
      select c.fcv into v_fcv from public.calcular_fcv_cacl(new.produto_id, new.temperatura_tanque_inicial) c;
    end if;
    new.fator_correcao_inicial := v_fcv;
    if new.volume_ambiente_inicial is not null then
      new.volume_20_inicial := round(round(new.volume_ambiente_inicial) * v_fcv);
    end if;
  end if;
  if new.temperatura_tanque_final is not null then
    if v_tabela then
      select c.fcv, c.dens20 into v_fcv, new.densidade_20_final
      from public.calcular_correcao_cacl(new.produto_id, new.temperatura_amostra_final,
        new.densidade_observada_final, new.temperatura_tanque_final) c;
    else
      select c.fcv into v_fcv from public.calcular_fcv_cacl(new.produto_id, new.temperatura_tanque_final) c;
    end if;
    new.fator_correcao_final := v_fcv;
    if new.volume_ambiente_final is not null then
      new.volume_20_final := round(round(new.volume_ambiente_final) * v_fcv);
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists cacl_normalizar_calculo_oficial on public.cacl;
create trigger cacl_normalizar_calculo_oficial before insert or update of
  produto_id, temperatura_tanque_inicial, volume_ambiente_inicial,
  temperatura_tanque_final, volume_ambiente_final,
  temperatura_amostra_inicial, densidade_observada_inicial,
  temperatura_amostra_final, densidade_observada_final,
  densidade_20_inicial, densidade_20_final, fator_correcao_inicial,
  fator_correcao_final, volume_20_inicial, volume_20_final
on public.cacl for each row execute function public.normalizar_calculo_oficial_cacl();

-- Mantém as validações, janela e exclusões auditadas da versão instalada.
-- Para TCV, preserva volumes de saída já apurados; não reconverte por média.
do $$
declare
  definicao text;
  alvo text := 'if v_coeficiente is null then';
begin
  select pg_get_functiondef('public.reconciliar_saidas_diarias_oficiais(uuid)'::regprocedure) into definicao;
  if (length(definicao) - length(replace(definicao, alvo, ''))) / length(alvo) <> 1 then
    raise exception 'Consolidação de saídas diferente do esperado; revisar antes de aplicar.';
  end if;
  execute replace(definicao, alvo, $patch$
  if exists (select 1 from public.produtos p where p.id = v_cacl.produto_id
    and p.ativo and p.metodo_correcao_cacl = 'tabela_petroleo') then
    return v_total_20_anterior;
  end if;
  if v_coeficiente is null then$patch$);
end;
$$;
notify pgrst, 'reload schema';
