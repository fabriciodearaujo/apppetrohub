<script setup lang="ts">
useHead({
  htmlAttrs: { lang: 'pt-BR' }
})

useSeoMeta({
  title: 'Petrohub',
  description: 'Plataforma operacional Petrohub'
})
</script>

<template>
  <UApp>
    <NuxtLayout>
      <NuxtPage />
    </NuxtLayout>
  </UApp>
</template>
