# Petrohub

Reescrita greenfield do Base-X em **Nuxt 4** + **Nuxt UI** + **Pinia** + **@nuxtjs/supabase**.

Infra antiga do Flutter **não** é reutilizada. Use um projeto Supabase novo.

## Pré-requisitos

1. Node.js 20+
2. Projeto Supabase novo criado
3. Rodar no SQL Editor, nesta ordem:
   - [`supabase/migrations/001_initial_schema.sql`](supabase/migrations/001_initial_schema.sql)
   - [`supabase/migrations/002_seed_cards_e_acl_admin.sql`](supabase/migrations/002_seed_cards_e_acl_admin.sql)
   - [`supabase/migrations/003_frota.sql`](supabase/migrations/003_frota.sql)
   - [`supabase/migrations/004_suporte_lab_downloads.sql`](supabase/migrations/004_suporte_lab_downloads.sql)
   - [`supabase/migrations/005_estoques.sql`](supabase/migrations/005_estoques.sql)
   - [`supabase/migrations/006_vendas_circuito.sql`](supabase/migrations/006_vendas_circuito.sql)
   - [`supabase/migrations/007_operacao_critica.sql`](supabase/migrations/007_operacao_critica.sql)
   - [`supabase/migrations/008_estoques_avancados.sql`](supabase/migrations/008_estoques_avancados.sql)
   - [`supabase/migrations/009_operacao_auxiliar.sql`](supabase/migrations/009_operacao_auxiliar.sql)
   - [`supabase/migrations/010_contratos_financeiro.sql`](supabase/migrations/010_contratos_financeiro.sql)
   - [`supabase/migrations/011_corp_modulos.sql`](supabase/migrations/011_corp_modulos.sql)
   - [`supabase/migrations/012_tabelas_conversao_rateio.sql`](supabase/migrations/012_tabelas_conversao_rateio.sql)
   - [`supabase/migrations/013_tcd_alcool_e_tcv_chave.sql`](supabase/migrations/013_tcd_alcool_e_tcv_chave.sql)
   - [`supabase/migrations/014_produto_aditivo.sql`](supabase/migrations/014_produto_aditivo.sql)
   - [`supabase/migrations/015_cards_descricao_em_breve.sql`](supabase/migrations/015_cards_descricao_em_breve.sql)
   - [`supabase/migrations/016_hardening_usuarios.sql`](supabase/migrations/016_hardening_usuarios.sql)
   - [`supabase/migrations/017_regras_conta_e_cadastro.sql`](supabase/migrations/017_regras_conta_e_cadastro.sql)
   - [`supabase/migrations/018_rls_operacional.sql`](supabase/migrations/018_rls_operacional.sql)
   - [`supabase/migrations/019_cadastros_base.sql`](supabase/migrations/019_cadastros_base.sql)
   - [`supabase/migrations/020_escopo_sem_terminal.sql`](supabase/migrations/020_escopo_sem_terminal.sql)
   - [`supabase/migrations/021_movimentacoes_medicao_declarada.sql`](supabase/migrations/021_movimentacoes_medicao_declarada.sql)
   - [`supabase/migrations/022_seed_frota_importada.sql`](supabase/migrations/022_seed_frota_importada.sql) — transportadoras, motoristas, veículos e conjuntos importados
   - [`supabase/migrations/023_seta_certificado_descarga.sql`](supabase/migrations/023_seta_certificado_descarga.sql) — ajuste da seta na emissão do certificado de descarga
   - [`supabase/migrations/024_certificado_por_compartimento.sql`](supabase/migrations/024_certificado_por_compartimento.sql) — emissão de certificado por compartimento
   - [`supabase/seed_tcv_tcd.sql`](supabase/seed_tcv_tcd.sql) — dados oficiais TCV/TCD (substitui qualquer seed amostral)

## Setup

```bash
cp .env.example .env
# preencha NUXT_PUBLIC_SUPABASE_URL, NUXT_PUBLIC_SUPABASE_KEY e NUXT_SUPABASE_SECRET_KEY
npm install
npm run dev
```

`NUXT_SUPABASE_SECRET_KEY` é a *secret key* do projeto (Project Settings → API Keys). Ela
nunca vai para o browser e é usada só pelas rotas em `server/api` que precisam de privilégio
administrativo: criação de usuários, aprovação de cadastros e troca de senha.

No Supabase Auth → URL Configuration:

- Site URL: `http://localhost:3000`
- Redirect URLs: `http://localhost:3000/confirm`, `http://localhost:3000/redefinir-senha`

## Seeds opcionais

Após as migrations e o usuário admin:

- [`supabase/seed_admin_example.sql`](supabase/seed_admin_example.sql) — linha em `usuarios` com `nivel = 3`
- [`supabase/seed_demo.sql`](supabase/seed_demo.sql) — terminais, empresas, tanques, frota, preço e estoque inicial
- [`supabase/seed_estoques_exemplo.sql`](supabase/seed_estoques_exemplo.sql) — tanque mínimo

Os critérios da importação de frota e os vínculos cavalo–reboque que precisam de
confirmação manual estão em [`supabase/IMPORTACAO_FROTA.md`](supabase/IMPORTACAO_FROTA.md).

### Regenerar TCV/TCD a partir das planilhas

```bash
node scripts/import-tabelas-conversao.mjs "C:/Users/allan/Downloads/tabelas"
```

Gera `supabase/seed_data/*.csv` e `supabase/seed_tcv_tcd.sql` (TRUNCATE + INSERT). Excel no Storage/S3 continua só para download; o lookup usa as tabelas Postgres.

Várias telas de relatório exportam **CSV** (separador `;`, BOM UTF-8 para Excel).

## Rotas

| Rota | Função |
|---|---|
| `/login` | Login |
| `/cadastro` | Solicita acesso |
| `/esqueci-senha` | E-mail de recovery |
| `/redefinir-senha` | Nova senha via link do e-mail |
| `/alterar-senha` | Alterar senha (logado) |
| `/escolher-senha` | Troca obrigatória de senha temporária |
| `/` | Início (favoritos) |
| `/sessoes/[slug]` | Cards da sessão |
| `/modulos/[tipo]` | Placeholder do módulo |
| `/configuracoes/usuarios` | Usuários + solicitações pendentes (admin) |
| `/configuracoes/controle-acesso` | ACL de cards (admin) |
| `/configuracoes/cadastros` | Empresas, terminais, filiais e produtos (admin) |
| `/frota/transportadoras` | CRUD transportadoras |
| `/frota/veiculos` | Veículos + conjuntos |
| `/frota/motoristas` | CRUD motoristas |
| `/frota/documentacao` | Datas de documentos por placa |
| `/suporte` | FAQ + abrir solicitação |
| `/suporte/fila` | Fila admin |
| `/laboratorio/temp-densidade` | Medições temp/dens |
| `/relatorios/downloads` | Arquivos TCV/TCD |
| `/estoques/geral` | Estoque por produto (RPC) |
| `/estoques/tanques` | Cadastro + saldo tanques |
| `/estoques/por-tanque` | Ledger diário + avulsa |
| `/estoques/transferencias` | Transferências / consumo |
| `/estoques/compacto` | Compacto final do dia |
| `/estoques/descargas` | Controle de descargas |
| `/estoques/contabil-fisico` | Contábil × físico |
| `/estoques/por-empresa` | Atalho razão por empresa |
| `/vendas/programacao` | Programação de vendas |
| `/vendas/nova` | Nova venda (por compartimento) |
| `/vendas/saidas` | Relatório de saídas |
| `/circuito/visao-geral` | Kanban do circuito |
| `/circuito/criar-ordem` | Criar ordem + NF |
| `/operacao/cacl` | Histórico / emitir CACL |
| `/operacao/certificados` | Certificados origem/destino |
| `/operacao/bombeios` | Bombeios + medições + rateio |
| `/operacao/presets` | Registro de presets |
| `/operacao/resultados` | Resultados por tanque |
| `/operacao/aditivo` | Controle de aditivo |
| `/operacao/calculadora` | Calculadora (estimativa) |
| `/operacao/alocacao` | Tanques × CACL do dia |
| `/almoxarifado/frascos` | Frascos de amostra |
| `/contratos/[tipo]` | Contratos (etanol/particulares/refinarias) |
| `/suprimentos/precos` | Tabela de preços refinaria |
| `/financeiro/conta-corrente` | Conta-corrente refinarias |
| `/laboratorio/conformidade` | Análise de conformidade |
| `/juridico/processos` | Processos jurídicos |
| `/juridico/documentos` | Documentos jurídicos |
| `/rh/colaboradores` | Colaboradores |
| `/rh/treinamentos` | Treinamentos / NRs |
| `/manutencao/ativos` | Ativos |
| `/manutencao/ordens` | Ordens de serviço |
| `/compliance/checklists` | Checklists |
| `/compliance/nao-conformidades` | Não conformidades |
| `/circuito/ordem/[id]` | Detalhe da ordem |
| `/circuito/radar` | Radar por estágio |
| `/circuito/acompanhamento/[status]` | Lista do estágio |
| `/operacao/cacl/[id]` | Visualização / impressão CACL |
| `/perfil` | Perfil |

## Convenções

- Sempre `useSupabaseClient()` / `useSupabaseUser()`
- `useSupabaseUser()` devolve as **claims do JWT**, não o `User`: o id do usuário é `sub`.
  Use `useAuthUserId()` (`app/composables/useAuthUserId.ts`) em vez de acessar `.id`.
- Sessão em `stores/auth.ts`
- Catálogo de módulos em `utils/modulos.ts` + `composables/useModulos.ts`
- Sessões com `somenteAdmin: true` em `SESSOES_MENU` ficam fora do menu e das rotas de
  quem não é nível 3; as páginas correspondentes usam `middleware: ['auth', 'admin']`
- Rotas em `server/api` que precisam de privilégio usam `requireUser` / `requireAdmin`
  (`server/utils/requireAdmin.ts`); o nível vem sempre do banco, nunca do payload

## Autorização no banco

A partir da [migration 018](supabase/migrations/018_rls_operacional.sql) as tabelas
operacionais deixaram de aceitar escrita de qualquer autenticado:

- **Leitura**: exige `usuario_ativo()` e escopo de terminal. Usuário sem `terminal_id`
  (não-admin) não vê dados operacionais; linha sem terminal continua visível a quem
  tem vínculo de terminal.
- **Escrita**: exige, além disso, `pode_escrever_tabela('<tabela>')`, que confere se o
  usuário tem algum card liberado mapeado para aquela tabela em `public.card_tabela`.

O mapa card → tabela é dado, não código: para ajustar quem escreve onde, edite
`public.card_tabela` em vez de reescrever policies.

### Passo manual após a migration 018

Os cards de Jurídico, RH, Manutenção, Compliance e o Radar do circuito passam a existir
no banco, mas nascem sem permissão para ninguém. Libere-os em
`/configuracoes/controle-acesso` para quem precisa deles; caso contrário esses usuários
veem as telas em modo leitura e recebem erro ao salvar.

## Primeiro usuário admin

1. Auth → Users → Add user  
2. Inserir em `public.usuarios` com o mesmo `id` e `nivel = 3` (ver `supabase/seed_admin_example.sql`)

Os usuários seguintes podem ser criados pela própria aplicação em
`/configuracoes/usuarios` (botão **Novo usuário** ou aprovação de uma solicitação
pendente vinda de `/cadastro`). A conta nasce com senha temporária e a troca é
exigida no primeiro acesso.
