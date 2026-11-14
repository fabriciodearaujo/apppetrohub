import type { Database } from '~/types/database.types'

type Cacl = Database['public']['Tables']['cacl']['Row']

export interface DadosPdfCacl {
  cacl: Cacl
  terminal: string
  tanque: string
  produto: string
}

function textoSeguro(value: unknown): string {
  return String(value ?? '—')
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[–—−]/g, '-')
    .replace(/[^\x20-\x7e]/g, '?')
}

function numero(value: number | null | undefined, casas = 2): string {
  return value == null ? '-' : value.toLocaleString('pt-BR', { minimumFractionDigits: casas, maximumFractionDigits: casas })
}

function dataBr(value: string | null): string {
  if (!value) return '-'
  const [ano, mes, dia] = value.slice(0, 10).split('-')
  return ano && mes && dia ? `${dia}/${mes}/${ano}` : textoSeguro(value)
}

export async function gerarPdfCacl({ cacl, terminal, tanque, produto }: DadosPdfCacl): Promise<Uint8Array> {
  const { PDFDocument, StandardFonts, rgb } = await import('pdf-lib')
  const pdf = await PDFDocument.create()
  const page = pdf.addPage([595.28, 841.89])
  const regular = await pdf.embedFont(StandardFonts.Helvetica)
  const bold = await pdf.embedFont(StandardFonts.HelveticaBold)
  const azul = rgb(0.08, 0.19, 0.36)
  const cinza = rgb(0.38, 0.43, 0.5)
  const claro = rgb(0.94, 0.96, 0.98)
  const preto = rgb(0.13, 0.17, 0.22)
  const margem = 42
  const largura = 595.28 - margem * 2

  function linha(texto: string, x: number, y: number, tamanho = 10, negrito = false, cor = preto) {
    page.drawText(textoSeguro(texto), { x, y, size: tamanho, font: negrito ? bold : regular, color: cor })
  }
  function campo(rotulo: string, valor: string, x: number, y: number) {
    linha(rotulo.toUpperCase(), x, y, 8, true, cinza)
    linha(valor, x, y - 15, 10, false, preto)
  }
  function separador(y: number) {
    page.drawLine({ start: { x: margem, y }, end: { x: margem + largura, y }, thickness: 0.7, color: rgb(0.82, 0.85, 0.89) })
  }

  page.drawRectangle({ x: 0, y: 748, width: 595.28, height: 93, color: azul })
  linha('PETROHUB  /  CONTROLE DE ESTOQUE', margem, 803, 10, true, rgb(1, 1, 1))
  linha(`CACL #${cacl.numero_controle ?? '-'}`, margem, 772, 22, true, rgb(1, 1, 1))
  const status = cacl.status === 'emitido' ? 'EMITIDO' : textoSeguro(cacl.status).toUpperCase()
  linha(status, 467, 777, 10, true, rgb(1, 1, 1))

  campo('Terminal', terminal, margem, 716)
  campo('Tanque', tanque, 300, 716)
  campo('Produto', produto, margem, 676)
  campo('Tipo', cacl.tipo, 300, 676)
  campo('Dia de apuracao', dataBr(cacl.data), margem, 636)
  campo('Abertura seguinte', dataBr(cacl.data_abertura), 300, 636)
  separador(603)

  linha('MEDICOES DO TANQUE', margem, 580, 11, true, azul)
  page.drawRectangle({ x: margem, y: 547, width: largura, height: 23, color: claro })
  linha('Parametro', margem + 9, 555, 9, true)
  linha('Inicial', 326, 555, 9, true)
  linha('Final', 452, 555, 9, true)

  const medicoes: Array<[string, string, string]> = [
    ['Horario', cacl.horario_inicial?.slice(0, 5) || '-', cacl.horario_final?.slice(0, 5) || '-'],
    ['Altura (cm)', numero(cacl.altura_total_cm_inicial, 1), numero(cacl.altura_total_cm_final, 1)],
    ['Temperatura tanque (C)', numero(cacl.temperatura_tanque_inicial, 1), numero(cacl.temperatura_tanque_final, 1)],
    ['Temperatura amostra (C)', numero(cacl.temperatura_amostra_inicial, 1), numero(cacl.temperatura_amostra_final, 1)],
    ['Densidade observada', numero(cacl.densidade_observada_inicial, 4), numero(cacl.densidade_observada_final, 4)],
    ['Densidade a 20 C', numero(cacl.densidade_20_inicial, 4), numero(cacl.densidade_20_final, 4)],
    ['Fator de correcao', numero(cacl.fator_correcao_inicial, 4), numero(cacl.fator_correcao_final, 4)],
    ['Volume ambiente (L)', numero(cacl.volume_ambiente_inicial), numero(cacl.volume_ambiente_final)],
    ['Volume a 20 C (L)', numero(cacl.volume_20_inicial), numero(cacl.volume_20_final)]
  ]
  medicoes.forEach(([rotulo, inicial, final], index) => {
    const y = 530 - index * 22
    linha(rotulo, margem + 9, y, 9)
    linha(inicial, 326, y, 9)
    linha(final, 452, y, 9)
    separador(y - 7)
  })

  linha('APURACAO DO DIA', margem, 304, 11, true, azul)
  campo('Entradas a 20 C', `${numero(cacl.total_entradas)} L`, margem, 282)
  campo('Saidas a 20 C', `${numero(cacl.total_saidas)} L`, 300, 282)
  campo('Resultado do dia a 20 C', cacl.resultado_dia_20 == null ? 'Sem abertura anterior' : `${numero(cacl.resultado_dia_20)} L`, margem, 237)
  campo('Sobra / perda a 20 C', `${numero(cacl.sobra_perda)} L`, 300, 237)

  separador(187)
  linha('OBSERVACOES', margem, 169, 9, true, cinza)
  const observacao = textoSeguro(cacl.observacoes || 'Sem observacoes.')
  const max = 94
  for (let i = 0; i < Math.min(3, Math.ceil(observacao.length / max)); i++) {
    linha(observacao.slice(i * max, (i + 1) * max), margem, 151 - i * 14, 8)
  }

  separador(75)
  linha(`Registro: ${cacl.id}`, margem, 58, 7, false, cinza)
  linha(`Gerado em ${new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })}`, margem, 45, 7, false, cinza)
  linha('Documento gerado a partir dos dados registrados no PetroHub.', margem, 32, 7, false, cinza)

  return pdf.save()
}
