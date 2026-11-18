import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'

test('migration telemetria: RLS, hash privado, isolamento, idempotência e ausência de efeitos no estoque', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const terminal = '00000000-0000-0000-0000-000000000001'
  const other = '00000000-0000-0000-0000-000000000002'
  const collector = '00000000-0000-0000-0000-000000000003'
  const collector2 = '00000000-0000-0000-0000-000000000004'
  const reading = '00000000-0000-0000-0000-000000000005'
  try {
    await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
      create table terminais(id uuid primary key); create table usuarios(id uuid primary key);
      insert into terminais values('${terminal}'),('${other}'); insert into usuarios values('${terminal}');
      create function usuario_ativo() returns boolean language sql as $$ select current_setting('test.active')='yes' $$;
      create function escopo_terminal(uuid) returns boolean language sql as $$ select $1::text=current_setting('test.terminal') $$;
      set test.active='yes'; set test.terminal='${terminal}';`)
    await db.exec(await readFile(new URL('../supabase/migrations/122_telemetria_veeder.sql', import.meta.url), 'utf8'))
    await db.exec(`insert into telemetria_coletores(id,terminal_id,nome,token_hash,criado_por) values
      ('${collector}','${terminal}','base 1',repeat('a',64),'${terminal}'),
      ('${collector2}','${other}','base 2',repeat('b',64),'${terminal}');
      insert into telemetria_leituras(coletor_id,terminal_id,id,coletado_em,relogio_equipamento,tanques,relatorio) values
      ('${collector}','${terminal}','${reading}',now(),'18/11/26 19:09','[]','teste'),
      ('${collector2}','${other}','${reading}',now(),'18/11/26 19:09','[]','teste');
      set role authenticated;`)
    assert.equal((await db.query('select id,nome from telemetria_coletores')).rows.length, 1)
    assert.equal((await db.query('select * from telemetria_leituras')).rows.length, 1)
    await assert.rejects(db.query('select token_hash from telemetria_coletores'), /permission denied/)
    await assert.rejects(db.query(`update telemetria_coletores set ativo=false`), /permission denied/)
    await assert.rejects(db.query(`delete from telemetria_leituras`), /permission denied/)
    await db.exec(`set test.active='no';`)
    assert.equal((await db.query('select * from telemetria_leituras')).rows.length, 0)
    await db.exec('reset role; set role anon;')
    await assert.rejects(db.query('select * from telemetria_leituras'), /permission denied/)
    await db.exec('reset role; set role service_role;')
    await db.exec(`insert into telemetria_leituras(coletor_id,terminal_id,id,coletado_em,relogio_equipamento,tanques,relatorio)
      values('${collector}','${terminal}','${reading}',now(),'replay','[]','replay') on conflict(coletor_id,id) do nothing;`)
    assert.equal((await db.query('select count(*)::int as n from telemetria_leituras')).rows[0].n, 2)
    assert.equal((await db.query(`select relatorio from telemetria_leituras where coletor_id='${collector}'`)).rows[0].relatorio, 'teste')
    await assert.rejects(db.exec(`insert into telemetria_leituras(coletor_id,terminal_id,id,coletado_em,relogio_equipamento,tanques,relatorio)
      values('${collector}','${other}',gen_random_uuid(),now(),'x','[]','x')`), /foreign key/)
    await db.exec('reset role;')
    assert.equal((await db.query('select count(*)::int as n from pg_trigger where tgrelid=\'telemetria_leituras\'::regclass and not tgisinternal')).rows[0].n, 0)
  } finally { await db.close() }
})
