import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'

test('tanques ao vivo: permissões, validação, invalidação e histórico com RLS e amostragem', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`
  try {
    await db.exec(`create role anon; create role authenticated; create role service_role bypassrls;
      create schema auth; create function auth.uid() returns uuid language sql as $$ select '${id(1)}'::uuid $$;
      create table usuarios(id uuid primary key); insert into usuarios values('${id(1)}');
      create table terminais(id uuid primary key); insert into terminais values('${id(1)}'),('${id(2)}');
      create table tanques(id uuid primary key,terminal_id uuid,referencia text,capacidade numeric,produto_id uuid);
      insert into tanques values('${id(10)}','${id(1)}','TQ-03',60000,null),('${id(20)}','${id(2)}','TQ-03',30000,null);
      create table cards(id uuid primary key default gen_random_uuid(),tipo text unique,titulo text,sessao text,descricao text,icone text,ordem integer,ativo boolean);
      create table permissoes(id_usuario uuid,id_sessao uuid,permitido boolean,unique(id_usuario,id_sessao));
      insert into cards(tipo) values('estoque_geral');
      insert into permissoes select '${id(1)}',id,true from cards;
      create function usuario_ativo() returns boolean language sql as $$ select true $$;
      create function is_admin() returns boolean language sql as $$ select current_setting('test.admin')='yes' $$;
      create function escopo_terminal(uuid) returns boolean language sql as $$ select $1::text=current_setting('test.terminal') $$;
      create function pode_acessar_card_tipo(text) returns boolean language sql as $$ select current_setting('test.module')='yes' $$;
      set test.admin='yes'; set test.terminal='${id(1)}'; set test.module='yes';`)
    for (const file of ['122_telemetria_veeder.sql', '123_tanques_ao_vivo.sql']) {
      await db.exec(await readFile(new URL('../supabase/migrations/' + file, import.meta.url), 'utf8'))
    }
    assert.equal((await db.query('select p.permitido from permissoes p join cards c on c.id=p.id_sessao where c.tipo=\'tanques_ao_vivo\'')).rows[0].permitido, true)
    await db.exec(`insert into telemetria_coletores(id,terminal_id,nome,token_hash,criado_por) values
      ('${id(3)}','${id(1)}','PC',repeat('a',64),'${id(1)}'),('${id(4)}','${id(2)}','PC2',repeat('b',64),'${id(1)}');
      insert into telemetria_leituras(coletor_id,terminal_id,id,coletado_em,relogio_equipamento,tanques,relatorio)
      select '${id(3)}','${id(1)}',gen_random_uuid(),now()-make_interval(secs=>s),'sem fuso',
        jsonb_build_array(jsonb_build_object('number',3,'volume',48000+s,'temperature',30)),'I20100' from generate_series(1,1800) s;
      set role authenticated;`)
    await db.exec(`select validar_tanque_telemetria('${id(3)}',3,'${id(10)}',true);`)
    let mapping = (await db.query('select * from telemetria_tanques')).rows[0]
    assert.equal(Number(mapping.capacidade_litros), 60000)
    assert.equal(mapping.validado, true)
    await assert.rejects(db.exec(`select validar_tanque_telemetria('${id(3)}',3,'${id(20)}',true)`), /outra base/)
    await assert.rejects(db.exec(`select validar_tanque_telemetria('${id(3)}',99,'${id(10)}',true)`), /ainda não recebido/)
    const history = (await db.query(`select * from historico_tanque_telemetria('${id(3)}',3,1)`)).rows
    assert.ok(history.length >= 30 && history.length <= 31)
    assert.ok(Number(history.at(-1).volume) <= 48060)
    assert.equal((await db.query(`select * from historico_tanque_telemetria('${id(4)}',3,1)`)).rows.length, 0)
    await assert.rejects(db.query(`select * from historico_tanque_telemetria('${id(3)}',3,48)`), /Período/)
    await db.exec('set test.admin=\'no\';')
    await assert.rejects(db.exec(`select validar_tanque_telemetria('${id(3)}',3,'${id(10)}',false)`), /administradores/)
    await assert.rejects(db.exec('update telemetria_tanques set validado=true'), /permission denied/)
    await db.exec('set test.module=\'no\';')
    assert.equal((await db.query(`select * from historico_tanque_telemetria('${id(3)}',3,1)`)).rows.length, 0)
    await db.exec(`set test.module='yes'; set test.terminal='${id(2)}';`)
    assert.equal((await db.query(`select * from historico_tanque_telemetria('${id(3)}',3,1)`)).rows.length, 0)
    assert.equal((await db.query('select * from telemetria_tanques')).rows.length, 0)
    await db.exec(`reset role; update tanques set capacidade=65000 where id='${id(10)}';`)
    mapping = (await db.query('select * from telemetria_tanques')).rows[0]
    assert.equal(mapping.validado, false)
    assert.equal(Number(mapping.capacidade_litros), 60000)
    await db.exec('set role anon;')
    await assert.rejects(db.query(`select * from historico_tanque_telemetria('${id(3)}',3,1)`), /permission denied/)
  } finally { await db.close() }
})
