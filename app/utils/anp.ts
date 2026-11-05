export const CDP_POSTOS = 'https://cdp.anp.gov.br/ords/r/cdp_apex/consulta-dados-publicos-cdp/consulta-de-postos-lista'
export const API_ANP = 'https://revendedoresapi.anp.gov.br/v1/combustivel'

export interface ResultadoAnp {
  estado: 'encontrado' | 'nao_encontrado' | 'indisponivel' | 'nao_aplicavel'
  mensagem: string
  cnpj: string
  consultadoEm: string
  razaoSocial?: string
  autorizacao?: string
  bandeira?: string
  statusSIGAF?: string
  produtos?: string[]
  consultaId?: string
}

export function cnpjValido(valor: string) {
  if (!/^\d{14}$/.test(valor) || /^(\d)\1+$/.test(valor)) return false
  const digito = (base: string) => {
    let peso = base.length - 7
    const soma = [...base].reduce((total, n) => {
      const parcial = total + Number(n) * peso
      peso = peso === 2 ? 9 : peso - 1
      return parcial
    }, 0)
    const resto = soma % 11
    return resto < 2 ? 0 : 11 - resto
  }
  return Number(valor[12]) === digito(valor.slice(0, 12)) && Number(valor[13]) === digito(valor.slice(0, 13))
}

const objeto = (valor: unknown): Record<string, unknown> => valor && typeof valor === 'object' && !Array.isArray(valor) ? valor as Record<string, unknown> : {}
const texto = (valor: unknown) => typeof valor === 'string' ? valor.trim().slice(0, 500) : ''

/** O retorno cadastral não constitui autorização automática de venda. */
export function interpretarAnp(payload: unknown, cnpj: string, consultadoEm: string): ResultadoAnp {
  const resposta = objeto(payload)
  const base = { cnpj, consultadoEm }
  if (resposta.succeeded !== true || resposta.status !== 200 || !Array.isArray(resposta.data)) {
    return { ...base, estado: 'indisponivel', mensagem: 'Resposta inconclusiva da ANP. Confira no CDP.' }
  }
  if (!resposta.data.length) return { ...base, estado: 'nao_encontrado', mensagem: 'CNPJ não localizado nesta consulta. Isso não comprova irregularidade; confira no CDP.' }
  const encontrados = resposta.data.map(objeto).filter(r => texto(r.cnpj).replace(/\D/g, '') === cnpj)
  if (encontrados.length !== 1) return { ...base, estado: 'indisponivel', mensagem: 'A ANP não retornou um cadastro único para este CNPJ. Confira no CDP.' }
  const posto = encontrados[0]!
  const statusSIGAF = texto(posto.statusSIGAF)
  return {
    ...base, estado: 'encontrado',
    mensagem: statusSIGAF ? 'Cadastro encontrado. Confira a situação e as regras aplicáveis antes da venda.' : 'Cadastro encontrado, mas SIGAF não informado. Conferência necessária no CDP.',
    razaoSocial: texto(posto.razaoSocial), autorizacao: texto(posto.autorizacao),
    bandeira: texto(posto.distribuidora), statusSIGAF,
    produtos: Array.isArray(posto.produtos) ? posto.produtos.map(p => texto(objeto(p).produto)).filter(Boolean) : []
  }
}
