<script setup lang="ts">
import type { Database } from '~/types/database.types'

definePageMeta({
  middleware: ['auth']
})

const client = useSupabaseClient<Database>()
const auth = useAuthStore()
const toast = useToast()
const { carregar: carregarModulos } = useModulos()

if (!auth.isAdmin) {
  throw createError({ statusCode: 403, statusMessage: 'Acesso restrito a administradores' })
}

const { data: usuarios, pending: loadingUsers } = await useAsyncData('acl-usuarios', async () => {
  const { data, error } = await client
    .from('usuarios')
    .select('id, nome, nome_apelido, email, nivel')
    .order('nome')
  if (error) throw error
  return data
})

const { data: cardsDb, pending: loadingCards } = await useAsyncData('acl-cards', async () => {
  const { data, error } = await client
    .from('cards')
    .select('id, tipo, titulo, sessao, ordem')
    .eq('ativo', true)
    .order('sessao')
    .order('ordem')
  if (error) throw error
  return data
})

const usuarioId = ref<string | undefined>(undefined)
const permitidos = ref<Set<string>>(new Set())
const carregandoPerms = ref(false)
const salvando = ref(false)

watch(usuarioId, async (id) => {
  permitidos.value = new Set()
  if (!id) return
  carregandoPerms.value = true
  try {
    const { data, error } = await client
      .from('permissoes')
      .select('id_sessao, permitido')
      .eq('id_usuario', id)
      .eq('permitido', true)
    if (error) throw error
    permitidos.value = new Set((data ?? []).map(p => p.id_sessao))
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao carregar permissões',
      color: 'error'
    })
  } finally {
    carregandoPerms.value = false
  }
})

const cardsAgrupados = computed(() => {
  const groups = new Map<string, NonNullable<typeof cardsDb.value>>()
  for (const card of cardsDb.value ?? []) {
    const list = groups.get(card.sessao) || []
    list.push(card)
    groups.set(card.sessao, list)
  }
  return [...groups.entries()]
})

function toggleCard(cardId: string, value: boolean | undefined) {
  const next = new Set(permitidos.value)
  if (value) next.add(cardId)
  else next.delete(cardId)
  permitidos.value = next
}

async function salvar() {
  if (!usuarioId.value) return
  salvando.value = true
  try {
    const { error: delError } = await client
      .from('permissoes')
      .delete()
      .eq('id_usuario', usuarioId.value)
    if (delError) throw delError

    const rows = [...permitidos.value].map(id_sessao => ({
      id_usuario: usuarioId.value!,
      id_sessao,
      permitido: true
    }))

    if (rows.length) {
      const { error: insError } = await client.from('permissoes').insert(rows)
      if (insError) throw insError
    }

    toast.add({ title: 'Permissões salvas', color: 'success' })
    await carregarModulos(true)
  } catch (e) {
    toast.add({
      title: e instanceof Error ? e.message : 'Erro ao salvar',
      color: 'error'
    })
  } finally {
    salvando.value = false
  }
}

const userItems = computed(() =>
  (usuarios.value ?? []).map(u => ({
    label: `${u.nome_apelido || u.nome} (${u.email}) — nível ${u.nivel}`,
    value: u.id
  }))
)
</script>

<template>
  <div class="flex flex-col gap-6">
    <div class="flex items-center justify-between gap-4">
      <div>
        <h1 class="text-2xl font-semibold">
          Controle de acesso
        </h1>
        <p class="text-sm text-muted mt-1">
          Libere cards/módulos por usuário. Nível 3 (admin) ignora esta lista.
        </p>
      </div>
      <UButton
        to="/sessoes/configuracoes"
        variant="ghost"
        color="neutral"
        icon="i-lucide-arrow-left"
      >
        Voltar
      </UButton>
    </div>

    <UCard>
      <UFormField label="Usuário">
        <USelect
          v-model="usuarioId"
          :items="userItems"
          value-key="value"
          label-key="label"
          placeholder="Selecione um usuário"
          class="w-full max-w-xl"
          :loading="loadingUsers"
        />
      </UFormField>
    </UCard>

    <div
      v-if="!usuarioId"
      class="text-sm text-muted"
    >
      Selecione um usuário para editar as permissões.
    </div>

    <div
      v-else-if="carregandoPerms || loadingCards"
      class="text-sm text-muted"
    >
      Carregando permissões…
    </div>

    <template v-else>
      <UCard
        v-for="[sessao, cards] in cardsAgrupados"
        :key="sessao"
      >
        <template #header>
          <h2 class="font-medium">
            {{ sessao }}
          </h2>
        </template>
        <div class="flex flex-col gap-2">
          <label
            v-for="card in cards"
            :key="card.id"
            class="flex items-center gap-3 rounded-md px-2 py-1.5 hover:bg-muted cursor-pointer"
          >
            <UCheckbox
              :model-value="permitidos.has(card.id)"
              @update:model-value="(v) => toggleCard(card.id, !!v)"
            />
            <span class="text-sm">{{ card.titulo }}</span>
            <span class="text-xs text-muted">{{ card.tipo }}</span>
          </label>
        </div>
      </UCard>

      <div class="flex justify-end">
        <UButton
          :loading="salvando"
          icon="i-lucide-save"
          @click="salvar"
        >
          Salvar permissões
        </UButton>
      </div>
    </template>
  </div>
</template>
