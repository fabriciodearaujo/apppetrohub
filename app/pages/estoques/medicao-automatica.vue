<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const terminal = ref(auth.usuario?.terminalId || '')
const nome = ref('TLS4 — PC da base')
const token = ref<string | null>(null)
const busy = ref(false)
const toast = useToast()
const now = ref(Date.now())
const { data: terminals } = await useAsyncData('telemetria-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id,nome').eq('ativo', true).order('nome')
  if (error) throw error
  return data
})
const { data: devices, error, pending, refresh } = await useAsyncData('telemetria-painel', async () => {
  if (!terminal.value) return []
  const { data, error } = await client.from('telemetria_coletores').select('id,nome,ativo,terminal_id').eq('terminal_id', terminal.value)
  if (error) throw error
  return await Promise.all(data.map(async (device) => {
    const { data: reading, error } = await client.from('telemetria_leituras').select('*').eq('coletor_id', device.id)
      .order('coletado_em', { ascending: false }).limit(1).maybeSingle()
    if (error) throw error
    return { ...device, reading }
  }))
}, { watch: [terminal] })
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => {
  timer = setInterval(() => {
    now.value = Date.now()
    refresh()
  }, 30000)
})
onUnmounted(() => clearInterval(timer))
watch(terminal, () => {
  token.value = null
})
function date(value: string) {
  return new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'medium' }).format(new Date(value))
}
function number(value: number) {
  return value.toLocaleString('pt-BR', { maximumFractionDigits: 2 })
}
function stale(value: string) {
  return now.value - Date.parse(value) > 180000
}
async function provision() {
  busy.value = true
  try {
    const result = await $fetch<{ token: string | null }>('/api/admin/telemetria', { method: 'POST', body: { terminal_id: terminal.value, nome: nome.value } })
    token.value = result.token
    await refresh()
  } catch {
    toast.add({ title: 'Não foi possível cadastrar o coletor.', color: 'error' })
  } finally {
    busy.value = false
  }
}
async function revoke(id: string) {
  if (!confirm('Desativar este coletor? As leituras anteriores serão preservadas.')) return
  busy.value = true
  try {
    await $fetch('/api/admin/telemetria', { method: 'POST', body: { action: 'revoke', id } })
    token.value = null
    await refresh()
  } catch {
    toast.add({ title: 'Falha ao desativar coletor.', color: 'error' })
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-5">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <h1 class="text-2xl font-semibold">
        Medição automática
      </h1>
      <UButton
        to="/estoques/geral"
        variant="ghost"
      >
        Estoque geral
      </UButton>
    </div>
    <UAlert
      title="Piloto de monitoramento — sem movimentação de estoque ou emissão de CACL"
      description="Valores e unidades informados pelo equipamento ainda precisam ser validados pelo instalador. Volume compensado não equivale necessariamente a 20 °C. Números dos tanques são os da central, sem vínculo automático ao cadastro."
      color="warning"
    />
    <div class="flex flex-wrap gap-3">
      <USelect
        v-model="terminal"
        :items="(terminals || []).map(t => ({ label: t.nome, value: t.id }))"
        placeholder="Selecione a base"
        class="min-w-60"
      />
      <UButton
        :loading="pending"
        @click="refresh()"
      >
        Atualizar
      </UButton>
    </div>
    <UAlert
      v-if="error"
      color="error"
      title="Falha ao consultar medições"
      description="Confira se a migration foi aplicada e se seu usuário tem acesso ao terminal. Não considere dados anteriores como atuais."
    />
    <p
      v-if="!pending && !error && !devices?.length"
      class="text-muted"
    >
      Nenhum coletor cadastrado nesta base.
    </p>
    <UCard
      v-for="device in devices"
      :key="device.id"
    >
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="font-semibold">
          {{ device.nome }}
        </h2>
        <UBadge :color="!device.ativo || !device.reading || stale(device.reading.coletado_em) ? 'warning' : 'success'">
          {{ !device.ativo ? 'Desativado' : !device.reading ? 'Aguardando primeira leitura' : stale(device.reading.coletado_em) ? 'Sem leitura recente' : 'Leitura recente' }}
        </UBadge>
        <UButton
          v-if="auth.isAdmin && device.ativo"
          color="error"
          variant="ghost"
          :disabled="busy"
          @click="revoke(device.id)"
        >
          Desativar
        </UButton>
      </div>
      <template v-if="device.reading">
        <p class="text-sm">
          Coleta (PC): {{ date(device.reading.coletado_em) }} · Recepção: {{ date(device.reading.recebido_em) }} — São Paulo
        </p>
        <p class="mb-4 text-sm text-muted">
          Relógio TLS4, sem conversão e não validado: {{ device.reading.relogio_equipamento }}
        </p>
        <div class="overflow-x-auto">
          <table class="w-full text-left text-sm">
            <thead>
              <tr>
                <th class="p-2">
                  Tanque / produto
                </th><th class="p-2">
                  Volume
                </th><th class="p-2">
                  Volume compensado*
                </th><th class="p-2">
                  Altura
                </th><th class="p-2">
                  Água
                </th><th class="p-2">
                  Temperatura
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="tank in device.reading.tanques"
                :key="tank.number"
                class="border-t border-default"
              >
                <td class="p-2">
                  {{ tank.number }} — {{ tank.product }}
                </td><td class="p-2">
                  {{ number(tank.volume) }}
                </td>
                <td class="p-2">
                  {{ tank.compensatedVolume === null ? 'Indisponível (retorno zero)' : number(tank.compensatedVolume) }}
                </td>
                <td class="p-2">
                  {{ number(tank.height) }}
                </td><td class="p-2">
                  {{ number(tank.water) }}
                </td><td class="p-2">
                  {{ number(tank.temperature) }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p class="mt-3 text-xs text-muted">
          * Temperatura de referência não informada no relatório. Unidades exibidas conforme retorno numérico bruto da central; confirmar litros, milímetros e °C antes do uso operacional.
        </p>
      </template>
    </UCard>
    <UCard v-if="auth.isAdmin">
      <UButton
        to="/downloads/petrohub-veeder-piloto.zip"
        external
        download
        variant="soft"
        class="mb-4"
        icon="i-lucide-download"
      >
        Baixar coletor Windows
      </UButton>
      <h2 class="mb-3 font-semibold">
        Cadastrar coletor na base selecionada
      </h2>
      <div class="flex flex-wrap gap-3">
        <UInput
          v-model="nome"
          placeholder="Nome do computador"
        />
        <UButton
          :disabled="!terminal || !nome.trim()"
          :loading="busy"
          @click="provision()"
        >
          Gerar credencial
        </UButton>
      </div>
      <div
        v-if="token"
        class="mt-4 flex flex-col gap-2"
      >
        <p class="text-sm">
          Credencial mostrada uma única vez. Transfira ao arquivo protegido do coletor. Não envie em mensagens nem publique no GitHub.
        </p>
        <code class="break-all rounded bg-elevated p-3">{{ token }}</code>
        <UButton
          variant="ghost"
          @click="token = null"
        >
          Ocultar credencial
        </UButton>
      </div>
    </UCard>
  </div>
</template>
