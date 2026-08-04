<script setup lang="ts">
import { numOrNull } from '~/utils/operacao'
import { litros } from '~/utils/estoque'

definePageMeta({ middleware: ['auth'] })

const { lookupAlcool, lookupPetroleo } = useConversao()
const toast = useToast()

const form = reactive({
  modo: 'petroleo' as 'petroleo' | 'alcool',
  altura_cm: '',
  capacidade: '',
  altura_max_cm: '',
  volume_tabela: '',
  dens_obs: '',
  dens_20: '',
  temp_amostra: '20',
  fcv: '1',
  grau: ''
})

const buscando = ref(false)
const fonte = ref('')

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
  const dens = d < 10 ? d : d / 1000
  return v20 * dens
})

async function buscarTabela() {
  const temp = numOrNull(form.temp_amostra)
  const dens = numOrNull(form.dens_obs)
  if (temp == null || dens == null) {
    toast.add({ title: 'Informe temperatura e densidade observada.', color: 'warning' })
    return
  }
  buscando.value = true
  try {
    if (form.modo === 'alcool') {
      const r = await lookupAlcool(temp, dens)
      form.fcv = String(r.fcv)
      form.dens_20 = String(r.dens20)
      form.grau = r.grau != null ? String(r.grau) : ''
      fonte.value = r.fonte
    } else {
      const r = await lookupPetroleo(temp, dens)
      form.fcv = String(r.fcv)
      form.dens_20 = String(r.dens20)
      form.grau = ''
      fonte.value = r.fonte
    }
    toast.add({
      title: `FCV ${form.fcv} · dens20 ${form.dens_20} (${fonte.value})`,
      color: 'success'
    })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro no lookup', color: 'error' })
  } finally {
    buscando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-2xl">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Calculadora de arqueação
        </h1>
        <p class="text-sm text-muted mt-1">
          Volume + lookup TCV/TCD (tabela ou fórmula de fallback).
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
      <UFormField label="Produto / tabela">
        <USelect
          v-model="form.modo"
          :items="[
            { label: 'Gasolina / Diesel (TCD + TCV)', value: 'petroleo' },
            { label: 'Etanol (TCV álcool)', value: 'alcool' }
          ]"
          class="w-full"
        />
      </UFormField>
    </UCard>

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
      <UFormField
        label="Ou volume de tabela (L)"
        class="mt-3"
      >
        <UInput
          v-model="form.volume_tabela"
          type="number"
          class="w-full"
        />
      </UFormField>
    </UCard>

    <UCard>
      <h2 class="text-sm font-semibold mb-3">
        Correção volumétrica
      </h2>
      <div class="grid gap-3 sm:grid-cols-2">
        <UFormField
          label="Temp. amostra (°C)"
          required
        >
          <UInput
            v-model="form.temp_amostra"
            type="number"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Dens. observada"
          required
        >
          <UInput
            v-model="form.dens_obs"
            type="number"
            step="0.1"
            placeholder="740 ou 0.740"
            class="w-full"
          />
        </UFormField>
        <UFormField label="Dens. 20°C">
          <UInput
            v-model="form.dens_20"
            type="number"
            step="0.1"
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
        <UFormField
          v-if="form.modo === 'alcool'"
          label="Grau GL"
        >
          <UInput
            v-model="form.grau"
            type="number"
            class="w-full"
          />
        </UFormField>
      </div>
      <div class="mt-4 flex flex-wrap items-center gap-2">
        <UButton
          :loading="buscando"
          icon="i-lucide-table"
          @click="buscarTabela"
        >
          Buscar na tabela
        </UButton>
        <span
          v-if="fonte"
          class="text-xs text-muted"
        >Fonte: {{ fonte }}</span>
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
            Massa (t)
          </p>
          <p class="text-xl font-semibold tabular-nums">
            {{ massa != null ? massa.toLocaleString('pt-BR', { maximumFractionDigits: 3 }) : '—' }}
          </p>
        </div>
      </div>
      <p class="text-xs text-muted mt-4">
        Seed amostral em migration 012 — substitua pelos valores oficiais TCV/TCD no Supabase.
      </p>
    </UCard>
  </div>
</template>
