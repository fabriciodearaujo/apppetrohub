/**
 * Converte as 4 planilhas TCV/TCD (matriz wide) em CSV + SQL seed (formato longo).
 *
 * Uso:
 *   node scripts/import-tabelas-conversao.mjs [pasta-xlsx]
 * Default: C:/Users/allan/Downloads/tabelas
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import XLSX from 'xlsx'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const root = path.resolve(__dirname, '..')
const srcDir = process.argv[2] || 'C:/Users/allan/Downloads/tabelas'
const outCsvDir = path.join(root, 'supabase', 'seed_data')
const outSql = path.join(root, 'supabase', 'seed_tcv_tcd.sql')

function normDens(v) {
  const n = Number(v)
  if (!Number.isFinite(n)) return null
  return n < 10 ? Number((n * 1000).toFixed(4)) : Number(n.toFixed(4))
}

function isTempLabel(v) {
  return typeof v === 'string' && /temp/i.test(v)
}

function findTempHeaderRow(rows) {
  for (let i = 0; i < Math.min(rows.length, 8); i++) {
    if (isTempLabel(rows[i]?.[0])) return i
  }
  return -1
}

function countDensHeaders(row) {
  if (!row) return 0
  let n = 0
  for (let i = 1; i < row.length; i++) {
    const v = row[i]
    if (typeof v === 'number' && Number.isFinite(v) && ((v >= 0.65 && v < 2) || (v >= 650 && v < 2000))) n++
  }
  return n
}

/** Escolhe a melhor linha de densidades (ex. TCV álcool tem dens na linha acima do Temp.Obs.). */
function resolveDensRow(rows, headerIdx) {
  const prevRow = headerIdx > 0 ? rows[headerIdx - 1] : null
  // Linha só de densidades (col A vazia) imediatamente acima do Temp.Obs.
  if (prevRow && prevRow[0] == null && countDensHeaders(prevRow) >= 3) {
    return headerIdx - 1
  }
  return headerIdx
}

function densHeaderAt(rows, densRowIdx, col) {
  const v = rows[densRowIdx]?.[col]
  if (typeof v === 'number' && Number.isFinite(v)) {
    if ((v >= 0.65 && v < 2) || (v >= 650 && v < 2000)) return v
  }
  return null
}

function melt(rows, { valueAs }) {
  const headerIdx = findTempHeaderRow(rows)
  if (headerIdx < 0) throw new Error('Linha Temp.Obs. não encontrada')

  const densRowIdx = resolveDensRow(rows, headerIdx)
  const maxCols = Math.max(...rows.map(r => (r || []).length))
  const densByCol = []
  for (let c = 1; c < maxCols; c++) {
    densByCol[c] = densHeaderAt(rows, densRowIdx, c)
  }

  const out = []
  for (let r = headerIdx + 1; r < rows.length; r++) {
    const row = rows[r] || []
    const tempRaw = row[0]
    // Number(null) e Number('') resultam em zero. Sem esta barreira, linhas de
    // continuação sem temperatura contaminam a TCD com registros artificiais a 0 °C.
    if (tempRaw == null || tempRaw === '') continue
    const temp = Number(tempRaw)
    if (!Number.isFinite(temp)) continue
    for (let c = 1; c < maxCols; c++) {
      const densRaw = densByCol[c]
      if (densRaw == null) continue
      const cell = row[c]
      if (cell == null || cell === '') continue
      const val = Number(cell)
      if (!Number.isFinite(val)) continue
      const dens = normDens(densRaw)
      if (dens == null) continue
      if (valueAs === 'dens20') {
        const dens20 = normDens(val)
        if (dens20 == null) continue
        out.push({ temperatura_obs: temp, densid_obs: dens, densid_vinte: dens20 })
      } else {
        // FCV — dens do header = dens 20 (ou dens chave da tabela)
        out.push({ temperatura_obs: temp, densid_vinte: dens, fcv: Number(val.toFixed(6)) })
      }
    }
  }
  return out
}

function readSheet(file) {
  const wb = XLSX.readFile(path.join(srcDir, file), { cellDates: false })
  const sh = wb.Sheets[wb.SheetNames[0]]
  return XLSX.utils.sheet_to_json(sh, { header: 1, defval: null, raw: true })
}

function writeCsv(file, rows, columns) {
  const lines = [columns.join(',')]
  for (const row of rows) {
    lines.push(columns.map(c => row[c]).join(','))
  }
  fs.writeFileSync(file, lines.join('\n') + '\n', 'utf8')
}

function sqlNum(n) {
  if (!Number.isFinite(n)) return 'null'
  return String(n)
}

function batchInsert(table, columns, rows, batchSize = 500) {
  const parts = []
  for (let i = 0; i < rows.length; i += batchSize) {
    const chunk = rows.slice(i, i + batchSize)
    const values = chunk.map(r => `(${columns.map(c => sqlNum(r[c])).join(', ')})`).join(',\n  ')
    parts.push(
      `insert into public.${table} (${columns.join(', ')}) values\n  ${values}\n` +
      `on conflict do nothing;`
    )
  }
  return parts.join('\n\n')
}

fs.mkdirSync(outCsvDir, { recursive: true })

const files = {
  tcd_alcool: 'tcd_anidro_hidratado.xlsx',
  tcv_alcool: 'tcv_anidro_hidratado.xlsx',
  tcd_petroleo: 'tcd_gasolia_diesel.xlsx',
  tcv_petroleo: 'tcv_gasolina_diesel.xlsx'
}

for (const f of Object.values(files)) {
  if (!fs.existsSync(path.join(srcDir, f))) {
    console.error('Arquivo ausente:', path.join(srcDir, f))
    process.exit(1)
  }
}

const tcdAlcool = melt(readSheet(files.tcd_alcool), { valueAs: 'dens20' })
const tcdPet = melt(readSheet(files.tcd_petroleo), { valueAs: 'dens20' })
const tcvPet = melt(readSheet(files.tcv_petroleo), { valueAs: 'fcv' })

// TCV álcool: dens header = dens 20; densid_obs null; grau null
const tcvAlcoolRaw = melt(readSheet(files.tcv_alcool), { valueAs: 'fcv' })
const tcvAlcool = tcvAlcoolRaw.map(r => ({
  temp_obs: r.temperatura_obs,
  densid_obs: null,
  fcv: r.fcv,
  densid_vinte: r.densid_vinte,
  grau_alcol_gl: null
}))

writeCsv(path.join(outCsvDir, 'tcd_alcool.csv'), tcdAlcool, ['temperatura_obs', 'densid_obs', 'densid_vinte'])
writeCsv(path.join(outCsvDir, 'tcd_petroleo.csv'), tcdPet, ['temperatura_obs', 'densid_obs', 'densid_vinte'])
writeCsv(path.join(outCsvDir, 'tcv_petroleo.csv'), tcvPet, ['temperatura_obs', 'densid_vinte', 'fcv'])
writeCsv(
  path.join(outCsvDir, 'tcv_alcool.csv'),
  tcvAlcool.map(r => ({ ...r, densid_obs: '' })),
  ['temp_obs', 'densid_obs', 'fcv', 'densid_vinte', 'grau_alcol_gl']
)

const sql = `-- Petrohub — Seed oficial TCV/TCD (gerado por scripts/import-tabelas-conversao.mjs)
-- Fonte: ${srcDir.replace(/\\/g, '/')}
-- Contagens: tcd_alcool=${tcdAlcool.length}, tcv_alcool=${tcvAlcool.length}, tcd_petroleo=${tcdPet.length}, tcv_petroleo=${tcvPet.length}
-- Rode APÓS migrations 012 e 013. Substitui qualquer seed amostral (TRUNCATE).

truncate table public.tcd_alcool, public.tcv_alcool, public.tcd_petroleo, public.tcv_petroleo;

${batchInsert('tcd_alcool', ['temperatura_obs', 'densid_obs', 'densid_vinte'], tcdAlcool)}

${batchInsert('tcv_alcool', ['temp_obs', 'densid_obs', 'fcv', 'densid_vinte', 'grau_alcol_gl'], tcvAlcool)}

${batchInsert('tcd_petroleo', ['temperatura_obs', 'densid_obs', 'densid_vinte'], tcdPet)}

${batchInsert('tcv_petroleo', ['temperatura_obs', 'densid_vinte', 'fcv'], tcvPet)}
`

fs.writeFileSync(outSql, sql, 'utf8')

console.log('OK')
console.log('  tcd_alcool   ', tcdAlcool.length)
console.log('  tcv_alcool   ', tcvAlcool.length)
console.log('  tcd_petroleo ', tcdPet.length)
console.log('  tcv_petroleo ', tcvPet.length)
console.log('CSV →', outCsvDir)
console.log('SQL →', outSql)
console.log('SQL size MB →', (fs.statSync(outSql).size / 1024 / 1024).toFixed(2))
