#!/usr/bin/env python3
"""Gera uma migration de frota a partir da planilha legada de veículos.

O arquivo legado mistura cavalos, caminhões rígidos e semirreboques. A
classificação usa o modelo/descrição do equipamento e o tipo de rodado; a
capacidade nunca transforma, sozinha, um caminhão em reboque.
"""

from __future__ import annotations

import argparse
import re
import unicodedata
import uuid
from dataclasses import dataclass
from pathlib import Path

import pandas as pd


UUID_NAMESPACE = uuid.UUID("94225a5b-d0f7-4d4a-9f45-2f32d9b9a40f")

TRAILER_BRANDS = (
    "RANDON",
    "GUERRA",
    "FACCHINI",
    "LIBRELATO",
    "RODOTECNICA",
    "NOMA",
    "KRONORTE",
    "GOTTI",
    "PASTRE",
    "IBIPORA",
)

TRUCK_MARKERS = (
    "VOLVO",
    "SCANIA",
    "M BENZ",
    "MERCEDES",
    "VW ",
    "VOLKSWAGEN",
    "FORD",
    "IVECO",
    "DAF",
    "SINOTRUK",
    "AGRALE",
    "CHEVROLET",
    "FIAT",
    "RENAULT",
    "TOYOTA",
    "ACTROS",
    "ATEGO",
    "AXOR",
    "ATRON",
    "STRALIS",
    "TECTOR",
    "CARGO",
)


def chave(value: object) -> str:
    value = unicodedata.normalize("NFKD", str(value or ""))
    value = "".join(char for char in value if not unicodedata.combining(char))
    return re.sub(r"[^A-Z0-9]", "", value.upper())


def texto(value: object) -> str:
    return re.sub(r"\s+", " ", str(value or "").strip())


def placa(value: object) -> str:
    return chave(value)


def sql_text(value: str | None) -> str:
    if not value:
        return "null"
    return "'" + value.replace("'", "''") + "'"


def sql_uuid(value: uuid.UUID) -> str:
    return f"'{value}'::uuid"


def stable_uuid(kind: str, key: str) -> uuid.UUID:
    return uuid.uuid5(UUID_NAMESPACE, f"petrohub:{kind}:{key}")


def modelo_normalizado(value: object) -> str:
    raw = unicodedata.normalize("NFKD", str(value or ""))
    raw = "".join(char for char in raw if not unicodedata.combining(char))
    return re.sub(r"[^A-Z0-9]+", " ", raw.upper()).strip()


def eh_reboque(modelo: str, tipo_rodado: str) -> bool:
    model = modelo_normalizado(modelo)
    padded = f" {model} "

    if re.match(r"^(SR|S R|RS|REB|MREB)(\b| )", model):
        return True
    if any(marker in padded for marker in (" SEMI REBOQUE ", " S REBOQUE ", " CARRETA ")):
        return True
    if "REBOQ" in model or "SEMI REB" in model:
        return True
    if model.startswith(("R RANDON", "R GUERRA", "CAR S REBO", "CARGA SEMI")):
        return True
    if any(model.startswith(brand) for brand in TRAILER_BRANDS):
        return True

    # No legado, 06/07 identificam predominantemente semirreboques. Exigimos
    # também que o modelo não tenha marca/modelo reconhecível de caminhão para
    # não repetir o erro de classificar trucks rígidos pela capacidade.
    if tipo_rodado in {"06", "07"} and not any(marker in padded for marker in TRUCK_MARKERS):
        return True
    return False


@dataclass(frozen=True)
class Registro:
    placa: str
    renavam: str
    capacidade_litros: int
    transportadora: str
    transportadora_chave: str
    motorista_codigo: str
    motorista: str
    motorista_chave: str
    categoria: str
    propriedade: str
    status: str

    @property
    def tipo_banco(self) -> str:
        prefixo = "reboque_" if self.categoria == "reboque" else ""
        return f"{prefixo}{self.propriedade}"

    @property
    def tanques_sql(self) -> str:
        if self.categoria != "reboque" or self.capacidade_litros <= 0:
            return "'{}'::numeric[]"
        capacidade_m3 = self.capacidade_litros / 1000
        valor = f"{capacidade_m3:.3f}".rstrip("0").rstrip(".")
        return f"array[{valor}]::numeric[]"


def carregar(caminho: Path) -> tuple[list[Registro], int]:
    df = pd.read_excel(caminho, sheet_name="veiculos", dtype=str).fillna("")
    registros: list[Registro] = []
    descartados = 0
    placas_vistas: set[str] = set()

    for _, row in df.iterrows():
        placa_atual = placa(row.get("Placa atual")) or placa(row.get("Placa original"))
        modelo = texto(row.get("Modelo"))
        if len(placa_atual) not in {7, 8} or placa_atual in placas_vistas:
            descartados += 1
            continue

        try:
            capacidade = int(round(float(str(row.get("Capacidade") or "0").replace(",", "."))))
        except ValueError:
            capacidade = 0

        if placa_atual == "MAN9999" or "TESTE SIMP" in modelo.upper():
            descartados += 1
            continue
        # Mantém o cadastro quando apenas a capacidade é evidentemente
        # inválida; o equipamento pode ser corrigido depois sem sumir da frota.
        if capacidade > 200_000:
            capacidade = 0

        placas_vistas.add(placa_atual)
        transportadora = texto(row.get("Nome Transportadora")) or texto(row.get("Nome"))
        motorista = texto(row.get("Nome Motorista"))
        categoria = "reboque" if eh_reboque(modelo, texto(row.get("Tipo Rodado"))) else "veiculo"
        propriedade = "proprio" if "PETROSERRA" in chave(transportadora) else "terceiro"
        status = "inativo" if texto(row.get("Veículo Inativo")).upper() == "S" else "ativo"

        registros.append(
            Registro(
                placa=placa_atual,
                renavam=chave(row.get("Renavam")),
                capacidade_litros=max(capacidade, 0),
                transportadora=transportadora,
                transportadora_chave=chave(transportadora),
                motorista_codigo=chave(row.get("Motorista")),
                motorista=motorista,
                motorista_chave=chave(motorista),
                categoria=categoria,
                propriedade=propriedade,
                status=status,
            )
        )

    return sorted(registros, key=lambda item: item.placa), descartados


def inferir_conjuntos(registros: list[Registro]) -> tuple[list[tuple[str, str, str, str | None, int]], int]:
    grupos: dict[str, list[Registro]] = {}
    for item in registros:
        if item.status != "ativo" or not (item.motorista_codigo or item.motorista_chave):
            continue
        key = item.motorista_codigo or item.motorista_chave
        grupos.setdefault(key, []).append(item)

    conjuntos: list[tuple[str, str, str, str | None, int]] = []
    ambiguos = 0
    for codigo, itens in sorted(grupos.items()):
        cavalos = [item for item in itens if item.categoria == "veiculo"]
        reboques = [item for item in itens if item.categoria == "reboque"]
        if len(cavalos) == 1 and len(reboques) in {1, 2}:
            reboques.sort(key=lambda item: item.placa)
            capacidade = sum(item.capacidade_litros for item in reboques)
            conjuntos.append(
                (
                    codigo,
                    cavalos[0].placa,
                    reboques[0].placa,
                    reboques[1].placa if len(reboques) == 2 else None,
                    capacidade,
                )
            )
        elif reboques:
            ambiguos += 1
    return conjuntos, ambiguos


def chunks(values: list[str], size: int = 500) -> list[list[str]]:
    return [values[index : index + size] for index in range(0, len(values), size)]


def gerar_sql(registros: list[Registro], descartados: int, origem: Path) -> str:
    conjuntos, ambiguos = inferir_conjuntos(registros)
    veiculos = sum(item.categoria == "veiculo" for item in registros)
    reboques = len(registros) - veiculos
    ativos = sum(item.status == "ativo" for item in registros)

    header = f"""-- Petrohub — atualização da frota importada
-- Fonte: {origem.name}
-- Gerado em 2026-09-17.
-- Registros: {len(registros)} placas ({veiculos} veículos e {reboques} reboques),
-- {ativos} ativos, {len(conjuntos)} conjuntos inequívocos, {ambiguos} grupos ambíguos
-- e {descartados} linhas descartadas.

begin;

alter table public.veiculos
  drop constraint if exists veiculos_tipo_check;

alter table public.veiculos
  add constraint veiculos_tipo_check
  check (tipo in ('proprio', 'terceiro', 'reboque_proprio', 'reboque_terceiro'));

create temporary table _frota_importada (
  id uuid not null,
  placa text not null,
  renavam text,
  tanques numeric[] not null,
  transportadora_nome text,
  transportadora_chave text,
  motorista_codigo text,
  motorista_nome text,
  motorista_chave text,
  tipo text not null,
  status text not null
) on commit drop;
"""

    rows = []
    for item in registros:
        rows.append(
            "(" + ", ".join(
                [
                    sql_uuid(stable_uuid("veiculo", item.placa)),
                    sql_text(item.placa),
                    sql_text(item.renavam),
                    item.tanques_sql,
                    sql_text(item.transportadora),
                    sql_text(item.transportadora_chave),
                    sql_text(item.motorista_codigo),
                    sql_text(item.motorista),
                    sql_text(item.motorista_chave),
                    sql_text(item.tipo_banco),
                    sql_text(item.status),
                ]
            ) + ")"
        )

    body: list[str] = [header]
    for group in chunks(rows):
        body.append(
            "insert into _frota_importada values\n  "
            + ",\n  ".join(group)
            + ";\n"
        )

    body.append(
        r"""
create or replace function pg_temp.frota_chave(valor text)
returns text
language sql
immutable
as $function$
  select upper(regexp_replace(
    translate(coalesce(valor, ''),
      'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇáàâãäéèêëíìîïóòôõöúùûüç',
      'AAAAAEEEEIIIIOOOOOUUUUCAAAAAEEEEIIIIOOOOOUUUUC'),
    '[^A-Z0-9]', '', 'g'));
$function$;

insert into public.transportadoras (id, nome, situacao)
select
  i.id,
  i.transportadora_nome,
  'ativa'
from (
  select distinct on (transportadora_chave)
    (md5('petrohub:transportadora:' || transportadora_chave)::uuid) as id,
    transportadora_nome,
    transportadora_chave
  from _frota_importada
  where transportadora_chave <> ''
  order by transportadora_chave, transportadora_nome
) i
where not exists (
  select 1
  from public.transportadoras t
  where pg_temp.frota_chave(t.nome) = i.transportadora_chave
)
on conflict (id) do nothing;

insert into public.motoristas (id, nome, situacao)
select
  i.id,
  i.motorista_nome,
  'ativo'
from (
  select distinct on (motorista_chave)
    (md5('petrohub:motorista:' || motorista_chave)::uuid) as id,
    motorista_nome,
    motorista_chave
  from _frota_importada
  where motorista_chave <> ''
  order by motorista_chave, motorista_nome
) i
where not exists (
  select 1
  from public.motoristas m
  where pg_temp.frota_chave(m.nome) = i.motorista_chave
)
on conflict (id) do nothing;

insert into public.veiculos as atual
  (id, placa, renavam, tanques, transportadora_id, tipo, status)
select
  i.id,
  i.placa,
  nullif(i.renavam, ''),
  i.tanques,
  transportadora.id,
  i.tipo,
  i.status
from _frota_importada i
left join lateral (
  select t.id
  from public.transportadoras t
  where pg_temp.frota_chave(t.nome) = i.transportadora_chave
  order by t.id
  limit 1
) transportadora on true
on conflict (placa) do update set
  renavam = coalesce(excluded.renavam, atual.renavam),
  tanques = excluded.tanques,
  transportadora_id = coalesce(excluded.transportadora_id, atual.transportadora_id),
  tipo = excluded.tipo,
  status = excluded.status;

-- Substitui somente os conjuntos inferidos por importação. Vínculos criados
-- manualmente no sistema são preservados.
delete from public.conjuntos
where observacao like 'Vínculo inferido da planilha%';

create temporary table _conjuntos_importados (
  id uuid not null,
  motorista_codigo text not null,
  cavalo_placa text not null,
  reboque_um_placa text not null,
  reboque_dois_placa text,
  capacidade_total numeric not null
) on commit drop;
"""
    )

    set_rows = []
    for codigo, cavalo, reb1, reb2, capacidade in conjuntos:
        set_rows.append(
            "(" + ", ".join(
                [
                    sql_uuid(stable_uuid("conjunto", codigo)),
                    sql_text(codigo),
                    sql_text(cavalo),
                    sql_text(reb1),
                    sql_text(reb2),
                    str(capacidade),
                ]
            ) + ")"
        )
    for group in chunks(set_rows):
        body.append(
            "insert into _conjuntos_importados values\n  "
            + ",\n  ".join(group)
            + ";\n"
        )

    body.append(
        r"""
insert into public.conjuntos
  (id, motorista_id, cavalo_id, reboque_um_id, reboque_dois_id, capacidade_total, observacao)
select
  ci.id,
  motorista.id,
  cavalo.id,
  reboque_um.id,
  reboque_dois.id,
  ci.capacidade_total,
  'Vínculo inferido da planilha atualizada pelo motorista ' || ci.motorista_codigo
    || '; revisar se a composição operacional mudar.'
from _conjuntos_importados ci
join public.veiculos cavalo on cavalo.placa = ci.cavalo_placa
join public.veiculos reboque_um on reboque_um.placa = ci.reboque_um_placa
left join public.veiculos reboque_dois on reboque_dois.placa = ci.reboque_dois_placa
left join _frota_importada fonte on fonte.placa = ci.cavalo_placa
left join lateral (
  select m.id
  from public.motoristas m
  where pg_temp.frota_chave(m.nome) = fonte.motorista_chave
  order by m.id
  limit 1
) motorista on true
where not exists (
  select 1 from public.conjuntos manual where manual.cavalo_id = cavalo.id
)
on conflict (id) do update set
  motorista_id = excluded.motorista_id,
  cavalo_id = excluded.cavalo_id,
  reboque_um_id = excluded.reboque_um_id,
  reboque_dois_id = excluded.reboque_dois_id,
  capacidade_total = excluded.capacidade_total,
  observacao = excluded.observacao;

commit;
"""
    )
    return "\n".join(body)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("planilha", type=Path)
    parser.add_argument("saida", type=Path)
    args = parser.parse_args()

    registros, descartados = carregar(args.planilha)
    sql = gerar_sql(registros, descartados, args.planilha)
    args.saida.write_text(sql, encoding="utf-8", newline="\n")

    conjuntos, ambiguos = inferir_conjuntos(registros)
    veiculos = sum(item.categoria == "veiculo" for item in registros)
    reboques = len(registros) - veiculos
    print(f"Placas: {len(registros)}")
    print(f"Veículos: {veiculos}")
    print(f"Reboques: {reboques}")
    print(f"Conjuntos inequívocos: {len(conjuntos)}")
    print(f"Grupos ambíguos: {ambiguos}")
    print(f"Linhas descartadas: {descartados}")
    print(f"Migration: {args.saida}")


if __name__ == "__main__":
    main()
