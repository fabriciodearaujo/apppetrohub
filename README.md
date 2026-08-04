# Petrohub

Reescrita greenfield do Base-X em **Nuxt 4** + **Nuxt UI** + **Pinia** + **@nuxtjs/supabase**.

Infra antiga do Flutter **não** é reutilizada. Use um projeto Supabase novo.

## Pré-requisitos

1. Node.js 20+
2. Projeto Supabase novo criado
3. SQL de [`supabase/migrations/001_initial_schema.sql`](supabase/migrations/001_initial_schema.sql) aplicado no SQL Editor

## Setup

```bash
cp .env.example .env
# preencha NUXT_PUBLIC_SUPABASE_URL e NUXT_PUBLIC_SUPABASE_KEY
npm install
npm run dev
```

No Supabase Auth → URL Configuration, adicione:

- Site URL: `http://localhost:3000`
- Redirect URLs: `http://localhost:3000/confirm`, `http://localhost:3000/redefinir-senha`

## Fase 1 (auth) — rotas

| Rota | Função |
|---|---|
| `/login` | Login e-mail/senha |
| `/cadastro` | Solicita acesso (`cadastros_pendentes`) |
| `/esqueci-senha` | Reset por e-mail |
| `/redefinir-senha` | Nova senha (recovery) |
| `/escolher-senha` | Senha definitiva (senha temporária) |
| `/confirm` | Callback OAuth/PKCE |
| `/` | Home shell (após auth) |
| `/perfil` | Perfil do usuário |

## Convenções

- Sempre `useSupabaseClient()` / `useSupabaseUser()`
- Estado de sessão em `stores/auth.ts` (Pinia)
- Middleware `auth` / `guest` para proteção de rotas

## Criar usuário de teste

1. Auth → Users → Add user (e-mail/senha)
2. Inserir linha espelho em `public.usuarios` com o mesmo `id` do `auth.users`, `nivel = 3` (admin) para pular ACL de cards
