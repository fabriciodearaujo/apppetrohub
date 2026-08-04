-- Petrohub — Remove descrição "Em breve" de cards que já têm tela

update public.cards set descricao = 'Gestão de bombeios'
where tipo = 'bombeios';

update public.cards set descricao = 'Conformidade de amostras'
where tipo = 'analise_conformidade';

update public.cards set descricao = 'Contratos de etanol'
where tipo = 'contratos_etanol';

update public.cards set descricao = 'Contratos particulares'
where tipo = 'contratos_particulares';

update public.cards set descricao = 'Contratos com refinarias'
where tipo = 'contratos_refinarias';

-- Qualquer outro card ainda com placeholder
update public.cards c
set descricao = coalesce(nullif(trim(c.descricao), ''), c.titulo)
where lower(trim(c.descricao)) = 'em breve';
