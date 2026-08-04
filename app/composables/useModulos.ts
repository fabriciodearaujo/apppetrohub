import type { Database } from '~/types/database.types'
import { CARDS_CATALOGO, catalogoPorTipo, rotaDoCard, sessaoSomenteAdmin, SESSOES_MENU, slugDaSessao } from '~/utils/modulos'

export interface CardModulo {
  id: string
  tipo: string
  titulo: string
  sessao: string
  descricao: string
  icone: string
  ordem: number
  rota: string
  emBreve: boolean
  favorito: boolean
}

export function useModulos() {
  const client = useSupabaseClient<Database>()
  const auth = useAuthStore()

  const cards = useState<CardModulo[]>('modulos-cards', () => [])
  const carregando = useState('modulos-carregando', () => false)
  const carregado = useState('modulos-carregado', () => false)

  async function carregar(force = false) {
    if (carregado.value && !force) return cards.value

    carregando.value = true
    try {
      const { data, error } = await client
        .from('cards')
        .select('id, tipo, titulo, sessao, descricao, icone, ordem, ativo')
        .eq('ativo', true)
        .order('ordem', { ascending: true })

      if (error) throw error

      let favoritosIds = new Set<string>()
      if (auth.usuario?.id) {
        const { data: favs } = await client
          .from('relacoes_cards_favoritos')
          .select('card_id')
          .eq('usuario_id', auth.usuario.id)

        favoritosIds = new Set((favs ?? []).map(f => f.card_id))
      }

      const fromDb = (data ?? []).map((row) => {
        const local = catalogoPorTipo(row.tipo)
        return {
          id: row.id,
          tipo: row.tipo,
          titulo: local?.titulo || row.titulo || row.tipo,
          sessao: local?.sessao || row.sessao || 'Outros',
          // Catálogo local manda em título/descrição/rota (evita "Em breve" legado no DB)
          descricao: local?.descricao || row.descricao || '',
          icone: local?.icone || row.icone || 'i-lucide-app-window',
          ordem: local?.ordem ?? row.ordem ?? 999,
          rota: local?.rota ?? rotaDoCard(row.tipo),
          emBreve: local?.emBreve ?? false,
          favorito: favoritosIds.has(row.id)
        } satisfies CardModulo
      })

      // Se DB ainda não tem seed completo, completa com catálogo local (ids sintéticos)
      const tiposDb = new Set(fromDb.map(c => c.tipo))
      const extras = CARDS_CATALOGO
        .filter(c => !tiposDb.has(c.tipo))
        .map(c => ({
          id: `local-${c.tipo}`,
          tipo: c.tipo,
          titulo: c.titulo,
          sessao: c.sessao,
          descricao: c.descricao,
          icone: c.icone,
          ordem: c.ordem,
          rota: c.rota,
          emBreve: !!c.emBreve,
          favorito: false
        } satisfies CardModulo))

      cards.value = [...fromDb, ...extras].sort((a, b) => a.ordem - b.ordem)
      carregado.value = true
      return cards.value
    } finally {
      carregando.value = false
    }
  }

  const cardsPermitidos = computed(() => {
    return cards.value.filter((card) => {
      if (sessaoSomenteAdmin(card.sessao)) return auth.isAdmin
      if (auth.isAdmin) return true
      return auth.podeAcessarCard(card.id)
    })
  })

  function cardsDaSessao(sessaoLabel: string) {
    return cardsPermitidos.value
      .filter(c => c.sessao.toLowerCase() === sessaoLabel.toLowerCase())
      .sort((a, b) => a.ordem - b.ordem)
  }

  function cardsDaSessaoSlug(slug: string) {
    const sessao = SESSOES_MENU.find(s => s.slug === slug)
    if (!sessao || sessao.slug === 'inicio') return []
    return cardsDaSessao(sessao.label)
  }

  const favoritos = computed(() =>
    cardsPermitidos.value.filter(c => c.favorito).sort((a, b) => a.ordem - b.ordem)
  )

  async function toggleFavorito(card: CardModulo) {
    if (!auth.usuario?.id) return
    if (card.id.startsWith('local-')) {
      throw new Error('Execute o seed de cards no Supabase para favoritar este módulo.')
    }

    if (card.favorito) {
      const { error } = await client
        .from('relacoes_cards_favoritos')
        .delete()
        .eq('usuario_id', auth.usuario.id)
        .eq('card_id', card.id)
      if (error) throw error
      card.favorito = false
    } else {
      const { error } = await client
        .from('relacoes_cards_favoritos')
        .insert({
          usuario_id: auth.usuario.id,
          card_id: card.id
        })
      if (error) throw error
      card.favorito = true
    }
  }

  function sessaoTemAcesso(slug: string) {
    const sessao = SESSOES_MENU.find(s => s.slug === slug)
    if (!sessao) return false
    if (sessao.somenteAdmin) return auth.isAdmin
    if (sessao.emBreve) return true
    if (slug === 'inicio') return true
    return cardsDaSessao(sessao.label).length > 0 || auth.isAdmin
  }

  return {
    cards,
    cardsPermitidos,
    favoritos,
    carregando,
    carregado,
    carregar,
    cardsDaSessao,
    cardsDaSessaoSlug,
    toggleFavorito,
    sessaoTemAcesso,
    sessoes: SESSOES_MENU,
    slugDaSessao
  }
}
