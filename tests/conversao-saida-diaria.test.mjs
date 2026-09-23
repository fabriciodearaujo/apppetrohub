import assert from 'node:assert/strict'
import test from 'node:test'

const mediaUmaCasa = valores => Math.round((valores.reduce((total, valor) => total + valor, 0) / valores.length) * 10) / 10
const fcv = (temperatura, coeficiente) => 1 / (1 + ((temperatura - 20) * coeficiente))
const volume20 = (volumeAmbiente, temperatura, coeficiente) => Math.round(volumeAmbiente * fcv(temperatura, coeficiente))

test('reproduz os totais oficiais de saída de 21/09/2026', () => {
  const mediaGasolina = mediaUmaCasa([27.5, 31, 28.5, 28.5])
  const mediaS500 = mediaUmaCasa([33.5, 32.5])
  const mediaS10 = mediaUmaCasa([35, 31.5, 31.5, 32])
  const mediaB100 = mediaUmaCasa([mediaS500, mediaS10])
  const mediaAehc = mediaUmaCasa([31.5, 33.5])

  assert.equal(mediaGasolina, 28.9)
  assert.equal(mediaB100, 32.8)
  assert.equal(mediaAehc, 32.5)

  assert.equal(volume20(6_800, mediaS500, 0.0008006), 6_730)
  assert.equal(volume20(19_040, mediaGasolina, 0.0011025), 18_855)
  assert.equal(volume20(8_960, mediaGasolina, 0.001122), 8_871)
  assert.equal(volume20(4_000, mediaAehc, 0.001118), 3_945)
  assert.equal(volume20(14_400, mediaB100, 0.0008006), 14_254)
  assert.equal(volume20(74_800, mediaS10, 0.0008006), 74_059)
})

test('converte o total consolidado, não cada certificado isoladamente', () => {
  const temperatura = 28.9
  const coeficiente = 0.0011025
  const volumes = [1, 51]

  const consolidado = volume20(volumes.reduce((total, valor) => total + valor, 0), temperatura, coeficiente)
  const individual = volumes.reduce((total, valor) => total + volume20(valor, temperatura, coeficiente), 0)

  assert.equal(consolidado, 51)
  assert.equal(individual, 52)
  assert.notEqual(individual, consolidado)
})

test('prévia de 22/09 usa a mesma conversão do CACL sem contar S-500 sem saída no B100', () => {
  const mediaS10 = mediaUmaCasa([33, 31.5])
  const mediaB100 = mediaUmaCasa([mediaS10])

  assert.equal(mediaS10, 32.3)
  assert.equal(mediaB100, 32.3)
  assert.equal(volume20(5_100, 28.5, 0.0011025), 5_053)
  assert.equal(volume20(2_400, 28.5, 0.001122), 2_377)
  assert.equal(volume20(2_500, 31.5, 0.001118), 2_468)
  assert.equal(volume20(1_500, mediaB100, 0.0008006), 1_485)
  assert.equal(volume20(8_500, mediaS10, 0.0008006), 8_417)
})
