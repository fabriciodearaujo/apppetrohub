import type { Database } from '~/types/database.types'

/** Catálogo resolvido pelo banco; não substitui falha de consulta pelo catálogo global. */
export async function useProdutosOperacao(terminal: MaybeRefOrGetter<string | undefined>, operacao: MaybeRefOrGetter<string>) {
  const client = useSupabaseClient<Database>()
  const chave = computed(() => `produtos-operacao-${toValue(terminal) ?? 'sem-terminal'}-${toValue(operacao)}`)
  const { data, pending, error } = await useAsyncData(chave, async () => {
    const id = toValue(terminal)
    if (!id) return []
    const { data, error } = await client.rpc('listar_produtos_operacao', { p_terminal_id: id, p_tipo: toValue(operacao) })
    if (error) throw error
    return data ?? []
  })
  const ids = computed(() => new Set((error.value || pending.value ? [] : data.value ?? []).map(p => p.id)))
  return { ids, pending, error }
}
