<script setup lang="ts">
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

/** Calculadora client-side (sem tabelas TCV/TCD/arqueação no MVP). */
const form = reactive({
  altura_cm: '',
  capacidade: '',
  altura_max_cm: '',
  volume_tabela: '',
  dens_obs: '',
  dens_20: '',
  temp_amostra: '',
  fcv: '1'
})

const volumeEstimado = computed(() => {
  const alt = numOrNull(form.altura_cm)
  const cap = numOrNull(form.capacidade)
  const altMax = numOrNull(form.altura_max_cm)
  if (alt != null && cap != null && altMax != null && altMax > 0) {
    return (alt / altMax) * cap
  }
  return numOrNull(form.volume_tabela)
})

const volume20 = computed(() => {
  const vol = volumeEstimado.value
  const fcv = numOrNull(form.fcv) ?? 1
  if (vol == null) return null
  return vol * fcv
})

const massa = computed(() => {
  const v20 = volume20.value
  const d = numOrNull(form.dens_20) ?? numOrNull(form.dens_obs)
  if (v20 == null || d == null) return null
  return v20 * d
})
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Calculadora de arqueação
        </h1>
        <p class="text-sm text-muted mt-1">
          Estimativa linear por altura ou volume de tabela + FCV (sem seed TCV/TCD).
        </p>
      </div>
      <UButton
        to="/sessoes/operacao"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <h2 class="text-sm font-semibold mb-3">
        Por altura (proporcional)
      </h2>
      <div class="grid gap-3 sm:grid-cols-3">
        <UFormField label="Altura lida (cm)">
          <UInput
            v-model="form.altura_cm"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Altura máx. (cm)">
          <UInput
            v-model="form.altura_max_cm"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Capacidade (L)">
          <UInput
            v-model="form.capacidade"
            type="number"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <h2 class="text-sm font-semibold mb-3">
        Ou volume de tabela
      </h2>
      <UFormField label="Volume tabela (L)">
        <UInput
          v-model="form.volume_tabela"
          type="number"
          class="w-full"
        />
      </UFormField>
    </UCard>

    <UCard>
      <h2 class="text-sm font-semibold mb-3">
        Correção
      </h2>
      <div class="grid gap-3 sm:grid-cols-2">
        <UFormField label="Dens. observada">
          <UInput
            v-model="form.dens_obs"
            type="number"
            step="0.0001"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Dens. 20°C">
          <UInput
            v-model="form.dens_20"
            type="number"
            step="0.0001"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Temp. amostra">
          <UInput
            v-model="form.temp_amostra"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField label="FCV">
          <UInput
            v-model="form.fcv"
            type="number"
            step="0.0001"
            class="w-full"
          />
        </UFormField>
      </div>
    </UCard>

    <UCard>
      <div class="grid gap-3 sm:grid-cols-3 text-sm">
        <div>
          <p class="text-xs text-muted">
            Volume ambiente
          </p>
          <p class="text-xl font-semibold tabular-nums">
            {{ volumeEstimado != null ? litros(volumeEstimado) : '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Volume 20°C
          </p>
          <p class="text-xl font-semibold tabular-nums">
            {{ volume20 != null ? litros(volume20) : '—' }}
          </p>
        </div>
        <div>
          <p class="text-xs text-muted">
            Massa (t approx.)
          </p>
          <p class="text-xl font-semibold tabular-nums">
            {{ massa != null ? (massa / 1000).toLocaleString('pt-BR', { maximumFractionDigits: 3 }) : '—' }}
          </p>
        </div>
      </div>
      <p class="text-xs text-muted mt-4">
        Para lookup oficial TCV/TCD, use Downloads. Tabelas de arqueação por tanque ficam para fase futura.
      </p>
    </UCard>
  </div>
</template>
