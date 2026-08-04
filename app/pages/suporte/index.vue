<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({ middleware: ['auth'] })

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()

const faqs = [
  { q: 'Como recuperar minha senha?', a: 'Use “Esqueci a senha” na tela de login. Você receberá um e-mail com o link.' },
  { q: 'Não vejo um módulo no menu.', a: 'Peça ao administrador para liberar o card em Configurações → Controle de acesso.' },
  { q: 'Como alterar minha senha estando logado?', a: 'Avatar → Alterar senha, ou Perfil → Alterar senha.' }
]

const form = reactive({ titulo: '', texto: '' })
const enviando = ref(false)
const enviado = ref(false)

async function enviar() {
  if (!form.texto.trim()) {
    toast.add({ title: 'Descreva a solicitação.', color: 'warning' })
    return
  }
  if (!auth.usuario?.id) {
    toast.add({ title: 'Sessão inválida.', color: 'error' })
    return
  }

  enviando.value = true
  try {
    const nControle = `PH-${Date.now().toString().slice(-8)}`
    const { error } = await client.from('ajuda').insert({
      usuario_id: auth.usuario.id,
      titulo: form.titulo.trim() || 'Solicitação de suporte',
      texto: form.texto.trim(),
      status: 'pendente',
      n_controle: nControle,
      data_criacao: new Date().toISOString()
    })
    if (error) throw error
    enviado.value = true
    form.titulo = ''
    form.texto = ''
    toast.add({ title: `Solicitação enviada (${nControle})`, color: 'success' })
  } catch (e) {
    toast.add({ title: e instanceof Error ? e.message : 'Erro ao enviar', color: 'error' })
  } finally {
    enviando.value = false
  }
}
</script>

<template>
  <div class="flex flex-col gap-4 max-w-3xl">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div>
        <h1 class="text-2xl font-semibold">
          Central de suporte
        </h1>
        <p class="text-sm text-muted mt-0.5">
          FAQ e abertura de solicitações.
        </p>
      </div>
      <div class="flex gap-2">
        <UButton
          to="/suporte/fila"
          variant="soft"
          size="sm"
          icon="i-lucide-inbox"
        >
          {{ auth.isAdmin ? 'Fila' : 'Minhas solicitações' }}
        </UButton>
        <UButton
          to="/sessoes/suporte"
          variant="ghost"
          color="neutral"
          size="sm"
          icon="i-lucide-arrow-left"
        >
          Voltar
        </UButton>
      </div>
    </div>

    <UCard>
      <template #header>
        <h2 class="font-medium">
          Perguntas frequentes
        </h2>
      </template>

      <div class="divide-y divide-default">
        <div
          v-for="item in faqs"
          :key="item.q"
          class="py-2.5 first:pt-0 last:pb-0"
        >
          <p class="font-medium text-sm">
            {{ item.q }}
          </p>
          <p class="text-sm text-muted mt-0.5">
            {{ item.a }}
          </p>
        </div>
      </div>
    </UCard>

    <UCard>
      <template #header>
        <h2 class="font-medium">
          Nova solicitação
        </h2>
      </template>

      <div
        v-if="enviado"
        class="flex flex-col items-start gap-2"
      >
        <UIcon
          name="i-lucide-check-circle-2"
          class="size-8 text-success"
        />
        <p class="text-sm">
          Recebemos sua solicitação. Acompanhe o andamento em
          {{ auth.isAdmin ? 'Fila' : 'Minhas solicitações' }}.
        </p>
        <div class="flex gap-2">
          <UButton
            variant="soft"
            @click="enviado = false"
          >
            Enviar outra
          </UButton>
          <UButton
            to="/suporte/fila"
            variant="ghost"
            color="neutral"
            icon="i-lucide-inbox"
          >
            Acompanhar
          </UButton>
        </div>
      </div>

      <form
        v-else
        class="flex flex-col gap-3"
        @submit.prevent="enviar"
      >
        <UFormField label="Título">
          <UInput
            v-model="form.titulo"
            placeholder="Resumo do problema"
            class="w-full"
          />
        </UFormField>
        <UFormField
          label="Descrição"
          required
        >
          <UTextarea
            v-model="form.texto"
            :rows="4"
            placeholder="Descreva com o máximo de detalhes…"
            class="w-full"
          />
        </UFormField>
        <UButton
          type="submit"
          :loading="enviando"
          class="self-start"
        >
          Enviar solicitação
        </UButton>
      </form>
    </UCard>
  </div>
</template>
