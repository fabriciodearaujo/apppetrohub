<script setup lang="ts">
import type { Database } from '~/types/database.types'
import { camposAlterados, entidadesAuditoria, linkAuditoria } from '~/utils/auditoria'
import type { EventoAuditoria } from '~/utils/auditoria'
import { dataHojeSaoPaulo } from '~/utils/variacaoNoturna'
import { intervaloDiaOperacional } from '~/utils/extratoTanque'

definePageMeta({ middleware: ['auth', 'admin'] })
const client = useSupabaseClient<Database>()
const inicio = ref(dataHojeSaoPaulo())
const fim = ref(inicio.value)
const usuario = ref('')
const terminal = ref('')
const entidade = ref('')
const acao = ref('')
const pagina = ref(1)
const tamanho = 50
const selecionado = ref<EventoAuditoria | null>(null)
const linhas = ref<EventoAuditoria[]>([])
const total = ref(0)
const carregando = ref(false)
const erro = ref('')
const entidades = [{ label: 'Todas as rotinas', value: '' }, ...Object.entries(entidadesAuditoria).map(([value, label]) => ({ value, label }))]
const acoes = [{ label: 'Todas as ações', value: '' }, ...['criou', 'alterou', 'emitiu', 'cancelou', 'excluiu'].map(value => ({ value, label: value }))]
const { data: terminais } = await useAsyncData('auditoria-terminais', async () => {
  const { data, error } = await client.from('terminais').select('id, nome').order('nome')
  if (error) throw error
  return data
})
const terminalItems = computed(() => [{ label: 'Todos os terminais', value: '' }, ...(terminais.value ?? []).map(t => ({ value: t.id, label: t.nome }))])
const detalhes = computed(() => selecionado.value ? camposAlterados(selecionado.value) : [])
const horario = (valor: string) => new Date(valor).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
const valor = (v: unknown) => v === undefined || v === null ? '—' : typeof v === 'object' ? JSON.stringify(v) : String(v)

async function carregar(novaPagina = 1) {
  if (carregando.value) return
  erro.value = ''
  if (!/^\d{4}-\d{2}-\d{2}$/.test(inicio.value) || !/^\d{4}-\d{2}-\d{2}$/.test(fim.value) || inicio.value > fim.value) {
    erro.value = 'Informe um período válido.'
    return
  }
  carregando.value = true
  try {
    const limite = intervaloDiaOperacional(fim.value).fim
    let consulta = client.from('auditoria_eventos').select('*', { count: 'exact' })
      .gte('ocorrido_em', intervaloDiaOperacional(inicio.value).inicio).lt('ocorrido_em', limite)
      .order('ocorrido_em', { ascending: false }).order('id', { ascending: false })
    if (usuario.value.trim()) consulta = consulta.ilike('usuario_nome', `%${usuario.value.trim().replace(/[%_]/g, '')}%`)
    if (terminal.value) consulta = consulta.eq('terminal_id', terminal.value)
    if (entidade.value) consulta = consulta.eq('tabela', entidade.value)
    if (acao.value) consulta = consulta.eq('acao', acao.value)
    const { data, error, count } = await consulta.range((novaPagina - 1) * tamanho, novaPagina * tamanho - 1)
    if (error) throw error
    linhas.value = data ?? []
    total.value = count ?? 0
    pagina.value = novaPagina
  } catch {
    linhas.value = []
    total.value = 0
    erro.value = 'Não foi possível consultar a auditoria. Confirme a aplicação da migration 110 e o acesso de administrador ativo.'
  } finally {
    carregando.value = false
  }
}
onMounted(() => carregar())
</script>

<template>
  <div class="space-y-5">
    <div>
      <h1 class="text-2xl font-semibold">
        Auditoria
      </h1>
      <p class="text-sm text-muted">
        Ações confirmadas no banco. Consulta exclusiva de administradores nível 3.
      </p>
    </div>
    <UAlert
      color="neutral"
      variant="subtle"
      title="Horário da ação ≠ data operacional"
      description="Horários exibidos em Brasília. O histórico começa na ativação da auditoria. IP encaminhado é informação auxiliar, não prova de identidade. Ações de serviço/SQL podem não identificar o usuário."
    />
    <form
      class="grid gap-3 sm:grid-cols-2 lg:grid-cols-4"
      @submit.prevent="carregar(1)"
    >
      <UFormField label="Ações desde">
        <UInput
          v-model="inicio"
          type="date"
          class="w-full"
        />
      </UFormField>
      <UFormField label="Até">
        <UInput
          v-model="fim"
          type="date"
          class="w-full"
        />
      </UFormField>
      <UFormField label="Nome do usuário">
        <UInput
          v-model="usuario"
          placeholder="Pesquisar nome"
          class="w-full"
        />
      </UFormField>
      <UFormField label="Terminal">
        <USelect
          v-model="terminal"
          :items="terminalItems"
          class="w-full"
        />
      </UFormField>
      <UFormField label="Rotina">
        <USelect
          v-model="entidade"
          :items="entidades"
          class="w-full"
        />
      </UFormField>
      <UFormField label="Ação">
        <USelect
          v-model="acao"
          :items="acoes"
          class="w-full"
        />
      </UFormField>
      <div class="flex items-end">
        <UButton
          type="submit"
          icon="i-lucide-search"
          :loading="carregando"
        >
          Consultar
        </UButton>
      </div>
    </form>
    <UAlert
      v-if="erro"
      color="error"
      :title="erro"
    />
    <div class="overflow-x-auto rounded-lg border border-default">
      <table class="w-full text-sm text-left">
        <thead class="bg-elevated">
          <tr>
            <th class="p-3">
              Horário da ação
            </th><th class="p-3">
              Usuário / IP informado
            </th><th class="p-3">
              Terminal
            </th><th class="p-3">
              Ação / registro
            </th><th class="p-3">
              Data operacional
            </th><th class="p-3">
              Detalhes
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="e in linhas"
            :key="e.id"
            class="border-t border-default"
          >
            <td class="p-3 whitespace-nowrap">
              {{ horario(e.ocorrido_em) }}
            </td>
            <td class="p-3">
              {{ e.usuario_nome }}<div class="text-xs text-muted">
                {{ e.ip_informado || 'IP não disponível' }}
              </div>
            </td>
            <td class="p-3">
              {{ e.terminal_nome || 'Sem terminal específico' }}
            </td>
            <td class="p-3">
              {{ e.acao }} · {{ entidadesAuditoria[e.tabela] || e.tabela }}<div class="text-xs text-muted">
                {{ e.numero ? `#${e.numero}` : e.registro_id }}
              </div>
            </td>
            <td class="p-3">
              {{ e.data_operacional || '—' }}
            </td>
            <td class="p-3">
              <UButton
                variant="ghost"
                @click="selecionado = e"
              >
                Ver alterações
              </UButton>
            </td>
          </tr>
          <tr v-if="!linhas.length">
            <td
              colspan="6"
              class="p-8 text-center text-muted"
            >
              {{ carregando ? 'Consultando…' : 'Nenhuma ação encontrada no período.' }}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <div class="flex items-center justify-between gap-3">
      <span class="text-sm text-muted">{{ total }} registros · Página {{ pagina }}</span>
      <div class="flex gap-2">
        <UButton
          variant="outline"
          :disabled="carregando || pagina <= 1"
          @click="carregar(pagina - 1)"
        >
          Anterior
        </UButton>
        <UButton
          variant="outline"
          :disabled="carregando || pagina * tamanho >= total"
          @click="carregar(pagina + 1)"
        >
          Próxima
        </UButton>
      </div>
    </div>
    <UModal
      :open="!!selecionado"
      title="Detalhes da ação"
      :ui="{ content: 'sm:max-w-4xl' }"
      @update:open="(aberto) => { if (!aberto) selecionado = null }"
    >
      <template #body>
        <div
          v-if="selecionado"
          class="space-y-4"
        >
          <p>{{ selecionado.usuario_nome }} · {{ horario(selecionado.ocorrido_em) }}</p>
          <p class="text-xs text-muted break-all">
            Origem: {{ selecionado.origem }} · Transação: {{ selecionado.transacao_id }} · Sessão: {{ selecionado.sessao_id || 'Não disponível' }} · Registro: {{ selecionado.registro_id }}
          </p>
          <UButton
            v-if="linkAuditoria(selecionado)"
            :to="linkAuditoria(selecionado)"
            variant="outline"
          >
            Abrir CACL
          </UButton>
          <p class="text-xs text-muted">
            Campos operacionais monitorados; senhas e tokens não são registrados.
          </p>
          <div class="overflow-x-auto">
            <table class="w-full text-sm text-left">
              <thead>
                <tr>
                  <th class="p-2">
                    Campo
                  </th><th class="p-2">
                    Antes
                  </th><th class="p-2">
                    Depois
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="d in detalhes"
                  :key="d.campo"
                  class="border-t border-default"
                >
                  <td class="p-2">
                    {{ d.campo }}
                  </td><td class="p-2 break-all">
                    {{ valor(d.antes) }}
                  </td><td class="p-2 break-all">
                    {{ valor(d.depois) }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </template>
    </UModal>
  </div>
</template>
