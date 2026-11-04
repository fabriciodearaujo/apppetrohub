-- Histórico append-only das alterações confirmadas. Não reconstrói eventos antigos.
begin;

create table public.auditoria_eventos (
  id uuid primary key default gen_random_uuid(),
  ocorrido_em timestamptz not null default clock_timestamp(),
  transacao_id bigint not null default txid_current(),
  usuario_id uuid,
  usuario_nome text not null,
  origem text not null,
  ip_informado text,
  sessao_id text,
  terminal_id uuid,
  terminal_nome text,
  tabela text not null,
  registro_id text not null,
  numero text,
  acao text not null check (acao in ('criou', 'alterou', 'excluiu', 'emitiu', 'cancelou')),
  data_operacional text,
  antes jsonb,
  depois jsonb
);
create index auditoria_eventos_data_idx on public.auditoria_eventos (ocorrido_em desc, id desc);
create index auditoria_eventos_usuario_idx on public.auditoria_eventos (usuario_id, ocorrido_em desc);
create index auditoria_eventos_terminal_idx on public.auditoria_eventos (terminal_id, ocorrido_em desc);
create index auditoria_eventos_registro_idx on public.auditoria_eventos (tabela, registro_id);

alter table public.auditoria_eventos enable row level security;
revoke all on public.auditoria_eventos from anon, authenticated, service_role;
grant select on public.auditoria_eventos to authenticated;
create policy auditoria_admin_leitura on public.auditoria_eventos
for select to authenticated using (public.usuario_ativo() and public.is_admin());

-- Lista explícita: não registra senhas, tokens, cookies, cabeçalhos completos,
-- documentos pessoais ou campos futuros adicionados às tabelas.
create function public.auditoria_resumo(p jsonb) returns jsonb
language sql immutable set search_path = pg_catalog as $$
  select jsonb_object_agg(key, value) from jsonb_each(p)
  where key = any(array[
    'id','numero','numero_controle','n_controle','status','status_term_orig','status_term_dest','tipo','tipo_op','tipo_mov','tipo_analise',
    'data','data_ordem','data_mov','data_analise','data_criacao','data_fechamento',
    'horario_inicial','horario_final','hora_analise','terminal_id','terminal_id_orig',
    'terminal_id_dest','terminal_orig_id','terminal_dest_id','tanque_id','produto_id',
    'ordem_id','movimentacao_id','cacl_id','empresa_id','usuario_id','id_usuario','id_sessao',
    'nome','nivel','ativo','permitido','referencia','capacidade','lastro',
    'qtd_faturada','saida_amb','entrada_amb','saida_vinte','entrada_vinte',
    'volume_ambiente_inicial','volume_ambiente_final','volume_20_inicial','volume_20_final',
    'altura_total_cm_inicial','altura_total_cm_final','temperatura_tanque_inicial',
    'temperatura_tanque_final','densidade_observada_inicial','densidade_observada_final',
    'temperatura_amostra_inicial','temperatura_amostra_final','sobra_perda',
    'total_entradas','total_saidas','estoque_final_calculado','temperatura_amostra',
    'densidade_observada','temperatura_ct','densidade_20c','fator_correcao',
    'origem_ambiente','destino_ambiente','origem_20c','destino_20c','analise_concluida',
    'numero_nf','nota_fiscal','notas_fiscais','quantidade','quantidade_amb','quantidade_20','valor_unit','valor_nf','volume','volume_20','volume_ambiente',
    'valor','valor_total','valor_unitario','emissao','data_emissao','chave','placa',
    'aditivado','modo_produtos_compostos'
  ])
$$;
revoke all on function public.auditoria_resumo(jsonb) from public;

create function public.registrar_auditoria_operacional() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  a jsonb; d jsonb; r jsonb; cab jsonb; claims jsonb;
  uid uuid := auth.uid(); nome_usuario text; tid uuid; nome_terminal text;
  operacao text; origem_evento text; ip text;
begin
  if tg_op <> 'INSERT' then a := public.auditoria_resumo(to_jsonb(old)); end if;
  if tg_op <> 'DELETE' then d := public.auditoria_resumo(to_jsonb(new)); end if;
  if tg_op = 'UPDATE' and a is not distinct from d then return new; end if;
  r := coalesce(d, a);
  select nome into nome_usuario from public.usuarios where id = uid;
  -- Não atribuir ao criador do registro uma ação executada por serviço/SQL.
  origem_evento := case when uid is not null then 'sessao_autenticada' else 'servico_ou_sql' end;
  cab := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  claims := coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
  -- Cabeçalho encaminhado pelo gateway: auxiliar, não prova de identidade.
  ip := nullif(left(split_part(coalesce(cab->>'x-forwarded-for', cab->>'x-real-ip', ''), ',', 1), 100), '');
  tid := coalesce(r->>'terminal_id', r->>'terminal_id_dest', r->>'terminal_dest_id',
                  r->>'terminal_id_orig', r->>'terminal_orig_id')::uuid;
  if tid is null and r->>'tanque_id' is not null then
    select terminal_id into tid from public.tanques where id = (r->>'tanque_id')::uuid;
  end if;
  select nome into nome_terminal from public.terminais where id = tid;
  operacao := case tg_op when 'INSERT' then 'criou' when 'DELETE' then 'excluiu' else 'alterou' end;
  if tg_table_name in ('cacl', 'ordens_analises') and tg_op <> 'DELETE' then
    if d->>'status' in ('cancelado','cancelada') and (a->>'status') is distinct from (d->>'status') then
      operacao := 'cancelou';
    elsif d->>'status' in ('emitido','concluida') and (a->>'status') is distinct from (d->>'status') then
      operacao := 'emitiu';
    end if;
  end if;
  insert into public.auditoria_eventos (
    usuario_id, usuario_nome, origem, ip_informado, sessao_id, terminal_id, terminal_nome,
    tabela, registro_id, numero, acao, data_operacional, antes, depois
  ) values (
    uid, coalesce(nome_usuario, 'Serviço / SQL — usuário não identificado'), origem_evento,
    ip, left(claims->>'session_id', 100), tid, nome_terminal, tg_table_name,
    coalesce(r->>'id', concat_ws(':', r->>'usuario_id', r->>'terminal_id')),
    coalesce(r->>'numero_controle', r->>'n_controle', r->>'numero', r->>'nota_fiscal'), operacao,
    coalesce(r->>'data_fechamento', r->>'data', r->>'data_ordem', r->>'data_mov', r->>'data_analise'), a, d
  );
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function public.registrar_auditoria_operacional() from public;

do $$
declare t text;
begin
  foreach t in array array['cacl','ordens_analises','ordens','movimentacoes',
    'movimentacoes_tanque','notas_fiscais','bombeios','medicoes','temp_e_dens',
    'tanques','terminais','usuarios','permissoes','usuario_terminais'] loop
    execute format('create trigger auditoria_operacional after insert or update or delete on public.%I for each row execute function public.registrar_auditoria_operacional()', t);
  end loop;
end;
$$;

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem)
values ('auditoria', 'Auditoria', 'Configurações', 'Histórico de ações dos usuários', 'i-lucide-scan-eye', 40)
on conflict (tipo) do nothing;
commit;
