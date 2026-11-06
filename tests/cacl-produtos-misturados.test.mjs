import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

const sql = name => readFileSync(new URL('../supabase/migrations/' + name, import.meta.url), 'utf8')
test('CACL por tabela: RPC, trigger, saídas preservadas e legado', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`
  try {
    await db.exec(`create role authenticated;
      create table produtos(id uuid primary key,nome text,ativo boolean default true,tabela_alcool boolean default false,
        coeficiente_expansao_cacl numeric,coeficiente_expansao_saida numeric,metodo_media_temperatura_saida text);
      create table cacl(id uuid primary key,produto_id uuid,tanque_id uuid,terminal_id uuid,data date,status text,
        horario_inicial time,horario_final time,
        temperatura_tanque_inicial numeric,temperatura_amostra_inicial numeric,densidade_observada_inicial numeric,
        densidade_20_inicial numeric,fator_correcao_inicial numeric,volume_ambiente_inicial numeric,volume_20_inicial numeric,
        temperatura_tanque_final numeric,temperatura_amostra_final numeric,densidade_observada_final numeric,
        densidade_20_final numeric,fator_correcao_final numeric,volume_ambiente_final numeric,volume_20_final numeric);
      create table movimentacoes_tanque(id uuid,tanque_id uuid,data_mov timestamptz,cacl_id uuid,saida_amb numeric,saida_vinte numeric);
      create table fechamentos_conversao_saida(cacl_id uuid,total_20_oficial numeric);
      -- Fixtures de roteamento: o algoritmo e os dados TCD/TCV não são alterados nesta correção.
      create function lookup_tcd_petroleo(numeric,numeric) returns table(densid_vinte numeric,fonte text)
        language sql as $$ select $2+6,'fixture'::text $$;
      create function lookup_tcd_alcool(numeric,numeric) returns table(densid_vinte numeric,fonte text)
        language sql as $$ select $2+5,'fixture'::text $$;
      create function lookup_tcv_petroleo(numeric,numeric) returns table(fcv numeric,fonte text)
        language plpgsql as $$ begin
          if $1 > 38 then raise exception 'fora da TCV'; end if;
          return query select 0.9920::numeric,'fixture'::text;
        end $$;
      insert into produtos(id,nome,coeficiente_expansao_cacl) values
        ('${id(1)}','Diesel B S-10',null),('${id(2)}','Diesel A S-10',0.0008006),
        ('${id(3)}','Desconhecido',null),('${id(4)}','Gasolina C',null),('${id(5)}','Diesel B S-500',null);`)
    const legacy = sql('077_cacl_metodo_oficial_planilha.sql')
    await db.exec(legacy.slice(legacy.indexOf('create or replace function public.calcular_fcv_cacl('), legacy.indexOf('create or replace function public.normalizar_calculo_oficial_cacl()')))
    await db.exec(sql('081_media_saida_somente_produtos_movimentados.sql'))
    await db.exec(sql('120_cacl_produtos_misturados_tcv.sql'))
    const lookup = (n, dens = 0.831, temp = 30) => db.query('select * from calcular_correcao_cacl($1,30,$2,$3)', [id(n), dens, temp])
    for (const n of [1, 4, 5]) {
      const r = (await lookup(n)).rows[0]
      assert.equal(Number(r.fcv), 0.992)
      assert.equal(Number(r.dens20), 837)
      assert.equal(r.coeficiente, null)
    }
    assert.equal(Number((await lookup(1)).rows[0].dens20), Number((await lookup(1, 831)).rows[0].dens20))
    assert.equal(Number((await lookup(2)).rows[0].fcv), 0.9921)
    await assert.rejects(lookup(3), /coeficiente oficial/)
    await assert.rejects(lookup(1, 831, 50), /fora da TCV/)
    await assert.rejects(lookup(1, null), /Informe/)
    await db.exec(`insert into cacl(id,produto_id,tanque_id,terminal_id,data,status,horario_inicial,horario_final,
      temperatura_tanque_final,temperatura_amostra_final,densidade_observada_final,volume_ambiente_final)
      values('${id(10)}','${id(1)}','${id(20)}','${id(30)}','2026-11-05','pendente','00:00','23:00',30,30,0.831,10000.4);`)
    let row = (await db.query('select * from cacl')).rows[0]
    assert.equal(Number(row.volume_20_final), 9920)
    assert.equal(Number(row.densidade_20_final), 837)
    await db.exec('update cacl set fator_correcao_final=1,volume_20_final=99999')
    row = (await db.query('select * from cacl')).rows[0]
    assert.equal(Number(row.volume_20_final), 9920)
    await assert.rejects(db.query('select reconciliar_saidas_diarias_oficiais($1)', [id(10)]), /só pode ocorrer/)
    await db.exec(`insert into movimentacoes_tanque values
      ('${id(40)}','${id(20)}','2026-11-05 12:00-03',null,8000,7936);
      select set_config('petrohub.cacl','${id(10)}',false);`)
    assert.equal(Number((await db.query('select reconciliar_saidas_diarias_oficiais($1) n', [id(10)])).rows[0].n), 7936)
    assert.equal(Number((await db.query('select saida_vinte from movimentacoes_tanque')).rows[0].saida_vinte), 7936)
    assert.equal((await db.query('select count(*) n from fechamentos_conversao_saida')).rows[0].n, 0)
  } finally { await db.close() }
})
