<script setup lang="ts">
import type { VeederTank } from '../../shared/veeder'
import type { ValidacaoTanque } from '~/utils/tanquesAoVivo'
import { ocupacaoTanque } from '~/utils/tanquesAoVivo'

const props = defineProps<{ tank: VeederTank, config?: ValidacaoTanque, selected: boolean, recent: boolean }>()
defineEmits<{ select: [] }>()
const fill = computed(() => ocupacaoTanque(props.tank.volume, props.config))
const fmt = (value: number) => value.toLocaleString('pt-BR', { maximumFractionDigits: 2 })
</script>

<template>
  <UCard :class="selected ? 'ring-2 ring-primary' : ''">
    <div class="flex items-start justify-between gap-3">
      <div>
        <p class="text-sm text-muted">
          Tanque {{ tank.number }} · central
        </p>
        <h3 class="mt-1 font-semibold">
          {{ tank.product }}
        </h3>
        <p
          v-if="config"
          class="mt-1 text-sm text-muted"
        >
          {{ config.referencia }} · PetroHub
        </p>
      </div>
      <UIcon
        name="i-lucide-cylinder"
        class="size-5 text-muted"
      />
    </div>
    <div class="my-5 flex flex-col items-center gap-4 text-center">
      <div class="flex flex-col items-center">
        <EstoqueTankGauge
          :referencia="config?.referencia || `Tanque ${tank.number}`"
          :produto="tank.product"
          :capacidade="fill ? Number(config!.capacidade_litros) : 0"
          :volume="tank.volume"
          :nivel-disponivel="!!fill"
          :class="recent ? '' : 'opacity-45'"
        />
        <p class="-mt-2 text-lg font-semibold tabular-nums">
          {{ fill ? `${Math.round(fill.percent)}% ocupado` : 'Ocupação indisponível' }}
        </p>
        <p
          v-if="!recent"
          class="mt-1 text-sm text-warning"
        >
          Sem leitura recente
        </p>
      </div>
      <div class="min-w-0">
        <p class="text-sm text-muted">
          Volume medido
        </p>
        <p class="mt-1 text-3xl font-semibold tracking-tight tabular-nums">
          {{ fmt(tank.volume) }}<span class="ml-1 text-base font-normal text-muted">{{ config?.validado ? 'L' : '' }}</span>
        </p>
        <template v-if="fill">
          <p class="mt-2 text-sm text-muted">
            Capacidade: {{ fmt(Number(config!.capacidade_litros)) }} L
          </p>
          <p class="text-sm">
            Livre calculado: {{ fmt(fill.free) }} L
          </p>
          <p
            v-if="fill.overflow"
            class="mt-2 text-sm font-medium text-error"
          >
            Volume acima da capacidade validada. Conferir cadastro e leitura.
          </p>
        </template>
        <p
          v-else
          class="mt-2 text-sm text-warning"
        >
          Capacidade e unidades aguardando validação
        </p>
      </div>
    </div>
    <dl class="grid grid-cols-3 gap-2 border-t border-default pt-4 text-sm">
      <div>
        <dt class="text-muted">
          Altura
        </dt><dd class="mt-1 font-medium tabular-nums">
          {{ fmt(tank.height) }} {{ config?.validado ? 'mm' : '' }}
        </dd>
      </div>
      <div>
        <dt class="text-muted">
          Temperatura
        </dt><dd class="mt-1 font-medium tabular-nums">
          {{ fmt(tank.temperature) }} {{ config?.validado ? '°C' : '' }}
        </dd>
      </div>
      <div>
        <dt class="text-muted">
          Água
        </dt><dd class="mt-1 font-medium tabular-nums">
          {{ fmt(tank.water) }} {{ config?.validado ? 'mm' : '' }}
        </dd>
      </div>
    </dl>
    <p class="mt-3 text-sm text-muted">
      Espaço livre informado na central: {{ fmt(tank.ullage) }} {{ config?.validado ? 'L' : '' }}
    </p>
    <p class="mt-1 text-sm text-muted">
      Compensado: {{ tank.compensatedVolume === null ? 'indisponível (retorno zero)' : `${fmt(tank.compensatedVolume)} · referência térmica não validada` }}
    </p>
    <UButton
      class="mt-4"
      :variant="selected ? 'solid' : 'soft'"
      block
      :aria-pressed="selected"
      @click="$emit('select')"
    >
      {{ selected ? 'Histórico selecionado' : 'Ver histórico' }}
    </UButton>
  </UCard>
</template>
