<script setup lang="ts">
import type { PontoTelemetria } from '~/utils/tanquesAoVivo'
import { graficoTelemetria } from '~/utils/tanquesAoVivo'

const props = defineProps<{ points: PontoTelemetria[], start: number, end: number, hours: number, metric: boolean }>()
const plot = computed(() => graficoTelemetria(props.points, props.start, props.end, props.hours === 24 ? 600000 : 180000))
const fmt = (v: number) => v.toLocaleString('pt-BR', { maximumFractionDigits: 2 })
const time = (v: number) => new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', hour: '2-digit', minute: '2-digit' }).format(v)
</script>

<template>
  <div v-if="plot">
    <div class="mb-4 flex flex-wrap gap-6 text-sm">
      <p>Mínimo exibido: <strong>{{ fmt(plot.min) }} {{ metric ? 'L' : '' }}</strong></p>
      <p>Máximo exibido: <strong>{{ fmt(plot.max) }} {{ metric ? 'L' : '' }}</strong></p>
      <p class="text-muted">
        {{ plot.dots.length }} pontos
      </p>
    </div>
    <div class="overflow-x-auto rounded-xl border border-default bg-elevated/40 p-2">
      <svg
        viewBox="0 0 1000 240"
        class="min-w-[600px] w-full"
        role="img"
        aria-label="Histórico do volume medido. Eixo vertical ajustado à variação; lacunas indicam ausência de leituras."
      >
        <g
          v-for="tick in [0, 0.5, 1]"
          :key="tick"
        >
          <line
            x1="70"
            x2="960"
            :y1="30 + tick * 160"
            :y2="30 + tick * 160"
            class="stroke-[var(--ui-border)]"
            stroke-dasharray="4 5"
          />
          <text
            x="62"
            :y="35 + tick * 160"
            text-anchor="end"
            class="fill-[var(--ui-text-muted)] text-sm"
          >{{ fmt(plot.top - tick * (plot.top - plot.bottom)) }}</text>
        </g>
        <path
          :d="plot.path"
          class="fill-none stroke-primary"
          stroke-width="2.5"
          stroke-linecap="round"
          stroke-linejoin="round"
        />
        <circle
          v-for="(dot, index) in plot.dots"
          :key="index"
          :cx="dot.x"
          :cy="dot.y"
          r="3"
          class="fill-primary"
        >
          <title>{{ time(Date.parse(dot.coletado_em)) }} — {{ fmt(Number(dot.volume)) }} {{ metric ? 'L' : '(unidade não validada)' }}</title>
        </circle>
        <text
          v-for="tick in [0, 0.25, 0.5, 0.75, 1]"
          :key="tick"
          :x="70 + tick * 890"
          y="220"
          text-anchor="middle"
          class="fill-[var(--ui-text-muted)] text-sm"
        >{{ time(start + tick * (end - start)) }}</text>
      </svg>
    </div>
    <p class="mt-3 text-sm text-muted">
      Horário de São Paulo · último registro por {{ hours === 24 ? '5 minutos' : 'minuto' }}. Linhas interrompidas indicam lacunas; não há interpolação. Variações não identificam compras, vendas ou perdas.
    </p>
    <details class="mt-4 text-sm">
      <summary class="cursor-pointer font-medium">
        Ver últimos 30 pontos em tabela
      </summary>
      <div class="mt-3 max-h-72 overflow-auto">
        <table class="w-full text-left">
          <thead>
            <tr>
              <th class="p-2">
                Hora
              </th><th class="p-2">
                Volume {{ metric ? '(L)' : '(unidade não validada)' }}
              </th><th class="p-2">
                Temperatura {{ metric ? '(°C)' : '' }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="point in plot.dots.slice(-30).reverse()"
              :key="point.coletado_em"
              class="border-t border-default"
            >
              <td class="p-2">
                {{ time(Date.parse(point.coletado_em)) }}
              </td><td class="p-2">
                {{ fmt(Number(point.volume)) }}
              </td><td class="p-2">
                {{ fmt(Number(point.temperatura)) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </details>
  </div>
  <p
    v-else
    class="py-12 text-center text-muted"
  >
    Sem leituras para este tanque no período escolhido.
  </p>
</template>
