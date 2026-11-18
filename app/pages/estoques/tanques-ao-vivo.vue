<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { estadoColetor } from '~/utils/tanquesAoVivo'

definePageMeta({ middleware: ['auth'], alias: ['/estoques/medicao-automatica'] })
const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const { cards, carregar } = useModulos()
await carregar()
const allowed = computed(() => auth.isAdmin || auth.podeAcessarCard(cards.value.find(c => c.tipo === 'tanques_ao_vivo')?.id || ''))
const terminal = ref(auth.usuario?.terminalId || '')
const nome = ref('TLS4 — PC da base')
const token = ref<string | null>(null)
const busy = ref(false)
const toast = useToast()
const now = ref(Date.now())
const selected = ref<{ collector: string, number: number } | null>(null)
const hours = ref(6)
const mappedTank = ref('')
const confirmed = ref(false)
const historySection = ref<HTMLElement | null>(null)
const { data: terminals } = await useAsyncData('vivo-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id,nome').eq('ativo', true).order('nome')
  if (error) throw error
  return data
})
const { data: result, error, pending, refresh } = await useAsyncData('vivo-painel', async () => {
  const base = terminal.value
  if (!base || !allowed.value) return null
  const { data: collectors, error: collectorError } = await client.from('telemetria_coletores').select('id,nome,ativo,terminal_id').eq('terminal_id', base).order('created_at')
  if (collectorError) throw collectorError
  const { data: configs, error: configError } = await client.from('telemetria_tanques').select('*').eq('terminal_id', base)
  if (configError) throw configError
  const devices = await Promise.all(collectors.map(async (device) => {
    const { data: reading, error } = await client.from('telemetria_leituras')
      .select('id,coletado_em,recebido_em,relogio_equipamento,tanques').eq('coletor_id', device.id)
      .order('coletado_em', { ascending: false }).limit(1).maybeSingle()
    if (error) throw error
    return { ...device, reading }
  }))
  return { base, devices, configs }
}, { watch: [terminal, allowed] })
// Nunca mostrar dados da base anterior enquanto outra consulta está em andamento.
const devices = computed(() => result.value?.base === terminal.value && !error.value ? result.value.devices : [])
const configs = computed(() => result.value?.base === terminal.value && !error.value ? result.value.configs : [])
const activeCount = computed(() => devices.value.filter(d => d.ativo).length)
const latestCount = computed(() => devices.value.filter(d => estadoColetor(d.ativo, d.reading?.coletado_em, now.value) === 'Leitura recente').length)
const tankCount = computed(() => devices.value.filter(d => d.ativo).reduce((sum, d) => sum + (d.reading?.tanques.length || 0), 0))
const currentDevice = computed(() => devices.value.find(d => d.id === selected.value?.collector))
const currentTank = computed(() => currentDevice.value?.reading?.tanques.find(t => t.number === selected.value?.number))
const currentConfig = computed(() => configs.value.find(c => c.coletor_id === selected.value?.collector && c.numero_tanque === selected.value?.number))
const { data: registeredTanks, error: tanksError } = await useAsyncData('vivo-tanques-cadastro', async () => {
  const base = terminal.value
  if (!auth.isAdmin || !base) return { base, tanks: [] }
  const { data, error } = await client.from('tanques').select('id,referencia,capacidade').eq('terminal_id', base).order('referencia')
  if (error) throw error
  return { base, tanks: data }
}, { watch: [terminal] })
const tankOptions = computed(() => registeredTanks.value?.base === terminal.value ? registeredTanks.value.tanks : [])
const chosen = computed(() => tankOptions.value.find(t => t.id === mappedTank.value))
const selectionKey = computed(() => `${terminal.value}/${selected.value?.collector}/${selected.value?.number}/${hours.value}`)
const { data: history, error: historyError, pending: historyPending, refresh: refreshHistory } = await useAsyncData('vivo-historico', async () => {
  const selection = selected.value
  const key = selectionKey.value
  if (!selection || !allowed.value) return null
  const end = Date.now()
  const period = hours.value
  const { data, error } = await client.rpc('historico_tanque_telemetria', { p_coletor: selection.collector, p_numero: selection.number, p_horas: period })
  if (error) throw error
  return { key, points: data, start: end - period * 3600000, end }
}, { watch: [selectionKey, allowed] })
const visibleHistory = computed(() => history.value?.key === selectionKey.value && !historyError.value ? history.value : null)
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => {
  timer = setInterval(() => {
    now.value = Date.now()
    if (!pending.value) refresh()
    if (selected.value && !historyPending.value) refreshHistory()
  }, 30000)
})
onUnmounted(() => clearInterval(timer))
watch(() => auth.usuario?.terminalId, (base) => {
  if (base) terminal.value = base
})
watch(terminal, () => {
  token.value = null
  selected.value = null
  confirmed.value = false
  mappedTank.value = ''
}, { flush: 'sync' })
watch(mappedTank, () => {
  confirmed.value = false
})
watch(selected, () => {
  mappedTank.value = currentConfig.value?.tanque_id || ''
  confirmed.value = false
})
function date(value: string) {
  return new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'medium' }).format(new Date(value))
}
function selectTank(collector: string, number: number) {
  selected.value = { collector, number }
  nextTick(() => historySection.value?.scrollIntoView({ behavior: 'smooth', block: 'start' }))
}
async function update() {
  now.value = Date.now()
  await refresh()
  if (selected.value) await refreshHistory()
}
async function saveMapping(validated: boolean) {
  if (!selected.value || !mappedTank.value || (validated && !confirmed.value)) return
  const selection = { ...selected.value }
  busy.value = true
  try {
    const { error } = await client.rpc('validar_tanque_telemetria', {
      p_coletor: selection.collector, p_numero: selection.number, p_tanque: mappedTank.value, p_validado: validated
    })
    if (error) throw error
    confirmed.value = false
    await refresh()
    toast.add({ title: validated ? 'Capacidade e unidades validadas para monitoramento.' : 'Validação removida.', color: 'success' })
  } catch {
    toast.add({ title: 'Falha ao salvar. Confira a base, a capacidade e se o tanque já está vinculado neste coletor.', color: 'error' })
  } finally { busy.value = false }
}
async function provision() {
  busy.value = true
  try {
    const result = await $fetch<{ token: string | null }>('/api/admin/telemetria', { method: 'POST', body: { terminal_id: terminal.value, nome: nome.value } })
    token.value = result.token
    await refresh()
  } catch {
    toast.add({ title: 'Não foi possível cadastrar o coletor.', color: 'error' })
  } finally { busy.value = false }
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
  } finally { busy.value = false }
}
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex flex-wrap items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold tracking-tight">
          Tanques ao vivo
        </h1><p class="mt-1 text-sm text-muted">
          Medições físicas · coleta a cada 60 segundos · painel atualizado a cada 30 segundos
        </p>
      </div>
      <UButton
        to="/estoques/por-tanque"
        variant="soft"
        color="neutral"
      >
        Estoque por tanque
      </UButton>
    </div>
    <UAlert
      v-if="!allowed"
      color="warning"
      title="Acesso não liberado"
      description="Peça ao administrador a permissão Tanques ao vivo. Os dados continuam restritos às bases autorizadas."
    />
    <template v-else>
      <div class="flex flex-wrap items-end justify-between gap-4 rounded-xl border border-default bg-elevated/40 p-4">
        <UFormField label="Base">
          <USelect
            v-model="terminal"
            :items="(terminals || []).map(t => ({ label: t.nome, value: t.id }))"
            placeholder="Selecione a base"
            class="min-w-60"
            :disabled="busy"
          />
        </UFormField>
        <UButton
          :loading="pending"
          icon="i-lucide-refresh-cw"
          variant="soft"
          @click="update()"
        >
          Atualizar agora
        </UButton>
      </div>
      <UAlert
        v-if="error"
        color="error"
        title="Não foi possível consultar os tanques"
        description="Confira sua conexão e se a migration 123 foi aplicada. Nenhuma leitura anterior é apresentada como atual."
      />
      <template v-else>
        <div class="grid gap-3 sm:grid-cols-3">
          <UCard>
            <p class="text-sm text-muted">
              Tanques monitorados
            </p><p class="mt-1 text-2xl font-semibold">
              {{ tankCount }}
            </p>
          </UCard>
          <UCard>
            <p class="text-sm text-muted">
              Coletores ativos
            </p><p class="mt-1 text-2xl font-semibold">
              {{ activeCount }}
            </p>
          </UCard>
          <UCard>
            <p class="text-sm text-muted">
              Coletores com leitura recente
            </p><p class="mt-1 text-2xl font-semibold">
              {{ latestCount }} <span class="text-base font-normal text-muted">de {{ activeCount }}</span>
            </p>
          </UCard>
        </div>
        <div
          v-if="pending && !devices.length"
          class="grid gap-4 md:grid-cols-2"
        >
          <USkeleton
            v-for="n in 2"
            :key="n"
            class="h-80 rounded-xl"
          />
        </div>
        <UCard v-else-if="!devices.length">
          <div class="py-8 text-center">
            <UIcon
              name="i-lucide-radio"
              class="mb-3 size-10 text-muted"
            /><h2 class="font-semibold">
              {{ terminal ? 'Esta base ainda não possui coletor cadastrado' : 'Selecione uma base para acompanhar' }}
            </h2><p class="mt-2 text-sm text-muted">
              A rotina está disponível para todas as bases. As medições aparecem após integrar um equipamento compatível.
            </p>
          </div>
        </UCard>
        <section
          v-for="device in devices"
          :key="device.id"
          class="flex flex-col gap-4"
        >
          <div class="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 class="font-semibold">
                {{ device.nome }}
              </h2><p
                v-if="device.reading"
                class="mt-1 text-sm text-muted"
              >
                Última coleta: {{ date(device.reading.coletado_em) }} — São Paulo
              </p>
            </div>
            <div class="flex items-center gap-3">
              <UBadge :color="estadoColetor(device.ativo, device.reading?.coletado_em, now) === 'Leitura recente' ? 'success' : 'warning'">
                {{ estadoColetor(device.ativo, device.reading?.coletado_em, now) }}
              </UBadge>
              <UButton
                v-if="auth.isAdmin && device.ativo"
                variant="ghost"
                color="error"
                :disabled="busy"
                @click="revoke(device.id)"
              >
                Desativar
              </UButton>
            </div>
          </div>
          <p
            v-if="!device.reading"
            class="rounded-xl border border-dashed border-default p-6 text-sm text-muted"
          >
            Aguardando a primeira leitura do coletor. Nenhum volume foi estimado.
          </p>
          <template v-else>
            <UAlert
              v-if="estadoColetor(device.ativo, device.reading.coletado_em, now) !== 'Leitura recente'"
              color="warning"
              title="Valores históricos — não são uma medição atual"
              description="Confira o PC e a conexão da base. O aviso aparece após 3 minutos sem uma leitura recente ou ao desativar o coletor."
            />
            <div class="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
              <TanqueAoVivoCard
                v-for="tank in device.reading.tanques"
                :key="tank.number"
                :tank="tank"
                :config="configs.find(c => c.coletor_id === device.id && c.numero_tanque === tank.number)"
                :selected="selected?.collector === device.id && selected?.number === tank.number"
                :recent="estadoColetor(device.ativo, device.reading.coletado_em, now) === 'Leitura recente'"
                @select="selectTank(device.id, tank.number)"
              />
            </div>
            <details class="text-sm text-muted">
              <summary class="cursor-pointer">
                Horários de diagnóstico
              </summary><p class="mt-2">
                Recebido no PetroHub: {{ date(device.reading.recebido_em) }} — São Paulo
              </p><p>Relógio do TLS4 (sem conversão, não validado): {{ device.reading.relogio_equipamento }}</p>
            </details>
          </template>
        </section>
      </template>
      <section
        v-if="selected && currentTank"
        ref="historySection"
        class="scroll-mt-6"
      >
        <UCard>
          <div class="mb-5 flex flex-wrap items-center justify-between gap-4">
            <div>
              <h2 class="text-lg font-semibold">
                Histórico · tanque {{ currentTank.number }} — {{ currentTank.product }}
              </h2><p class="mt-1 text-sm text-muted">
                {{ currentDevice?.nome }} · volume informado pela central
              </p>
            </div>
            <USelect
              v-model="hours"
              :items="[{ label: 'Última hora', value: 1 }, { label: 'Últimas 6 horas', value: 6 }, { label: 'Últimas 24 horas', value: 24 }]"
              aria-label="Período do histórico"
            />
          </div>
          <UAlert
            v-if="historyError"
            color="error"
            title="Não foi possível carregar o histórico"
          />
          <USkeleton
            v-else-if="historyPending && !visibleHistory"
            class="h-64"
          />
          <HistoricoTanqueGrafico
            v-else-if="visibleHistory"
            :points="visibleHistory.points"
            :start="visibleHistory.start"
            :end="visibleHistory.end"
            :hours="hours"
            :metric="!!currentConfig?.validado"
          />
          <details
            v-if="auth.isAdmin"
            class="mt-6 border-t border-default pt-4"
          >
            <summary class="cursor-pointer font-medium">
              Validar vínculo, capacidade e unidades
            </summary>
            <p class="my-3 text-sm text-muted">
              Selecione o tanque desta base. Confira com o instalador o vínculo, a capacidade em litros e as unidades L, mm e °C. O nível desenhado representa ocupação em volume, não a altura física.
            </p>
            <UAlert
              v-if="tanksError"
              color="error"
              title="Falha ao carregar o cadastro de tanques"
            />
            <div class="flex flex-col gap-4">
              <USelect
                v-model="mappedTank"
                :items="tankOptions.map(t => ({ label: t.referencia, value: t.id }))"
                placeholder="Tanque cadastrado nesta base"
                :disabled="busy"
              />
              <p
                v-if="chosen"
                class="text-sm"
              >
                Capacidade cadastrada: <strong>{{ Number(chosen.capacidade).toLocaleString('pt-BR') }} L</strong>. Corrija em Cadastros de tanques se estiver incorreta.
              </p>
              <p
                v-if="currentConfig"
                class="text-sm text-muted"
              >
                Última atualização: {{ date(currentConfig.atualizado_em) }} · {{ currentConfig.validado ? 'validado' : 'aguardando nova validação' }}
              </p>
              <UCheckbox
                v-model="confirmed"
                label="Conferi o tanque, a capacidade e as unidades (L, mm e °C) com o responsável pela instalação."
              />
              <div class="flex flex-wrap gap-3">
                <UButton
                  :disabled="!chosen || Number(chosen.capacidade) <= 0 || !confirmed"
                  :loading="busy"
                  @click="saveMapping(true)"
                >
                  Validar para monitoramento
                </UButton><UButton
                  v-if="currentConfig?.validado"
                  variant="ghost"
                  color="warning"
                  :disabled="busy || mappedTank !== currentConfig.tanque_id"
                  @click="saveMapping(false)"
                >
                  Retirar validação
                </UButton>
              </div>
            </div>
          </details>
        </UCard>
      </section>
      <UAlert
        color="neutral"
        title="Monitoramento independente do estoque e do CACL"
        description="Nenhuma leitura altera saldos. Capacidades não validadas não geram percentuais. Unidades sem validação aparecem apenas como valores brutos. Volume compensado não deve ser interpretado automaticamente como volume a 20 °C."
      />
      <UCard v-if="auth.isAdmin">
        <details>
          <summary class="cursor-pointer font-semibold">
            Instalação e cadastro de coletores
          </summary>
          <div class="mt-4 flex flex-col gap-4">
            <UButton
              to="/downloads/petrohub-veeder-piloto.zip"
              external
              download
              variant="soft"
              class="self-start"
              icon="i-lucide-download"
            >
              Baixar coletor Windows
            </UButton>
            <p class="text-sm text-muted">
              Os coletores existentes continuam funcionando. Cadastre um novo apenas para instalar em outra máquina ou substituir uma credencial.
            </p>
            <div class="flex flex-wrap gap-3">
              <UInput
                v-model="nome"
                placeholder="Nome do coletor"
              /><UButton
                :disabled="!terminal || !nome.trim()"
                :loading="busy"
                @click="provision()"
              >
                Gerar credencial na base selecionada
              </UButton>
            </div>
            <div
              v-if="token"
              class="flex flex-col gap-2"
            >
              <p class="text-sm">
                Credencial exibida uma única vez. Não compartilhe em chats ou prints.
              </p><code class="break-all rounded bg-elevated p-3">{{ token }}</code><UButton
                variant="ghost"
                @click="token = null"
              >
                Ocultar credencial
              </UButton>
            </div>
          </div>
        </details>
      </UCard>
    </template>
  </div>
</template>
