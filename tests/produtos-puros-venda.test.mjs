import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import { pathToFileURL } from 'node:url'

test('habilita puros ativos pela regra existente, sem alterar compostos/inativos', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  try {
    await db.exec(`create table produtos(id uuid primary key, ativo boolean, venda_direta boolean default false, permite_venda boolean default false, permite_compra boolean default true, permite_transferencia boolean default true);
      create table produto_composicoes(produto_id uuid,ativo boolean);
      insert into produtos(id,ativo) values ('00000000-0000-0000-0000-000000000001',true),('00000000-0000-0000-0000-000000000002',true),('00000000-0000-0000-0000-000000000003',false);
      update produtos set permite_venda=true,permite_compra=false,permite_transferencia=false where id='00000000-0000-0000-0000-000000000002';
      insert into produto_composicoes values('00000000-0000-0000-0000-000000000002',true);`)
    const regras = readFileSync(new URL('../supabase/migrations/046_produtos_puros_compostos.sql', import.meta.url), 'utf8').split('do $$')[0]
    await db.exec(regras)
    const migration = readFileSync(new URL('../supabase/migrations/113_habilitar_venda_produtos_puros.sql', import.meta.url), 'utf8')
    await db.exec(migration)
    const { rows } = await db.query('select venda_direta,permite_venda,permite_compra,permite_transferencia from produtos order by id')
    assert.deepEqual(rows, [
      { venda_direta: true, permite_venda: true, permite_compra: true, permite_transferencia: true },
      { venda_direta: false, permite_venda: true, permite_compra: false, permite_transferencia: false },
      { venda_direta: false, permite_venda: false, permite_compra: true, permite_transferencia: true }
    ])
    await db.exec(migration)
    assert.equal((await db.query('select count(*) n from produto_composicoes')).rows[0].n, 1)
  } finally { await db.close() }
})
