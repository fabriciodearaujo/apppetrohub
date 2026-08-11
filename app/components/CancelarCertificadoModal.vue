<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { mensagemDeErro } from '~/utils/erroApi'

const props = defineProps<{
  certificado: {
    id: string
    numero_controle: number | null
  } | null
}>()

const emit = defineEmits<{
  cancelado: [id: string]
}>()

const open = defineModel<boolean>('open', { default: false })
const client = useSupabaseClient<Database>()
const toast = useToast()
const motivo = ref('')
const cancelando = ref(false)

watch(open, (aberto) => {
  if (aberto) motivo.value = ''
})

async function confirmar() {
  const certificado = props.certificado
  const justificativa = motivo.value.trim()
  if (!certificado) return
  if (justificativa.length < 5) {
    toast.add({ title: 'Informe um motivo com pelo menos 5 caracteres.', color: 'warning' })
    return
  }

  cancelando.value = true
  try {
    const { error } = await client.rpc('cancelar_certificado', {
      p_analise_id: certificado.id,
      p_motivo: justificativa
    })
    if (error) throw error

    open.value = false
    toast.add({
      title: `Certificado #${certificado.numero_controle ?? ''} cancelado e estoque estornado`,
      color: 'success'
    })
    emit('cancelado', certificado.id)
  } catch (error) {
    toast.add({ title: mensagemDeErro(error, 'Erro ao cancelar certificado'), color: 'error' })
  } finally {
    cancelando.value = false
  }
}
</script>

<template>
  <UModal
    v-model:open="open"
    title="Cancelar certificado"
    description="O certificado permanecerá no histórico e o estoque será estornado na mesma operação."
    :dismissible="!cancelando"
  >
    <template #body>
      <div class="flex flex-col gap-4">
        <UAlert
          color="warning"
          variant="soft"
          icon="i-lucide-triangle-alert"
          title="Esta ação afeta o estoque e reabre a ordem para operação."
        />
        <UFormField
          label="Motivo do cancelamento"
          required
          hint="Mínimo de 5 caracteres"
        >
          <UTextarea
            v-model="motivo"
            :rows="4"
            maxlength="500"
            placeholder="Descreva por que o certificado precisa ser cancelado"
            class="w-full"
          />
        </UFormField>
      </div>
    </template>

    <template #footer>
      <div class="flex w-full justify-end gap-2">
        <UButton
          color="neutral"
          variant="ghost"
          :disabled="cancelando"
          @click="open = false"
        >
          Voltar
        </UButton>
        <UButton
          color="error"
          icon="i-lucide-ban"
          :loading="cancelando"
          :disabled="motivo.trim().length < 5"
          @click="confirmar"
        >
          Cancelar e estornar
        </UButton>
      </div>
    </template>
  </UModal>
</template>
