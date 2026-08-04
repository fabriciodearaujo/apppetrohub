/** Escapa valor para CSV (separador `;` — Excel pt-BR). */
export function csvCell(value: unknown): string {
  if (value == null) return ''
  const s = String(value)
  if (/[;"\n\r]/.test(s)) return `"${s.replace(/"/g, '""')}"`
  return s
}

export function toCsv(headers: string[], rows: unknown[][]) {
  const lines = [
    headers.map(csvCell).join(';'),
    ...rows.map(r => r.map(csvCell).join(';'))
  ]
  return `\uFEFF${lines.join('\r\n')}`
}

export function downloadCsv(filename: string, headers: string[], rows: unknown[][]) {
  if (!import.meta.client) return
  const blob = new Blob([toCsv(headers, rows)], { type: 'text/csv;charset=utf-8' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename.endsWith('.csv') ? filename : `${filename}.csv`
  a.click()
  URL.revokeObjectURL(url)
}

export function stampFilename(prefix: string) {
  const d = new Date()
  const p = [
    d.getFullYear(),
    String(d.getMonth() + 1).padStart(2, '0'),
    String(d.getDate()).padStart(2, '0'),
    String(d.getHours()).padStart(2, '0'),
    String(d.getMinutes()).padStart(2, '0')
  ].join('')
  return `${prefix}_${p}.csv`
}
