<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()

const { data, pending } = await useAsyncData('relatorios-downloads', async () => {
  const { data, error } = await client
    .from('arquivos_download')
    .select('*')
    .eq('ativo', true)
    .order('ordem')
  if (error) throw error
  return data
})

function podeBaixar(url: string) {
  return !!url && url !== '#'
}
</script>

<template>
  <div class="flex flex-col gap-6 max-w-3xl">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Downloads
        </h1>
        <p class="text-sm text-muted mt-1">
          Tabelas TCV/TCD e arquivos auxiliares. Configure as URLs no Supabase (tabela arquivos_download).
        </p>
      </div>
      <UButton
        to="/sessoes/relatorios"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <div
      v-if="pending"
      class="text-sm text-muted"
    >
      Carregando…
    </div>

    <div
      v-else
      class="grid grid-cols-1 sm:grid-cols-2 gap-4"
    >
      <UCard
        v-for="arq in data || []"
        :key="arq.id"
      >
        <div class="flex flex-col gap-3">
          <div class="size-10 rounded-lg bg-primary/10 flex items-center justify-center">
            <UIcon
              name="i-lucide-file-spreadsheet"
              class="size-5 text-primary"
            />
          </div>
          <div>
            <h2 class="font-medium">
              {{ arq.nome }}
            </h2>
            <p class="text-sm text-muted mt-1">
              {{ arq.descricao || '—' }}
            </p>
            <p
              v-if="arq.tipo || arq.tamanho"
              class="text-xs text-muted mt-1"
            >
              {{ [arq.tipo, arq.tamanho].filter(Boolean).join(' · ') }}
            </p>
          </div>
          <UButton
            v-if="podeBaixar(arq.url)"
            :to="arq.url"
            target="_blank"
            external
            variant="soft"
            icon="i-lucide-download"
            class="self-start"
          >
            Baixar
          </UButton>
          <UBadge
            v-else
            color="warning"
            variant="subtle"
            class="self-start"
          >
            URL não configurada
          </UBadge>
        </div>
      </UCard>
    </div>

    <p
      v-if="!(data || []).length"
      class="text-sm text-muted"
    >
      Nenhum arquivo cadastrado.
    </p>
  </div>
</template>
