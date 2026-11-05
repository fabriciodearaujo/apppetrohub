<script setup lang="ts">
import type { Database } from '~/types/database.types'
import type { ResultadoAnp } from '~/utils/anp'

const props = defineProps<{ movimentacaoId: string, consultaInicialId?: string | null }>()
const client = useSupabaseClient<Database>()
const registros = ref<Array<{ id: string, consultado_em: string, resultado: ResultadoAnp }>>([])
const carregando = ref(false)
const mensagem = ref('')
async function carregar() {
  carregando.value = true
  let consulta = client.from('anp_consultas').select('id,consultado_em,resultado').order('consultado_em', { ascending: false }).limit(20)
  consulta = props.consultaInicialId
    ? consulta.or(`movimentacao_id.eq.${props.movimentacaoId},id.eq.${props.consultaInicialId}`)
    : consulta.eq('movimentacao_id', props.movimentacaoId)
  const { data, error } = await consulta
  registros.value = error ? [] : (data ?? []).map(r => ({ ...r, resultado: r.resultado as unknown as ResultadoAnp }))
  mensagem.value = error ? 'Não foi possível carregar as consultas.' : registros.value.length ? '' : 'Nenhuma consulta disponível para seu usuário.'
  carregando.value = false
}
</script>

<template>
  <div class="mt-2 text-xs">
    <UButton
      size="xs"
      variant="ghost"
      :loading="carregando"
      @click="carregar"
    >
      Histórico ANP desta venda
    </UButton>
    <p class="text-muted">
      Até 20 consultas: suas verificações; administradores podem visualizar as de todos os usuários.
    </p>
    <p v-if="mensagem">
      {{ mensagem }}
    </p>
    <ul class="space-y-2">
      <li
        v-for="registro in registros"
        :key="registro.id"
        class="rounded border border-default p-2"
      >
        {{ new Date(registro.consultado_em).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) }} (Brasília) · {{ registro.resultado.cnpj }}
        <p>{{ registro.resultado.mensagem }}</p>
        <p>SIGAF: {{ registro.resultado.statusSIGAF || 'não informado' }}</p>
      </li>
    </ul>
  </div>
</template>
