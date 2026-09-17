type ResultadoPagina<T> = {
  data: T[] | null
  error: unknown
}

const TAMANHO_PAGINA_SUPABASE = 1000

/**
 * Busca todos os registros de uma consulta que pode ultrapassar o limite de
 * linhas configurado no Supabase/PostgREST.
 */
export async function buscarTodasPaginas<T>(
  buscarPagina: (inicio: number, fim: number) => Promise<ResultadoPagina<T>>,
  tamanhoPagina = TAMANHO_PAGINA_SUPABASE
) {
  const registros: T[] = []

  for (let inicio = 0; ; inicio += tamanhoPagina) {
    const { data, error } = await buscarPagina(inicio, inicio + tamanhoPagina - 1)
    if (error) throw error

    const pagina = data ?? []
    registros.push(...pagina)
    if (pagina.length < tamanhoPagina) break
  }

  return registros
}
