-- Petrohub — Garante produto ADT com flag aditivo

insert into public.produtos (nome, nome_dois, codigo, aditivo)
select 'Aditivo', 'Aditivo', 'ADT', true
where not exists (select 1 from public.produtos where codigo = 'ADT');

update public.produtos
set aditivo = true
where codigo = 'ADT';
