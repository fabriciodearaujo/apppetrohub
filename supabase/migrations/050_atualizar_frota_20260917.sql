-- Petrohub — categorias explícitas da frota
--
-- A carga operacional de veículos, reboques e conjuntos foi aplicada no
-- ambiente vinculado a partir da planilha privada. Os dados da planilha não
-- são versionados para evitar publicar placas e nomes no repositório.

begin;

alter table public.veiculos
  drop constraint if exists veiculos_tipo_check;

alter table public.veiculos
  add constraint veiculos_tipo_check
  check (tipo in ('proprio', 'terceiro', 'reboque_proprio', 'reboque_terceiro'));

commit;
