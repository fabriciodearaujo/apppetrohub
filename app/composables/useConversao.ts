import type { Database } from '~/types/database.types'
import { dens20Formula, fcvFormula, normalizarDens } from '~/utils/conversao'

export function useConversao() {
  const client = useSupabaseClient<Database>()

  async function lookupAlcool(temp: number, densObs: number, tempFcv = temp) {
    const dens = normalizarDens(densObs)
    let dens20 = dens20Formula(temp, dens)
    let fonteDens: 'tabela' | 'formula' = 'formula'

    const { data: tcd } = await client.rpc('lookup_tcd_alcool', {
      p_temp: temp,
      p_dens: dens
    })
    if (tcd?.[0]?.densid_vinte != null) {
      dens20 = Number(tcd[0].densid_vinte)
      fonteDens = 'tabela'
    }

    let fcv = fcvFormula(tempFcv, dens20)
    let grau: number | null = null
    let fonteFcv: 'tabela' | 'formula' = 'formula'
    const { data: tcv } = await client.rpc('lookup_tcv_alcool', {
      p_temp: tempFcv,
      p_dens20: dens20
    })
    if (tcv?.[0]?.fcv != null) {
      fcv = Number(tcv[0].fcv)
      fonteFcv = 'tabela'
      if (tcv[0].grau_alcol_gl != null) grau = Number(tcv[0].grau_alcol_gl)
    }

    const fonte = fonteDens === 'tabela' && fonteFcv === 'tabela'
      ? 'tabela' as const
      : fonteDens === 'formula' && fonteFcv === 'formula'
        ? 'formula' as const
        : 'misto' as const

    return { dens20, fcv, grau, fonte }
  }

  async function lookupPetroleo(temp: number, densObs: number, tempFcv = temp) {
    const dens = normalizarDens(densObs)
    let dens20 = dens20Formula(temp, dens)
    let fonteDens: 'tabela' | 'formula' = 'formula'

    const { data: tcd } = await client.rpc('lookup_tcd_petroleo', {
      p_temp: temp,
      p_dens: dens
    })
    if (tcd?.[0]?.densid_vinte != null) {
      dens20 = Number(tcd[0].densid_vinte)
      fonteDens = 'tabela'
    }

    let fcv = fcvFormula(tempFcv, dens20)
    let fonteFcv: 'tabela' | 'formula' = 'formula'
    const { data: tcv } = await client.rpc('lookup_tcv_petroleo', {
      p_temp: tempFcv,
      p_dens20: dens20
    })
    if (tcv?.[0]?.fcv != null) {
      fcv = Number(tcv[0].fcv)
      fonteFcv = 'tabela'
    }

    return {
      dens20,
      fcv,
      fonte: fonteDens === 'tabela' && fonteFcv === 'tabela' ? 'tabela' as const : 'misto' as const
    }
  }

  return { lookupAlcool, lookupPetroleo }
}
