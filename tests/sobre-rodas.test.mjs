import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parse, compileTemplate } from '@vue/compiler-sfc'
import { validarParcelasRodas } from '../app/utils/sobreRodas.ts'

const read = file => readFileSync(new URL('../' + file, import.meta.url), 'utf8')
const fn = (file, name) => {
  const src = read('supabase/migrations/' + file)
  const start = src.indexOf('create or replace function public.' + name + '()')
  assert.ok(start >= 0)
  return src.slice(start, src.indexOf('$$;', start) + 3)
}
test('templates e distribuição de recebimento', () => {
  for (const file of ['app/components/RecebimentoSobreRodas.vue', 'app/pages/estoques/sobre-rodas.vue', 'app/pages/operacao/certificados/index.vue', 'app/pages/operacao/certificados/ordem/[id].vue', 'app/pages/estoques/geral.vue']) {
    const { descriptor, errors } = parse(read(file))
    assert.deepEqual(errors, [])
    assert.deepEqual(compileTemplate({ source: descriptor.template.content, filename: file, id: file }).errors, [])
  }
  const p = { movimentacao_id: 'm', compartimento: 1, placa: 'ABC1D23', volume_amb: 10000 }
  assert.equal(validarParcelasRodas([p], 30000), null)
  assert.match(validarParcelasRodas([p, p], 30000), /repetido/)
  assert.match(validarParcelasRodas([p], 9000), /ultrapassa/)
})
test('banco: recebimento dividido, transferência, isolamento, cancelamento e idempotência', { skip: !process.env.PGLITE_MODULE }, async () => {
  const { PGlite } = await import(pathToFileURL(process.env.PGLITE_MODULE).href)
  const db = new PGlite()
  const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`
  const tid = '54f7f5f0-f19e-4cfd-b40e-202dda3cd14c'
  try {
    await db.exec(`create role anon; create role authenticated; create schema auth;
      create function auth.uid() returns uuid language sql as $$select '${id(1)}'::uuid$$;
      create function usuario_ativo() returns boolean language sql as $$select true$$;
      create function escopo_terminal(uuid) returns boolean language sql as $$select $1='${tid}'::uuid$$;
      create function pode_escrever_tabela(text) returns boolean language sql as $$select current_setting('test.permissao',true)='sim'$$;
      set test.permissao='sim';
      create table usuarios(id uuid primary key); insert into usuarios values('${id(1)}');
      create table empresas(id uuid primary key);
      create table terminais(id uuid primary key); insert into terminais values('${tid}'),('${id(9)}');
      create table produtos(id uuid primary key,nome text); insert into produtos values('${id(2)}','Gasolina C');
      create table terminal_produtos_comerciais(terminal_id uuid,produto_id uuid,permite_compra boolean);
      insert into terminal_produtos_comerciais values('${tid}','${id(2)}',true);
      create table tanques(id uuid primary key,terminal_id uuid,produto_id uuid,referencia text,capacidade numeric,lastro numeric,status text);
      insert into tanques values('${id(3)}','${tid}','${id(2)}','TQ-01',25000,800,'Em operação');
      create table produto_composicoes(id uuid,produto_id uuid,ativo boolean,vigencia_inicio date,vigencia_fim date);
      create table produto_composicao_itens(composicao_id uuid,componente_produto_id uuid,percentual numeric);
      create table movimentacoes(id uuid primary key,ordem_id uuid,produto_id uuid,empresa_id uuid,tipo_op text,terminal_dest_id uuid,n_compartimento int,compartimentos jsonb,nota_fiscal text,
        qtd_faturada numeric,saida_amb numeric,entrada_amb numeric,saida_vinte numeric,entrada_vinte numeric,status_circuito_orig text,status_circuito_dest text,data_carga timestamptz,data_descarga timestamptz,created_at timestamptz default now(),cliente text);
      insert into movimentacoes(id,ordem_id,produto_id,tipo_op,terminal_dest_id,n_compartimento,compartimentos,nota_fiscal,qtd_faturada) values('${id(4)}','${id(5)}','${id(2)}','compra','${tid}',1,'[]','123',30000);
      create table ordens_analises(id uuid primary key default gen_random_uuid(),numero_controle int default 1,ordem_id uuid,produto_id uuid,terminal_id uuid,tanque_id uuid,movimentacao_id uuid,tipo_analise text,status text,
        destino_ambiente numeric,destino_20c numeric,origem_ambiente numeric,origem_20c numeric,componentes_estoque jsonb default '[]',modo_estoque_composto text default 'produto_misturado',data_analise date,created_at timestamptz default now(),cancelada_em timestamptz,cancelada_por uuid,motivo_cancelamento text);
      create table cacl(id uuid,tanque_id uuid,status text,data date,horario_final time);
      create table movimentacoes_tanque(id uuid primary key default gen_random_uuid(),tanque_id uuid,produto_id uuid,empresa_id uuid,terminal_id uuid,movimentacao_id uuid,analise_id uuid,cacl_id uuid,bombeio_id uuid,
        data_mov timestamptz,descricao text,tipo_mov text,cliente text,entrada_amb numeric default 0,entrada_vinte numeric default 0,saida_amb numeric default 0,saida_vinte numeric default 0);
      create unique index mt_cert on movimentacoes_tanque(analise_id,movimentacao_id,tanque_id) where analise_id is not null;
      create function registrar_auditoria_operacional() returns trigger language plpgsql as $$begin return new;end$$;`)
    await db.exec(fn('073_componentes_separados_por_terminal.sql', 'validar_integridade_certificado_estoque'))
    await db.exec(fn('042_composicao_produtos_estoque.sql', 'sincronizar_saida_certificado_tanque'))
    await db.exec(fn('032_protecao_livro_estoque.sql', 'validar_livro_estoque'))
    await db.exec(`create trigger ordens_analises_validar_integridade_estoque before insert or update on ordens_analises for each row execute function validar_integridade_certificado_estoque();
      create trigger ordens_analises_sincronizar_saida_tanque after insert or update on ordens_analises for each row execute function sincronizar_saida_certificado_tanque();
      create trigger movimentacoes_tanque_validar_livro before insert or update or delete on movimentacoes_tanque for each row execute function validar_livro_estoque();`)
    await db.exec(read('supabase/migrations/115_estoque_sobre_rodas.sql'))
    const parcelas = [{ movimentacao_id: id(4), compartimento: 1, placa: 'ABC1D23', volume_amb: 10000 }]
    const receber = () => db.query(`insert into ordens_analises(id,ordem_id,produto_id,terminal_id,tanque_id,movimentacao_id,tipo_analise,status,destino_ambiente,destino_20c,recebimento_rodas,recebimento_efetivo)
      values($1,$2,$3,$4,$5,$6,'destino','concluida',30000,29700,$7,'2026-01-01T10:00:00Z')`, [id(6), id(5), id(2), tid, id(3), id(4), JSON.stringify(parcelas)])
    await receber()
    const lote = (await db.query('select * from rodas_lotes')).rows[0]
    const soma = async () => Number((await db.query('select sum(entrada_vinte-saida_vinte) n from movimentacoes_tanque')).rows[0].n)
    assert.equal(await soma(), 19800)
    assert.equal(Number(lote.volume_20), 9900)
    assert.equal(Number((await db.query('select entrada_vinte from movimentacoes')).rows[0].entrada_vinte), 29700)
    const descarregar = (key, amb, v20, date = '2026-01-02T10:00:00Z') => db.query('select descarregar_sobre_rodas($1,$2,$3,$4,$5,$6,$7)', [key, lote.id, id(3), date, amb, v20, 'Apuração conferida'])
    await descarregar(id(10), 4000, 3960)
    await descarregar(id(10), 4000, 3960)
    assert.equal(await soma(), 23760)
    assert.equal((await db.query('select count(*) n from rodas_descargas')).rows[0].n, 1)
    await assert.rejects(descarregar(id(10), 4000, 3900), /outros dados/)
    await assert.rejects(descarregar(id(11), 10000, 10000), /superior ao saldo/)
    await assert.rejects(descarregar(id(11), 2000, 1980), /Capacidade insuficiente/)
    await assert.rejects(db.exec(`update ordens_analises set status='cancelada' where id='${id(6)}'`), /descarga posterior/)
    await assert.rejects(db.exec(`update ordens_analises set recebimento_rodas='[]' where id='${id(6)}'`), /imutável/)
    await db.exec(`insert into cacl values('${id(12)}','${id(3)}','emitido','2026-01-03','23:00')`)
    await assert.rejects(descarregar(id(11), 500, 495), /fechado/)
    await db.exec('set test.permissao=nao')
    await assert.rejects(descarregar(id(11), 500, 495), /permissão/)
    await db.exec('set test.permissao=sim')
    await assert.rejects(db.query('select consultar_sobre_rodas($1)', [id(9)]), /autorizado/)
    const consulta = (await db.query('select consultar_sobre_rodas($1) r', [tid])).rows[0].r
    assert.equal(Number(consulta.posicoes[0].tanques_20) + Number(consulta.posicoes[0].sobre_rodas_20), 29700)
    // Retenção integral não toca o tanque; cancelamento sem descarga preserva o histórico.
    await db.exec(`insert into movimentacoes(id,ordem_id,produto_id,tipo_op,terminal_dest_id,n_compartimento,compartimentos,nota_fiscal,qtd_faturada)
      values('${id(20)}','${id(21)}','${id(2)}','compra','${tid}',1,'[]','124',10000)`)
    const integral = [{ movimentacao_id: id(20), compartimento: 1, placa: 'DEF4G56', volume_amb: 10000 }]
    await db.query(`insert into ordens_analises(id,ordem_id,produto_id,terminal_id,tanque_id,movimentacao_id,tipo_analise,status,destino_ambiente,destino_20c,recebimento_rodas,recebimento_efetivo)
      values($1,$2,$3,$4,$5,$6,'destino','concluida',10000,9900,$7,'2026-01-04T10:00:00Z')`, [id(22), id(21), id(2), tid, id(3), id(20), JSON.stringify(integral)])
    assert.equal(await soma(), 23760)
    await db.exec(`update ordens_analises set status='cancelada',cancelada_em=now() where id='${id(22)}'`)
    assert.equal((await db.query('select cancelado from rodas_lotes where analise_id=$1', [id(22)])).rows[0].cancelado, true)
    // Após liberar capacidade, a última descarga zera o saldo sem criar compra.
    await db.exec(`update tanques set capacidade=60000 where id='${id(3)}'`)
    await descarregar(id(30), 6000, 5940, '2026-01-04T11:00:00Z')
    assert.equal(await soma(), 29700)
    assert.equal((await db.query('select consultar_sobre_rodas($1) r', [tid])).rows[0].r.posicoes[0].sobre_rodas_20, 0)
    // Fluxo legado, sem retenção, continua com toda a entrada física.
    await db.exec(`insert into movimentacoes(id,ordem_id,produto_id,tipo_op,terminal_dest_id,n_compartimento,compartimentos,nota_fiscal,qtd_faturada)
      values('${id(40)}','${id(41)}','${id(2)}','compra','${tid}',1,'[]','125',1000);
      insert into ordens_analises(id,ordem_id,produto_id,terminal_id,tanque_id,movimentacao_id,tipo_analise,status,destino_ambiente,destino_20c)
      values('${id(42)}','${id(41)}','${id(2)}','${tid}','${id(3)}','${id(40)}','destino','concluida',1000,990);`)
    assert.equal(await soma(), 30690)
    await db.exec('grant select,update,delete on movimentacoes_tanque to authenticated')
    await db.exec('set role authenticated')
    await assert.rejects(db.exec('delete from rodas_lotes'), /permission denied/)
    await assert.rejects(db.exec(`update movimentacoes_tanque set entrada_vinte=1 where rodas_descarga_id='${id(10)}'`), /rotina própria/)
  } finally { await db.close() }
})
