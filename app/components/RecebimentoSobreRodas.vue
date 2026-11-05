<script setup lang="ts">
import type { ParcelaRodas } from '~/utils/sobreRodas'
import { numerosCompartimentos } from '~/utils/movimentacaoCompartimentos'
import { litros } from '~/utils/estoque'

const parcelas = defineModel<ParcelaRodas[]>({ required: true })
const props = defineProps<{ movimentos: { id: string, placa: string[] | null, n_compartimento: number | null, compartimentos?: unknown }[], total: number }>()
const bocas = computed(() => props.movimentos.flatMap(m => numerosCompartimentos(m).map(numero => ({ label: `Boca ${numero} · ${m.placa || 'sem placa'}`, value: `${m.id}:${numero}`, movimento: m, numero }))))
const selecionada = ref<string>()
function adicionar() {
  const boca = bocas.value.find(b => b.value === selecionada.value)
  if (!boca || parcelas.value.some(p => p.compartimento === boca.numero)) return
  parcelas.value = [...parcelas.value, { movimentacao_id: boca.movimento.id, compartimento: boca.numero, placa: boca.movimento.placa?.length === 1 ? boca.movimento.placa[0]! : '', volume_amb: 0 }]
}
const retido = computed(() => parcelas.value.reduce((s, p) => s + Number(p.volume_amb || 0), 0))
</script>

<template>
  <UCard>
    <h3 class="font-semibold">
      Distribuição do recebimento
    </h3>
    <p class="text-sm text-muted my-2">
      Adicione somente as bocas com saldo retido no caminhão. Sem parcelas, todo o recebimento vai para o tanque. A conversão usa a apuração deste certificado.
    </p>
    <div class="flex gap-2 mb-3">
      <USelect
        v-model="selecionada"
        :items="bocas"
        placeholder="Compartimento retido"
        class="flex-1"
      />
      <UButton @click="adicionar">
        Adicionar saldo
      </UButton>
    </div>
    <div
      v-for="(p, i) in parcelas"
      :key="`${p.movimentacao_id}:${p.compartimento}`"
      class="flex flex-wrap items-end gap-3 mb-3"
    >
      <span>Boca {{ p.compartimento }}</span>
      <UFormField label="Placa do veículo que retém o produto">
        <UInput v-model="p.placa" />
      </UFormField>
      <UFormField label="Permanece no caminhão (L ambiente)">
        <UInput
          v-model.number="p.volume_amb"
          type="number"
          min="0"
          step="0.001"
        />
      </UFormField>
      <UButton
        color="neutral"
        variant="ghost"
        @click="parcelas.splice(i, 1)"
      >
        Remover
      </UButton>
    </div>
    <p class="font-medium">
      Tanque: {{ litros(total - retido) }} L · Sobre rodas: {{ litros(retido) }} L ambiente
    </p>
  </UCard>
</template>
