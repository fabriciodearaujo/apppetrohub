// Executar com PGLITE_MODULE apontando para o módulo PGlite instalado fora do app.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import { pathToFileURL } from 'node:url'

test('migration: captura transacional, privacidade, RLS e proteção de escrita', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  try {
    await db.exec(`
      create role anon; create role authenticated; create role service_role;
      create schema auth;
      create function auth.uid() returns uuid language sql as $$ select nullif(current_setting('test.uid', true),'')::uuid $$;
      grant usage on schema auth to authenticated;
      create table public.usuarios (id uuid primary key, nome text, nivel int, status text);
      create table public.terminais (id uuid primary key, nome text);
      create table public.tanques (id uuid primary key, terminal_id uuid);
      create table public.cards (tipo text unique, titulo text, sessao text, descricao text, icone text, ordem int);
      create function public.is_admin() returns boolean language sql security definer as $$ select exists(select 1 from public.usuarios where id=auth.uid() and nivel=3) $$;
      create function public.usuario_ativo() returns boolean language sql security definer as $$ select exists(select 1 from public.usuarios where id=auth.uid() and status='ativo') $$;
      insert into usuarios values ('00000000-0000-0000-0000-000000000001','Admin',3,'ativo'), ('00000000-0000-0000-0000-000000000002','Operador',1,'ativo'), ('00000000-0000-0000-0000-000000000003','Gestor',2,'ativo');
    `)
    for (const tabela of ['cacl', 'ordens_analises', 'ordens', 'movimentacoes', 'movimentacoes_tanque', 'notas_fiscais', 'bombeios', 'medicoes', 'temp_e_dens', 'permissoes', 'usuario_terminais']) {
      await db.exec(`create table public.${tabela} (id uuid default gen_random_uuid(), status text, numero_controle int, data date, terminal_id uuid, nota_fiscal text, senha text, updated_at timestamptz)`)
    }
    await db.exec(readFileSync(new URL('../supabase/migrations/110_auditoria_operacional.sql', import.meta.url), 'utf8'))
    await db.exec(`set test.uid = '00000000-0000-0000-0000-000000000002';
      set request.headers = '{"x-forwarded-for":"203.0.113.5, 10.0.0.1","authorization":"SEGREDO"}';
      insert into cacl (status,numero_controle,data,senha) values ('pendente',10,'2026-11-03','SEGREDO');
      update cacl set status='emitido';
      update cacl set updated_at=now();`)
    let result = await db.query('select * from auditoria_eventos order by ocorrido_em')
    assert.equal(result.rows.length, 2)
    assert.equal(result.rows[1].acao, 'emitiu')
    assert.equal(result.rows[1].usuario_nome, 'Operador')
    assert.equal(result.rows[1].data_operacional, '2026-11-03')
    assert.equal(result.rows[1].ip_informado, '203.0.113.5')
    assert.ok(!JSON.stringify(result.rows).includes('SEGREDO'))
    await db.exec(`begin; update cacl set status='cancelado'; rollback;`)
    assert.equal((await db.query('select * from auditoria_eventos')).rows.length, 2)
    await db.exec('set role authenticated')
    assert.equal((await db.query('select * from auditoria_eventos')).rows.length, 0)
    await db.exec(`set test.uid='00000000-0000-0000-0000-000000000003'`)
    assert.equal((await db.query('select * from auditoria_eventos')).rows.length, 0)
    await db.exec(`set test.uid='00000000-0000-0000-0000-000000000001'`)
    assert.equal((await db.query('select * from auditoria_eventos')).rows.length, 2)
    for (const sql of ['delete from auditoria_eventos', 'update auditoria_eventos set usuario_nome=\'forjado\'', 'insert into auditoria_eventos (usuario_nome) values (\'forjado\')', 'truncate auditoria_eventos']) {
      await assert.rejects(db.exec(sql), /permission denied/)
    }
    await db.exec(`reset role; update usuarios set status='bloqueado' where nivel=3; set role authenticated`)
    assert.equal((await db.query('select * from auditoria_eventos')).rows.length, 0)
    await db.exec(`reset role; set test.uid=''; delete from cacl`)
    result = await db.query('select * from auditoria_eventos where acao=\'excluiu\'')
    assert.equal(result.rows[0].origem, 'servico_ou_sql')
    assert.equal(result.rows[0].usuario_id, null)
    await db.exec('insert into notas_fiscais(nota_fiscal) values (\'123\'); update notas_fiscais set nota_fiscal=\'456\'')
    assert.equal((await db.query('select depois->>\'nota_fiscal\' as nf from auditoria_eventos where tabela=\'notas_fiscais\' and acao=\'alterou\'')).rows[0].nf, '456')
  } finally {
    await db.close()
  }
})
