<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref, useId, watch } from 'vue'
import { coresCombustivel } from '~/utils/coresCombustiveis'

const props = withDefaults(defineProps<{
  referencia: string
  produto?: string
  capacidade: number
  volume: number
  lastro?: number
  size?: 'compact' | 'large'
  motionKey?: number
  nivelDisponivel?: boolean
}>(), {
  lastro: 0,
  size: 'compact',
  motionKey: 0,
  nivelDisponivel: true
})

const uid = useId().replaceAll(':', '')
const clipId = `tank-clip-${uid}`
const steelId = `tank-steel-${uid}`
const liquidId = `tank-liquid-${uid}`
const ballastId = `tank-ballast-${uid}`
const preenchido = ref(false)
const cores = computed(() => coresCombustivel(props.produto))
const transicaoAtiva = ref(false)
let startFrame: number | undefined
let fillFrame: number | undefined

const capacidadeSegura = computed(() => Math.max(Number(props.capacidade) || 0, 0))
const volumeSeguro = computed(() => Math.max(Number(props.volume) || 0, 0))
const lastroSeguro = computed(() => Math.max(Number(props.lastro) || 0, 0))

const ocupacao = computed(() => {
  if (!props.nivelDisponivel || !capacidadeSegura.value) return 0
  return Math.min(volumeSeguro.value / capacidadeSegura.value, 1)
})

const faixaLastro = computed(() => {
  if (!capacidadeSegura.value) return 0
  return Math.min(lastroSeguro.value / capacidadeSegura.value, ocupacao.value)
})

const nivelLastro = computed(() => {
  if (!capacidadeSegura.value) return 0
  return Math.min(lastroSeguro.value / capacidadeSegura.value, 1)
})

const alturaUtil = 202
const baseY = 232
const ocupacaoExibida = computed(() => preenchido.value ? ocupacao.value : 0)
const nivelY = computed(() => baseY - (ocupacaoExibida.value * alturaUtil))
const lastroY = computed(() => baseY - (nivelLastro.value * alturaUtil))
const faixaLastroY = computed(() => baseY - (faixaLastro.value * alturaUtil))

function iniciarPreenchimento() {
  if (!import.meta.client) return

  if (startFrame) cancelAnimationFrame(startFrame)
  if (fillFrame) cancelAnimationFrame(fillFrame)
  transicaoAtiva.value = false
  preenchido.value = false

  void nextTick(() => {
    startFrame = requestAnimationFrame(() => {
      transicaoAtiva.value = true
      void nextTick(() => {
        fillFrame = requestAnimationFrame(() => {
          preenchido.value = true
        })
      })
    })
  })
}

watch(
  [() => props.volume, () => props.capacidade, () => props.lastro, () => props.motionKey, () => props.nivelDisponivel],
  iniciarPreenchimento
)

onMounted(iniciarPreenchimento)

onBeforeUnmount(() => {
  if (startFrame) cancelAnimationFrame(startFrame)
  if (fillFrame) cancelAnimationFrame(fillFrame)
})
</script>

<template>
  <div
    class="relative flex shrink-0 items-center justify-center"
    :class="size === 'large' ? 'h-80 w-60' : 'h-56 w-40'"
    role="img"
    :aria-label="nivelDisponivel ? `${referencia}: ${Math.round(ocupacao * 100)}% ocupado` : `${referencia}: nível indisponível; capacidade e unidades aguardando validação`"
  >
    <svg
      viewBox="0 0 200 270"
      class="h-full w-full overflow-visible drop-shadow-[0_12px_18px_rgba(15,23,42,0.12)]"
      aria-hidden="true"
    >
      <defs>
        <linearGradient
          :id="steelId"
          x1="0"
          x2="1"
        >
          <stop
            offset="0"
            stop-color="#a1a1aa"
          />
          <stop
            offset="0.14"
            stop-color="#f4f4f5"
          />
          <stop
            offset="0.46"
            stop-color="#d4d4d8"
          />
          <stop
            offset="0.72"
            stop-color="#fafafa"
          />
          <stop
            offset="1"
            stop-color="#a1a1aa"
          />
        </linearGradient>
        <linearGradient
          :id="liquidId"
          x1="0"
          x2="1"
        >
          <stop
            offset="0"
            :stop-color="cores.sombra"
          />
          <stop
            offset="0.5"
            :stop-color="cores.cor"
          />
          <stop
            offset="1"
            :stop-color="cores.cor"
          />
        </linearGradient>
        <pattern
          :id="ballastId"
          width="7"
          height="7"
          patternUnits="userSpaceOnUse"
        >
          <rect
            width="7"
            height="7"
            fill="#d4d4d8"
          />
          <path
            d="M-1 1 L1 -1 M0 7 L7 0 M6 8 L8 6"
            stroke="#71717a"
            stroke-opacity="0.45"
            stroke-width="1"
          />
        </pattern>
        <clipPath :id="clipId">
          <path d="M35 30 C69 20 131 20 165 30 L165 232 C131 242 69 242 35 232 Z" />
        </clipPath>
      </defs>

      <path
        d="M35 30 C69 20 131 20 165 30 L165 232 C131 242 69 242 35 232 Z"
        :fill="`url(#${steelId})`"
      />

      <g
        v-if="nivelDisponivel"
        :clip-path="`url(#${clipId})`"
      >
        <rect
          x="35"
          :y="nivelY"
          width="130"
          :height="baseY - nivelY + 10"
          :fill="`url(#${liquidId})`"
          :class="{ 'tank-fill-animated': transicaoAtiva }"
        />
        <rect
          v-if="faixaLastro > 0"
          x="35"
          :y="faixaLastroY"
          width="130"
          :height="baseY - faixaLastroY + 10"
          :fill="`url(#${ballastId})`"
          class="tank-ballast"
        />
        <line
          v-if="ocupacao > 0"
          x1="35"
          x2="165"
          :y1="nivelY"
          :y2="nivelY"
          :stroke="cores.sombra"
          stroke-opacity="0.48"
          stroke-width="2"
          :class="{ 'tank-fill-animated': transicaoAtiva }"
        />
      </g>

      <path
        d="M35 30 C69 20 131 20 165 30 L165 232 C131 242 69 242 35 232 Z"
        fill="none"
        stroke="#71717a"
        stroke-width="2.5"
      />
      <ellipse
        cx="100"
        cy="30"
        rx="65"
        ry="10"
        fill="#e4e4e7"
        fill-opacity="0.72"
        stroke="#71717a"
        stroke-width="2"
      />
      <ellipse
        cx="100"
        cy="232"
        rx="65"
        ry="10"
        fill="none"
        stroke="#71717a"
        stroke-opacity="0.6"
        stroke-width="1.5"
      />

      <g
        stroke="#71717a"
        stroke-width="1.3"
        stroke-opacity="0.75"
      >
        <line
          v-for="index in 9"
          :key="index"
          x1="165"
          x2="172"
          :y1="31 + (index * 20)"
          :y2="31 + (index * 20)"
        />
        <line
          x1="169"
          x2="169"
          y1="31"
          y2="232"
        />
      </g>

      <line
        v-if="nivelDisponivel && lastroSeguro > 0"
        x1="35"
        x2="165"
        :y1="lastroY"
        :y2="lastroY"
        stroke="#71717a"
        stroke-width="1"
        class="transition-all duration-700 ease-out"
      />

      <text
        x="100"
        y="135"
        text-anchor="middle"
        dominant-baseline="middle"
        fill="currentColor"
        class="text-[13px] font-bold text-zinc-950"
      >
        {{ referencia }}
      </text>
    </svg>
  </div>
</template>

<style scoped>
.tank-fill-animated {
  transition-duration: 1500ms;
  transition-property: y, height;
  transition-timing-function: cubic-bezier(0.22, 1, 0.36, 1);
}

@media (prefers-reduced-motion: reduce) {
  .tank-fill-animated {
    transition-duration: 1ms;
  }
}
</style>
