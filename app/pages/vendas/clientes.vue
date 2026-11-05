<script setup lang="ts">
import type { Database } from '~/types/database.types'
import type { Cliente } from '~/utils/clientes'
import { formatarDocumento } from '~/utils/clientes'

definePageMeta({ middleware: ['auth'] })
const client = useSupabaseClient<Database>()
const busca = ref('')
const resultados = ref<Cliente[]>([])
const carregando = ref(false)
const falha = ref(false)
watch(busca, (termo, _, onCleanup) => {
  let cancelado = false
  falha.value = false
  carregando.value = Boolean(termo.trim())
  resultados.value = []
  const timer = setTimeout(async () => {
    if (!termo.trim()) return
    const { data, error } = await client.rpc('buscar_clientes', { p_busca: termo.trim() })
    if (cancelado) return
    resultados.value = data ?? []
    falha.value = Boolean(error)
    carregando.value = false
  }, 250)
  onCleanup(() => {
    cancelado = true
    clearTimeout(timer)
  })
})
</script>

<template>
  <div class="space-y-5">
    <div class="flex justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Clientes
        </h1><p class="text-sm text-muted">
          Cadastro compartilhado entre todas as bases. Códigos preservados do ERP.
        </p>
      </div>
      <UButton
        to="/vendas/pedidos"
        variant="soft"
      >
        Pedidos de venda
      </UButton>
    </div>
    <UInput
      v-model="busca"
      placeholder="Código da pessoa, nome, fantasia ou CPF/CNPJ"
      icon="i-lucide-search"
      class="w-full max-w-xl"
      :loading="carregando"
    />
    <UAlert
      v-if="falha"
      color="error"
      title="Não foi possível consultar os clientes. Tente novamente."
    />
    <p
      v-else-if="!busca.trim()"
      class="text-muted"
    >
      Digite o código exato ou pelo menos 2 caracteres. CPF/CNPJ pode ser digitado com ou sem pontuação.
    </p>
    <p
      v-else-if="!carregando && !resultados.length"
      class="text-muted"
    >
      Nenhum cliente encontrado.
    </p>
    <UCard v-if="resultados.length">
      <div class="overflow-x-auto">
        <table class="w-full text-sm">
          <thead>
            <tr class="text-left border-b border-default">
              <th class="p-2">
                Código ERP
              </th><th class="p-2">
                Nome / fantasia
              </th><th class="p-2">
                CPF/CNPJ
              </th><th class="p-2">
                Cidade / UF
              </th>
            </tr>
          </thead><tbody>
            <tr
              v-for="c in resultados"
              :key="c.id"
              class="border-b border-default"
            >
              <td class="p-2 font-medium">
                {{ c.codigo }}
              </td><td class="p-2">
                {{ c.nome }}<p
                  v-if="c.nome_fantasia && c.nome_fantasia !== '.'"
                  class="text-muted"
                >
                  {{ c.nome_fantasia }}
                </p>
              </td><td class="p-2 whitespace-nowrap">
                {{ formatarDocumento(c.documento) }}<p
                  v-if="!c.documento_valido"
                  class="text-warning text-xs"
                >
                  Conferir documento no ERP
                </p>
              </td><td class="p-2">
                {{ c.cidade }} / {{ c.uf }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p class="mt-3 text-xs text-muted">
        Até 30 resultados. Refine a busca se necessário. Documentos iguais podem pertencer a códigos distintos do ERP.
      </p>
    </UCard>
  </div>
</template>
