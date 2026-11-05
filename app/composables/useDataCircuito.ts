import { hojeOperacional } from '~/utils/extratoTanque'

/** Acompanha a virada do dia sem substituir uma consulta histórica escolhida. */
export function useDataCircuito(inicial?: string | null) {
  const hoje = ref(hojeOperacional())
  const dataFiltro = ref(inicial || hoje.value)
  let timer: ReturnType<typeof setInterval> | undefined
  function atualizarDia() {
    const novaData = hojeOperacional()
    if (dataFiltro.value === hoje.value) dataFiltro.value = novaData
    hoje.value = novaData
  }
  onMounted(() => {
    atualizarDia()
    timer = setInterval(atualizarDia, 30_000)
    window.addEventListener('focus', atualizarDia)
  })
  onBeforeUnmount(() => {
    if (timer) clearInterval(timer)
    window.removeEventListener('focus', atualizarDia)
  })
  return { hoje, dataFiltro }
}
