import type { Database } from '~/types/database.types'
import { normalizarDens } from '~/utils/conversao'

export function useConversao() {
  const client = useSupabaseClient<Database>()

  async function lookupDens20Alcool(temp: number, densObs: number) {
    const dens = normalizarDens(densObs)
    const { data, error } = await client.rpc('lookup_tcd_alcool', {
      p_temp: temp,
      p_dens: dens
    })
    if (error) throw new Error(error.message)
    if (data?.[0]?.densid_vinte == null) throw new Error('A TCD de álcool não cobre os dados informados.')
    return { dens20: Number(data[0].densid_vinte), fonte: data[0].fonte }
  }

  async function lookupDens20Petroleo(temp: number, densObs: number) {
    const dens = normalizarDens(densObs)
    const { data, error } = await client.rpc('lookup_tcd_petroleo', {
      p_temp: temp,
      p_dens: dens
    })
    if (error) throw new Error(error.message)
    if (data?.[0]?.densid_vinte == null) throw new Error('A TCD de petróleo não cobre os dados informados.')
    return { dens20: Number(data[0].densid_vinte), fonte: data[0].fonte }
  }

  async function lookupAlcool(temp: number, densObs: number, tempFcv = temp) {
    const dens = normalizarDens(densObs)
    const { data, error } = await client.rpc('calcular_correcao_alcool_nbr5992', {
      p_temp_amostra: temp,
      p_dens: dens,
      p_temp_ct: tempFcv
    })
    if (error) throw new Error(error.message)
    const calculo = data?.[0]
    if (calculo?.densid_vinte == null || calculo.fcv == null) {
      throw new Error('Não foi possível calcular a correção do etanol pela ABNT NBR 5992:2016.')
    }

    return {
      dens20: Number(calculo.densid_vinte),
      densidadeTabela: Number(calculo.densid_vinte),
      densidadeCt: Number(calculo.densid_ct),
      fcv: Number(calculo.fcv),
      grau: calculo.grau_alcool_gl == null ? null : Number(calculo.grau_alcool_gl),
      grauInpm: calculo.grau_alcool_inpm == null ? null : Number(calculo.grau_alcool_inpm),
      fonte: calculo.fonte
    }
  }

  async function lookupPetroleo(temp: number, densObs: number, tempFcv = temp) {
    const tcd = await lookupDens20Petroleo(temp, densObs)
    const dens20 = tcd.dens20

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
      fonte: `${tcd.fonte} + ${tcv[0].fonte}`
    }
  }

  /** Consulta detalhada da mesma TCV usada pelo Laboratório, sem gravar medição. */
  async function lookupPetroleoDetalhado(temp: number, densObs: number, tempFcv: number) {
    const tcd = await lookupDens20Petroleo(temp, densObs)
    const { data: tcv, error } = await client.rpc('lookup_tcv_petroleo_detalhe', {
      p_temp: tempFcv,
      p_dens20: tcd.dens20
    })
    if (error) throw new Error(error.message)
    const linha = tcv?.[0]
    if (linha?.fcv == null || linha.densid_vinte == null) {
      throw new Error('A TCV de petróleo não cobre os dados informados.')
    }
    return {
      dens20: tcd.dens20,
      densidadeTabela: Number(linha.densid_vinte),
      fcv: Number(linha.fcv),
      fonte: `${tcd.fonte} + ${linha.fonte}`
    }
  }

  async function lookupCacl(
    produtoId: string,
    tempAmostra: number,
    densObs: number,
    tempTanque: number,
    alcool: boolean
  ) {
    const densidade = alcool
      ? await lookupDens20Alcool(tempAmostra, densObs)
      : await lookupDens20Petroleo(tempAmostra, densObs)
    const { data, error } = await client.rpc('calcular_fcv_cacl', {
      p_produto_id: produtoId,
      p_temperatura_tanque: tempTanque
    })
    if (error) throw new Error(error.message)
    const calculo = data?.[0]
    if (!calculo || calculo.fcv == null) throw new Error('Não foi possível calcular o FCV oficial do CACL.')
    return {
      dens20: densidade.dens20,
      fcv: Number(calculo.fcv),
      coeficiente: Number(calculo.coeficiente),
      fonte: `${densidade.fonte} + fórmula operacional CACL`
    }
  }

  return { lookupAlcool, lookupPetroleo, lookupPetroleoDetalhado, lookupCacl }
}
