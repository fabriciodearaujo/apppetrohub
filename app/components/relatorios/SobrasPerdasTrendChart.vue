<script setup lang="ts">
const props = defineProps<{
  series: Array<{ mes: string, tipo: string, liquido: number }>
}>()

const cores: Record<string, string> = {
  descarga: '#22c55e',
  devolucao_armazenagem: '#3b82f6',
  tanque: '#f59e0b'
}

const nomes: Record<string, string> = {
  descarga: 'Descarga',
  devolucao_armazenagem: 'Devolução',
  tanque: 'Tanque'
}

const meses = computed(() => [...new Set(props.series.map(item => item.mes))].sort())
const tipos = computed(() => [...new Set(props.series.map(item => item.tipo))])
const limite = computed(() => Math.max(1, ...props.series.map(item => Math.abs(item.liquido))))

function x(index: number) {
  if (meses.value.length <= 1) return 360
  return 48 + index * (624 / (meses.value.length - 1))
}

function y(valor: number) {
  return 110 - (valor / limite.value) * 82
}

function pontos(tipo: string) {
  return meses.value.map((mes, index) => {
    const valor = props.series.find(item => item.mes === mes && item.tipo === tipo)?.liquido ?? 0
    return `${x(index)},${y(valor)}`
  }).join(' ')
}
</script>

<template>
  <div
    v-if="series.length"
    class="space-y-3"
  >
    <div class="flex flex-wrap gap-4 text-xs text-muted">
      <span
        v-for="tipo in tipos"
        :key="tipo"
        class="flex items-center gap-1.5"
      >
        <span
          class="size-2.5 rounded-full"
          :style="{ backgroundColor: cores[tipo] || '#94a3b8' }"
        />
        {{ nomes[tipo] || tipo }}
      </span>
    </div>

    <div class="overflow-x-auto">
      <svg
        viewBox="0 0 720 220"
        class="min-w-[620px] w-full"
        role="img"
        aria-label="Evolução mensal do resultado líquido"
      >
        <line
          x1="48"
          y1="110"
          x2="672"
          y2="110"
          stroke="currentColor"
          class="text-muted/40"
        />
        <line
          x1="48"
          y1="28"
          x2="48"
          y2="192"
          stroke="currentColor"
          class="text-muted/20"
        />
        <polyline
          v-for="tipo in tipos"
          :key="tipo"
          :points="pontos(tipo)"
          fill="none"
          :stroke="cores[tipo] || '#94a3b8'"
          stroke-width="3"
          stroke-linecap="round"
          stroke-linejoin="round"
        />
        <g
          v-for="(mes, index) in meses"
          :key="mes"
        >
          <line
            :x1="x(index)"
            y1="106"
            :x2="x(index)"
            y2="114"
            stroke="currentColor"
            class="text-muted"
          />
          <text
            :x="x(index)"
            y="211"
            text-anchor="middle"
            fill="currentColor"
            class="text-[11px] text-muted"
          >
            {{ mes.slice(5) }}/{{ mes.slice(2, 4) }}
          </text>
        </g>
      </svg>
    </div>
  </div>
  <div
    v-else
    class="py-12 text-center text-sm text-muted"
  >
    Sem dados consolidados para montar a evolução.
  </div>
</template>
