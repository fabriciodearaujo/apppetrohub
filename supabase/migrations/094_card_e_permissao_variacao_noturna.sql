-- A leitura noturna tem acesso próprio e não concede escrita às medições de bombeio.
begin;

insert into public.cards (tipo, titulo, sessao, descricao, icone, ordem, ativo)
values (
  'variacao_noturna', 'Variação noturna', 'Operação',
  'Leituras e comportamento dos tanques durante a noite', 'i-lucide-moon', 25, true
)
on conflict (tipo) do update set
  titulo = excluded.titulo,
  sessao = excluded.sessao,
  descricao = excluded.descricao,
  icone = excluded.icone,
  ordem = excluded.ordem,
  ativo = excluded.ativo;

-- Quem já pode operar o CACL recebe inicialmente o acesso à nova rotina.
-- Depois disso, as permissões podem ser administradas separadamente.
insert into public.permissoes (id_usuario, id_sessao, permitido)
select p.id_usuario, novo.id, p.permitido
from public.permissoes p
join public.cards antigo on antigo.id = p.id_sessao and antigo.tipo = 'historico_cacl'
cross join public.cards novo
where novo.tipo = 'variacao_noturna'
on conflict (id_usuario, id_sessao) do nothing;

create or replace function public.pode_acessar_card_tipo(p_tipo text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_admin() or exists (
    select 1
    from public.permissoes p
    join public.cards c on c.id = p.id_sessao
    where p.id_usuario = auth.uid()
      and p.permitido
      and c.tipo = p_tipo
      and c.ativo
  );
$$;

grant execute on function public.pode_acessar_card_tipo(text) to authenticated;

drop policy if exists "medicoes_write" on public.medicoes;
create policy "medicoes_write" on public.medicoes
for all to authenticated
using (
  public.usuario_ativo()
  and public.escopo_terminal(terminal_id)
  and (
    (finalidade = 'variacao_noturna' and public.pode_acessar_card_tipo('variacao_noturna'))
    or (finalidade is distinct from 'variacao_noturna' and public.pode_escrever_tabela('medicoes'))
  )
)
with check (
  public.usuario_ativo()
  and public.escopo_terminal(terminal_id)
  and (
    (finalidade = 'variacao_noturna' and public.pode_acessar_card_tipo('variacao_noturna'))
    or (finalidade is distinct from 'variacao_noturna' and public.pode_escrever_tabela('medicoes'))
  )
);

commit;
