-- Petrohub — Estoques avançados: data_descarga / observações em movimentações

alter table public.movimentacoes
  add column if not exists data_descarga timestamptz,
  add column if not exists observacoes text;

create index if not exists mov_data_descarga_idx
  on public.movimentacoes (data_descarga)
  where data_descarga is not null;

-- Preenche data_descarga em entradas antigas sem valor
update public.movimentacoes
set data_descarga = data_mov
where data_descarga is null
  and coalesce(entrada_amb, 0) + coalesce(entrada_vinte, 0) > 0
  and tipo_mov_dest = 'entrada';
