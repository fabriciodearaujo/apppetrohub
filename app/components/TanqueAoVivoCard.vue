<script setup lang="ts">
import type { VeederTank } from '../../shared/veeder'
import type { ValidacaoTanque } from '~/utils/tanquesAoVivo'
import { ocupacaoTanque } from '~/utils/tanquesAoVivo'
import { coresCombustivel } from '~/utils/coresCombustiveis'

const props = defineProps<{ tank: VeederTank, config?: ValidacaoTanque, selected: boolean, recent: boolean }>()
defineEmits<{ select: [] }>()
const fill = computed(() => ocupacaoTanque(props.tank.volume, props.config))
const cores = computed(() => coresCombustivel(props.tank.product))
const clip = `tank-${useId().replace(/:/g, '-')}`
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
    <div class="my-5 flex items-center gap-5">
      <svg
        viewBox="0 0 120 150"
        class="h-36 w-28 shrink-0"
        role="img"
        :aria-label="fill ? `${fmt(fill.percent)}% da capacidade em volume; desenho esquemático` : 'Capacidade não validada; desenho sem indicação de nível'"
      >
        <defs><clipPath :id="clip"><path d="M12 24 C12 3 108 3 108 24 V126 C108 147 12 147 12 126 Z" /></clipPath></defs>
        <path
          d="M12 24 C12 3 108 3 108 24 V126 C108 147 12 147 12 126 Z"
          class="fill-[var(--ui-bg-elevated)] stroke-[var(--ui-border-accented)]"
          stroke-width="2"
        />
        <g
          v-if="fill"
          :clip-path="`url(#${clip})`"
        >
          <rect
            x="12"
            :y="140 - fill.visual * 1.3"
            width="96"
            :height="fill.visual * 1.3"
            :fill="cores.cor"
            :fill-opacity="recent ? 1 : 0.45"
          />
          <path
            d="M12 24 C12 45 108 45 108 24"
            class="fill-none stroke-[var(--ui-border-accented)]"
          />
        </g>
        <path
          d="M12 24 C12 45 108 45 108 24 M22 145 H36 M84 145 H98"
          class="fill-none stroke-[var(--ui-border-accented)]"
          stroke-width="2"
        />
        <text
          x="60"
          y="88"
          text-anchor="middle"
          class="fill-[var(--ui-text)] stroke-[var(--ui-bg)] [paint-order:stroke] text-lg font-semibold"
          stroke-width="3"
        >{{ fill ? `${Math.round(fill.percent)}%` : '—' }}</text>
      </svg>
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
