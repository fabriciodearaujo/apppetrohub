<script setup lang="ts">
import type { Database } from '~/types/database.types'
import type { ConsultaRodas, LoteRodas } from '~/utils/sobreRodas'
import { litros } from '~/utils/estoque'
import { mensagemDeErro } from '~/utils/erroApi'
import { dataHoraSaoPauloParaUtc } from '~/utils/variacaoNoturna'

definePageMeta({ middleware: ['auth'] })
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const terminalId = ref<string | undefined>(auth.usuario?.terminalId || undefined)
const { data: terminais } = await useAsyncData('rodas-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id,nome,ativo').eq('ativo', true).order('nome')
  if (error) throw error
  return data
})
const { data: consulta, error, pending, refresh } = await useAsyncData('rodas-saldos', async () => {
  if (!terminalId.value) return null
  const { data, error } = await client.rpc('consultar_sobre_rodas', { p_terminal: terminalId.value })
  if (error) throw error
  return data as unknown as ConsultaRodas
}, { watch: [terminalId] })
const { data: tanques } = await useAsyncData('rodas-tanques', async () => {
  const { data, error } = await client.from('tanques').select('id,referencia,produto_id,terminal_id').eq('status', 'Em operação')
  if (error) throw error
  return data
})
const selecionado = ref<LoteRodas>()
const aberto = ref(false)
const salvando = ref(false)
const form = reactive({ id: '', tanque: undefined as string | undefined, data: '', amb: '', vinte: '', observacoes: '' })
const tanquesItems = computed(() => (tanques.value || []).filter(t => t.terminal_id === terminalId.value && t.produto_id === selecionado.value?.produto_id).map(t => ({ label: t.referencia, value: t.id })))
watch(terminalId, () => {
  aberto.value = false
  selecionado.value = undefined
})
function abrir(lote: LoteRodas) {
  selecionado.value = lote
  Object.assign(form, { id: crypto.randomUUID(), tanque: undefined, data: '', amb: '', vinte: '', observacoes: '' })
  aberto.value = true
}
async function descarregar() {
  if (!selecionado.value || !form.tanque || !form.data || !form.observacoes.trim() || !(Number(form.amb) > 0) || !(Number(form.vinte) > 0)) {
    toast.add({ title: 'Preencha tanque, horário, volumes e referência da apuração.', color: 'warning' })
    return
  }
  salvando.value = true
  try {
    const { error } = await client.rpc('descarregar_sobre_rodas', { p_id: form.id, p_lote: selecionado.value.id, p_tanque: form.tanque,
      p_data: dataHoraSaoPauloParaUtc(form.data), p_volume_amb: Number(form.amb), p_volume_20: Number(form.vinte), p_observacoes: form.observacoes.trim() })
    if (error) throw error
    aberto.value = false
    await refresh()
    toast.add({ title: 'Saldo transferido para o tanque, sem nova compra.', color: 'success' })
  } catch (e) {
    toast.add({ title: mensagemDeErro(e, 'Falha na descarga'), color: 'error' })
  } finally { salvando.value = false }
}
</script>

<template>
  <div class="flex flex-col gap-5">
    <div class="flex items-center justify-between">
      <h1 class="text-2xl font-semibold">
        Estoque sobre rodas
      </h1><UButton
        to="/estoques/geral"
        variant="ghost"
      >
        Estoque geral
      </UButton>
    </div>
    <p class="text-sm text-muted">
      Produto da empresa retido nos veículos. As descargas transferem saldo para o tanque físico; não geram outra compra.
    </p>
    <div class="flex gap-3">
      <USelect
        v-model="terminalId"
        :items="(terminais || []).map(t => ({ label: t.nome, value: t.id }))"
        placeholder="Terminal"
      /><UButton
        :loading="pending"
        @click="refresh()"
      >
        Atualizar
      </UButton>
    </div>
    <UAlert
      v-if="error"
      color="error"
      :description="mensagemDeErro(error, 'Não foi possível consultar o estoque.')"
    />
    <UAlert
      v-else-if="terminalId && consulta && !consulta.posicoes.length"
      title="Estoque sobre rodas não habilitado neste terminal."
    />
    <div class="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
      <UCard
        v-for="p in consulta?.posicoes"
        :key="p.produto_id"
      >
        <h2 class="font-semibold">
          {{ p.produto_nome }}
        </h2>
        <p>Tanques: {{ litros(p.tanques_20) }} L</p><p>Sobre rodas: {{ litros(p.sobre_rodas_20) }} L</p>
        <p class="font-bold">
          Total: {{ litros(Number(p.tanques_20) + Number(p.sobre_rodas_20)) }} L a 20 °C
        </p>
        <p class="text-xs text-muted mt-2">
          Limite sobre rodas: {{ litros(p.capacidade_amb) }} L ambiente de referência
        </p>
      </UCard>
    </div>
    <div class="overflow-x-auto">
      <table class="w-full text-sm text-left">
        <thead><tr><th>Produto</th><th>Placa / boca</th><th>NF / certificado</th><th>Saldo a 20 °C</th><th /></tr></thead>
        <tbody>
          <tr
            v-for="l in consulta?.lotes"
            :key="l.id"
            class="border-b border-default"
          >
            <td class="py-3">
              {{ l.produto_nome }}
            </td><td>{{ l.placa }} / {{ l.compartimento }}</td><td>{{ l.nota_fiscal }} / #{{ l.certificado }}</td><td>{{ litros(l.saldo_20) }} L</td>
            <td>
              <UButton
                v-if="Number(l.saldo_20) > 0"
                size="sm"
                @click="abrir(l)"
              >
                Descarregar saldo
              </UButton><span v-else>Descarregado</span>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <UCard v-if="consulta?.descargas.length">
      <h2 class="font-semibold mb-3">
        Histórico de descargas
      </h2>
      <div
        v-for="d in consulta.descargas"
        :key="d.id"
        class="py-2 border-b border-default text-sm"
      >
        {{ new Date(d.data_mov).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }} · {{ litros(d.volume_amb) }} L ambiente / {{ litros(d.volume_20) }} L a 20 °C · {{ d.observacoes }}
      </div>
    </UCard>
    <UModal
      v-model:open="aberto"
      title="Descarregar saldo para o tanque"
    >
      <template #body>
        <div class="flex flex-col gap-4">
          <p>{{ selecionado?.placa }} · boca {{ selecionado?.compartimento }} · saldo {{ litros(selecionado?.saldo_20 ?? 0) }} L a 20 °C</p>
          <UAlert description="Informe volumes apurados, não presuma que ambiente e 20 °C são iguais. O volume a 20 °C informado será debitado do caminhão e creditado no tanque. Divergências de medição não são ajustadas automaticamente." />
          <UFormField
            label="Tanque"
            required
          >
            <USelect
              v-model="form.tanque"
              :items="tanquesItems"
              class="w-full"
            />
          </UFormField>
          <UFormField
            label="Horário efetivo (Brasília)"
            required
          >
            <UInput
              v-model="form.data"
              type="datetime-local"
            />
          </UFormField>
          <UFormField
            label="Volume recebido ambiente (L)"
            required
          >
            <UInput
              v-model="form.amb"
              type="number"
              min="0"
              step="0.001"
            />
          </UFormField>
          <UFormField
            label="Volume transferido a 20 °C (L)"
            required
          >
            <UInput
              v-model="form.vinte"
              type="number"
              min="0"
              step="0.001"
            />
          </UFormField>
          <UFormField
            label="Referência da apuração / observações"
            required
          >
            <UTextarea
              v-model="form.observacoes"
              class="w-full"
            />
          </UFormField>
        </div>
      </template>
      <template #footer>
        <UButton
          :loading="salvando"
          @click="descarregar"
        >
          Confirmar descarga
        </UButton>
      </template>
    </UModal>
  </div>
</template>
