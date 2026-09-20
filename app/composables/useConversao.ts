import type { Database } from '~/types/database.types'
import { normalizarDens } from '~/utils/conversao'

export function useConversao() {
  const client = useSupabaseClient<Database>()

  async function lookupAlcool(temp: number, densObs: number, tempFcv = temp) {
    const dens = normalizarDens(densObs)
    const { data: tcd, error: erroTcd } = await client.rpc('lookup_tcd_alcool', {
      p_temp: temp,
      p_dens: dens
    })
    if (erroTcd) throw new Error(erroTcd.message)
    if (tcd?.[0]?.densid_vinte == null) throw new Error('A TCD de álcool não cobre os dados informados.')
    const dens20 = Number(tcd[0].densid_vinte)

    const { data: tcv, error: erroTcv } = await client.rpc('lookup_tcv_alcool', {
      p_temp: tempFcv,
      p_dens20: dens20
    })
    if (erroTcv) throw new Error(erroTcv.message)
    if (tcv?.[0]?.fcv == null) throw new Error('A TCV de álcool não cobre os dados informados.')
    const fcv = Number(tcv[0].fcv)
    const grau = tcv[0].grau_alcol_gl == null ? null : Number(tcv[0].grau_alcol_gl)
    const fonte = `${tcd[0].fonte} + ${tcv[0].fonte}`

    return { dens20, fcv, grau, fonte }
  }

  async function lookupPetroleo(temp: number, densObs: number, tempFcv = temp) {
    const dens = normalizarDens(densObs)
    const { data: tcd, error: erroTcd } = await client.rpc('lookup_tcd_petroleo', {
      p_temp: temp,
      p_dens: dens
    })
    if (erroTcd) throw new Error(erroTcd.message)
    if (tcd?.[0]?.densid_vinte == null) throw new Error('A TCD de petróleo não cobre os dados informados.')
    const dens20 = Number(tcd[0].densid_vinte)

    const { data: tcv, error: erroTcv } = await client.rpc('lookup_tcv_petroleo', {
      p_temp: tempFcv,
      p_dens20: dens20
    })
    if (erroTcv) throw new Error(erroTcv.message)
    if (tcv?.[0]?.fcv == null) throw new Error('A TCV de petróleo não cobre os dados informados.')
    const fcv = Number(tcv[0].fcv)

    return {
      dens20,
      fcv,
      fonte: `${tcd[0].fonte} + ${tcv[0].fonte}`
    }
  }

  return { lookupAlcool, lookupPetroleo }
}
