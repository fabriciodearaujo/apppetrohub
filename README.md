# Petrohub

Sistema operacional para bases de combustíveis, desenvolvido em Nuxt e integrado ao Supabase. O projeto reúne cadastros, gestão de frota, circuito de ordens, laboratório, certificados, estoques por tanque, CACL, arqueação, conversão de volumes e rotinas administrativas.

O Petrohub foi criado como uma aplicação nova; não depende da infraestrutura Flutter legada. Cada instalação deve utilizar um projeto Supabase configurado pelas migrations deste repositório.

O [PRD do PetroHub](docs/PRD.md) reúne objetivos, fluxos e regras de negócio. O [TRD do núcleo operacional](docs/TRD.md) mapeia implementação, contratos técnicos e testes. O [esquema do backend](docs/BACKEND_SCHEMA.md) mostra entidades, fluxos, RPCs e segurança. O [plano de implementação](docs/IMPLEMENTATION_PLAN.md) organiza decisões, entregas e critérios de aceite. Os documentos estão em revisão e identificam decisões pendentes de validação.

## Stack atual

- Nuxt 4.5.x e Vue 3, com Composition API e TypeScript
- Nuxt UI 4.10.0 e Tailwind CSS 4.3
- Pinia 3
- Supabase por meio do módulo oficial `@nuxtjs/supabase`
- ESLint e `vue-tsc` para validação estática

## Requisitos

- Node.js 22 recomendado
- npm compatível com a versão do Node.js
- Um projeto Supabase
- Supabase CLI para aplicar as migrations por linha de comando

## Instalação

Instale exatamente as dependências registradas no `package-lock.json`:

```bash
npm ci
```

Crie um arquivo `.env` local na raiz. O repositório não fornece um `.env.example`; use estas chaves como referência:

```dotenv
NUXT_PUBLIC_SUPABASE_URL=https://SEU-PROJETO.supabase.co
NUXT_PUBLIC_SUPABASE_KEY=SUA_CHAVE_PUBLICA
NUXT_SUPABASE_SECRET_KEY=SUA_CHAVE_SECRETA
NUXT_PUBLIC_APP_URL=http://localhost:3000
```

`NUXT_SUPABASE_SECRET_KEY` é utilizada somente pelas rotas administrativas em `server/api`. Ela nunca deve ser exposta no navegador nem adicionada ao Git.

No Supabase, configure em **Authentication > URL Configuration**:

- Site URL: `http://localhost:3000`
- Redirect URLs: `http://localhost:3000/confirm` e `http://localhost:3000/redefinir-senha`

## Preparação do banco

`supabase/migrations/` contém o histórico oficial e cumulativo do schema. Não selecione migrations isoladas e não remova arquivos já aplicados. Para preparar um projeto novo:

```bash
npx supabase login
npx supabase link --project-ref SEU_PROJECT_REF
npx supabase db push --include-all
```

Depois das migrations, aplique [`supabase/seed_tcv_tcd.sql`](supabase/seed_tcv_tcd.sql) pelo SQL Editor ou por um cliente PostgreSQL. Esse seed carrega os dados de consulta das tabelas TCD/TCV usados nas conversões de volume.

Para criar o primeiro administrador:

1. Crie o usuário em **Supabase Authentication > Users**.
2. Adapte e execute [`supabase/seed_admin_example.sql`](supabase/seed_admin_example.sql), usando o mesmo UUID e `nivel = 3`.

Os arquivos abaixo são opcionais e não fazem parte da preparação mínima:

- [`supabase/seed_demo.sql`](supabase/seed_demo.sql): dados demonstrativos.
- [`supabase/seed_estoques_exemplo.sql`](supabase/seed_estoques_exemplo.sql): exemplo de saldos de estoque.
- [`supabase/IMPORTACAO_FROTA.md`](supabase/IMPORTACAO_FROTA.md): histórico e critérios da importação inicial da frota.

Não aplique seeds de demonstração em produção sem revisar os dados e os efeitos de limpeza descritos no próprio arquivo.

## Desenvolvimento e validação

```bash
# servidor local
npm run dev

# lint
npm run lint

# TypeScript/Vue
npm run typecheck

# testes unitários disponíveis
node --test tests/*.test.mjs

# build de produção
npm run build

# visualizar a build localmente
npm run preview
```

Os arquivos SQL em `tests/` são testes de fumaça para funções do banco. Eles devem ser executados deliberadamente em um banco de desenvolvimento compatível; usam transação e `ROLLBACK`, mas não são acionados pelo script de testes JavaScript.

## Executar a aplicação

Com o banco e o `.env` configurados:

```bash
npm run dev
```

A aplicação fica disponível, por padrão, em `http://localhost:3000`.

## Tabelas TCD/TCV

As fontes processadas ficam em `supabase/seed_data/`, e o resultado versionado fica em `supabase/seed_tcv_tcd.sql`. Para regenerar os arquivos a partir das planilhas de origem:

```bash
node scripts/import-tabelas-conversao.mjs "<pasta-das-planilhas>"
```

O importador recria os CSVs e o SQL de carga. Revise o diff e valide os testes de conversão antes de substituir dados em qualquer banco. O lookup da aplicação utiliza as tabelas PostgreSQL; planilhas ou arquivos disponibilizados para download não participam diretamente do cálculo.

## Estrutura principal

| Caminho | Responsabilidade |
|---|---|
| `app/pages/` | Páginas e rotas da aplicação |
| `app/components/` | Componentes Vue reutilizáveis |
| `app/composables/` | Estado e regras reutilizáveis no cliente |
| `app/stores/` | Stores Pinia |
| `app/utils/` | Utilitários do frontend |
| `server/api/` | Endpoints executados no servidor Nuxt |
| `server/utils/` | Autorização e utilitários do backend Nuxt |
| `supabase/migrations/` | Histórico oficial do schema, funções, views, triggers e RLS |
| `supabase/seed_data/` | Dados-fonte versionados para TCD/TCV |
| `scripts/` | Importadores e ferramentas reutilizáveis do projeto |
| `tests/` | Testes JavaScript e testes de fumaça SQL |
| `public/` | Arquivos estáticos da interface |

## Funcionalidades e áreas

- Autenticação, recuperação de senha, aprovação de cadastros e controle de acesso por cards.
- Cadastros de empresas, terminais, produtos e suas composições.
- Gestão de transportadoras, motoristas, veículos, reboques e conjuntos.
- Criação e acompanhamento de ordens de compra, venda, carga, descarga e transferência.
- Medições laboratoriais, conversão a 20 °C e emissão de certificados.
- Estoque geral e por tanque, movimentações, transferências e confronto físico × contábil.
- CACL, resultados por tanque, arqueação e tabelas TCD/TCV.
- Programação de vendas, relatórios e módulos administrativos auxiliares.

As rotas mais importantes estão agrupadas em:

- `/circuito/*`: criação, acompanhamento e detalhe de ordens.
- `/laboratorio/*`: medições e conformidade.
- `/operacao/*`: CACL, certificados, bombeios, resultados, calculadora e alocação.
- `/estoques/*`: estoque geral, por tanque, arqueação, transferências e físico × contábil.
- `/frota/*`: cadastros e documentação da frota.
- `/configuracoes/*`: usuários, acesso e cadastros administrativos.

## Convenções de autenticação e Supabase

- No frontend, use somente `useSupabaseClient()` e `useSupabaseUser()`; não instancie o cliente Supabase diretamente.
- `useSupabaseUser()` expõe as claims do JWT. Para obter o UUID, use `useAuthUserId()` em `app/composables/useAuthUserId.ts`.
- A sessão da aplicação fica em `app/stores/auth.ts`.
- O catálogo de módulos fica em `app/utils/modulos.ts` e `app/composables/useModulos.ts`.
- Páginas administrativas usam os middlewares de autenticação e administração.
- Rotas privilegiadas em `server/api` validam o usuário por utilitários de `server/utils/`; o nível de acesso é lido do banco, não do payload enviado pelo cliente.

## Autorização no banco

As tabelas operacionais usam Row Level Security. Em linhas gerais:

- a leitura exige usuário ativo e respeita o escopo de terminal;
- a escrita também verifica o acesso do usuário à tabela pelo mapeamento de cards;
- o vínculo card → tabela é mantido em `public.card_tabela`.

Permissões funcionais devem ser administradas em `/configuracoes/controle-acesso`. Ao criar um ambiente novo, revise especialmente os cards dos módulos administrativos antes de liberar o uso aos operadores.

## Primeiro acesso e usuários seguintes

Depois do primeiro administrador, novos usuários podem ser criados ou aprovados em `/configuracoes/usuarios`. Contas criadas com senha temporária são direcionadas para a troca obrigatória no primeiro acesso.
