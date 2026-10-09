// https://nuxt.com/docs/api/configuration/nuxt-config
export default defineNuxtConfig({
  modules: [
    '@nuxt/eslint',
    '@nuxt/ui',
    '@pinia/nuxt',
    '@nuxtjs/supabase'
  ],

  devtools: {
    enabled: true
  },

  css: ['~/assets/css/main.css'],

  colorMode: {
    preference: 'system',
    fallback: 'light',
    storageKey: 'petrohub-color-mode-v2',
    storage: 'localStorage'
  },

  runtimeConfig: {
    public: {
      appUrl: process.env.NUXT_PUBLIC_APP_URL || 'http://localhost:3000'
    }
  },

  routeRules: {
    // O callback de autenticação recebe a sessão no navegador.
    '/confirm': { ssr: false }
  },

  compatibilityDate: '2026-06-30',

  eslint: {
    config: {
      stylistic: {
        commaDangle: 'never',
        braceStyle: '1tbs'
      }
    }
  },

  supabase: {
    // As rotas usam os middlewares auth/guest do PetroHub. O redirecionamento
    // global do módulo pode correr antes da restauração da sessão no F5.
    redirect: false,
    redirectOptions: {
      login: '/login',
      callback: '/confirm',
      exclude: [
        '/login',
        '/cadastro',
        '/esqueci-senha',
        '/redefinir-senha',
        '/confirm'
      ]
    },
    types: '~/types/database.types.ts'
  }
})
