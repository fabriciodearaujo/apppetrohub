# Esquema do backend — PetroHub

- **Versão:** 0.1, para revisão
- **Base de análise:** repositório em 28/09/2026; migrations `001`–`087`
- **Abrangência:** núcleo operacional em detalhe; demais domínios em catálogo
- **Origem:** código e migrations locais. Este documento **não** é um dump nem uma introspecção do banco remoto; a paridade com cada ambiente precisa ser conferida pelo histórico de migrations aplicado.

Este mapa complementa o [PRD](PRD.md) (o que o produto precisa resolver) e o [TRD](TRD.md) (requisitos e contratos técnicos). As setas do diagrama relacional abaixo representam chaves estrangeiras verificadas nas migrations. Os fluxos de evento posteriores representam comportamento de aplicação/RPC/trigger e **não** devem ser confundidos com novas relações físicas.

## 1. Onde está o backend

O PetroHub **não tem um servidor de negócio separado** para toda operação. Páginas Nuxt chamam o Supabase pelo módulo `@nuxtjs/supabase`; o PostgreSQL aplica RLS, funções RPC, triggers e constraints. O servidor Nuxt (`server/api/`) atende um conjunto menor de operações administrativas/conta, com checagem própria de usuário.

```mermaid
flowchart LR
  P[Nuxt: páginas e composables] -->|cliente autenticado| A[Supabase Auth]
  P -->|select/insert/update e RPC| G[PostgREST / Supabase]
  P -->|HTTP administrativo| N[Nuxt server/api]
  N -->|usuário validado; serviço privilegiado quando necessário| G
  G --> R[RLS + constraints]
  G --> F[RPCs + triggers]
  R --> D[(PostgreSQL public)]
  F --> D
  D --> T[(TCD / TCV e arqueação)]
```

| Superfície | Local no projeto | Responsabilidade |
|---|---|---|
| UI e cliente Supabase | `app/pages/`, `app/composables/`, `app/stores/` | Entrada de dados, consultas, ações e apresentação; usam os composables do módulo oficial. |
| API Nuxt | `server/api/`, `server/utils/requireAdmin.ts` | Cadastro/aprovação de usuários, senha e outras ações administrativas declaradas nas rotas. |
| Banco | `supabase/migrations/` | Persistência, relações, políticas, validação e cálculo transacional. |
| Tipos TS | `app/types/database.types.ts` | Contratos usados pelo cliente; não substituem a verificação de FKs e políticas nas migrations. |
| Dados de referência | `supabase/seed_data/`, `supabase/seed_tcv_tcd.sql` | Tabelas de conversão consultadas pelas RPCs. |

## 2. Diagrama relacional do núcleo

```mermaid
erDiagram
  TERMINAIS ||--o{ TANQUES : terminal_id
  PRODUTOS ||--o{ TANQUES : produto_id
  TERMINAIS ||--o{ TEMP_E_DENS : terminal_id
  PRODUTOS ||--o{ TEMP_E_DENS : produto_id
  ORDENS ||--o{ TEMP_E_DENS : ordem_id
  MOVIMENTACOES ||--o{ TEMP_E_DENS : movimentacao_id
  ORDENS ||--o{ MOVIMENTACOES : ordem_id
  PRODUTOS ||--o{ MOVIMENTACOES : produto_id
  ORDENS ||--o{ NOTAS_FISCAIS : ordem_id
  PRODUTOS ||--o{ NOTAS_FISCAIS : produto_id
  MOVIMENTACOES ||--o{ ORDENS_ANALISES : movimentacao_id
  ORDENS ||--o{ ORDENS_ANALISES : ordem_id
  TEMP_E_DENS ||--o{ ORDENS_ANALISES : medicao_laboratorio_id
  MOVIMENTACOES ||--o{ MOVIMENTACOES_TANQUE : movimentacao_id
  TANQUES ||--o{ MOVIMENTACOES_TANQUE : tanque_id
  TANQUES ||--o{ CACL : tanque_id
  CACL ||--o{ MOVIMENTACOES_TANQUE : cacl_id
  CACL ||--o| FECHAMENTOS_CONVERSAO_SAIDA : cacl_id
  TANQUES ||--o{ TABELAS_ARQUEACAO : tanque_id
  TABELAS_ARQUEACAO ||--o{ PONTOS_ARQUEACAO : tabela_id
  PRODUTOS ||--o{ PRODUTO_COMPOSICOES : produto_id
  PRODUTO_COMPOSICOES ||--o{ PRODUTO_COMPOSICAO_ITENS : composicao_id
  PRODUTOS ||--o{ PRODUTO_COMPOSICAO_ITENS : componente_produto_id
```

**Leitura:** `A ||--o{ B` indica um A para zero ou mais B no mapa simplificado. Algumas FKs de B são opcionais (`SET NULL`) e algumas relações têm condições adicionais. Consultar a migration para cardinalidade, exclusão, unicidade e vigência exatas; não gerar schema SQL a partir deste desenho.

### Entidades e campos de identificação

| Tabela | Chave/vínculo para investigação | Dados relevantes |
|---|---|---|
| `terminais` | `id` | Escopo da base; `modo_produtos_compostos` (`produto_misturado` ou `componentes_separados`). |
| `produtos` | `id` | `tabela_alcool`, `coeficiente_expansao_cacl`, `coeficiente_expansao_saida`, `metodo_media_temperatura_saida`. |
| `tanques` | `id`, `terminal_id`, `produto_id` | `referencia`, capacidade, lastro e status. |
| `tabelas_arqueacao` / `pontos_arqueacao` | `tanque_id` / `tabela_id` | Versão ativa, altura em mm e volume em L; interpolação se autorizada. |
| `ordens` | `id`, `n_controle` | Tipo, data e terminais dos lados da operação. |
| `movimentacoes` | `id`, `ordem_id`, `produto_id` | `tipo_op`, `data_mov`, volumes ambiente/a 20 °C, `qtd_faturada_20`, compartimentos e dados fiscais/logísticos. |
| `notas_fiscais` | `id`, `ordem_id`, `produto_id` | Documento e quantidades informadas na ordem; o confronto de descarga da tela lê especificamente `movimentacoes.qtd_faturada_20`. |
| `temp_e_dens` | `id`, `ordem_id`, `movimentacao_id`, `produto_id` | Escopo/etapa, horário e validade, amostra, CT, densidade a 20 °C e FCV congelados na medição. |
| `ordens_analises` | `id`, `ordem_id`, `movimentacao_id`, `medicao_laboratorio_id` | Certificado, status, origem/destino ambiente/a 20 °C e snapshot de componentes. |
| `movimentacoes_tanque` | `id`, `tanque_id`, `movimentacao_id`, `cacl_id` | Entradas/saídas ambiente e a 20 °C; `cacl_id` identifica ajustes de reconciliação. |
| `cacl` | `id`, `tanque_id`, `terminal_id`, `data` | Abertura/fechamento, temperaturas, densidades, FCV, entradas, saídas e `resultado_dia_20`. |
| `fechamentos_conversao_saida` | `id`, `cacl_id` único | Janela consolidada, média/FCV, total ambiente, total a 20 °C e fontes de medição. |
| `produto_composicoes` / `produto_composicao_itens` | `produto_id`, `composicao_id`, `componente_produto_id` | Vigência e percentuais dos componentes. |

As tabelas TCD/TCV (`tcd_alcool`, `tcv_alcool`, `tcd_petroleo`, `tcv_petroleo`) são **grades de referência**, não filhos da tabela `produtos` por FK. A seleção da família decorre da classificação do produto e da rotina.

## 3. Fluxos de gravação e leitura

```mermaid
flowchart TD
  O[Criação de ordem] --> CR[RPC criar_ordens_e_cadastrar_frota]
  CR --> OR[(ordens + movimentacoes)]
  CR --> FR[(frota mínima, quando informada)]
  L[Medição de laboratório] --> TD[(temp_e_dens)]
  TD --> TC[Triggers de validação/conversão]
  OR --> CE[Emissão de certificado]
  TC --> CE
  CE --> OA[(ordens_analises)]
  OA --> TE[Triggers de integridade e sincronização]
  TE --> MT[(movimentacoes_tanque)]
  AR[Altura medida] --> VA[RPC consultar_volume_arqueacao]
  VA --> CA[(cacl: abertura e fechamento)]
  MT --> EC[RPC emitir_cacl_reconciliado]
  CA --> EC
  EC --> FS[(fechamentos_conversao_saida)]
  EC --> RC[(cacl emitido + ajustes cacl_id)]
```

| Evento ou consulta | Entrada | Responsável no backend | Tabelas lidas/escritas principais | Saída/efeito |
|---|---|---|---|---|
| Criar ordem | Cabeçalho, compartimentos e dados de frota | `criar_ordens_e_cadastrar_frota` → `criar_ordens_por_alocacao` e `cadastrar_frota_da_ordem` | Escreve `ordens`, `movimentacoes` e cadastro mínimo de frota conforme dados recebidos. | IDs/número da ordem e movimentação; operação transacional. |
| Registrar medição | Produto, terminal, amostra, CT, escopo e vínculo | Inserção em `temp_e_dens`; triggers de validação/cálculo | Escreve `temp_e_dens`; consulta TCD/TCV. | Densidade/FCV da medição oficial e prazo de validade. |
| Emitir certificado | Ordem, movimentação, análise e tanques/componentes | Inserção em `ordens_analises`; triggers de medição, estoque e composição | Escreve `ordens_analises` e efeitos em `movimentacoes_tanque`/movimentação conforme operação. | Certificado e baixa/entrada rastreável; erro se integridade falhar. |
| Informar volume fiscal | ID da movimentação e litros fiscais a 20 °C | RPC `atualizar_volume_fiscal_20` | Atualiza `movimentacoes.qtd_faturada_20`. | Descarga deixa de estar pendente no confronto se houver certificado. |
| Consultar arqueação | Tanque e altura em mm | RPC `consultar_volume_arqueacao` | Lê `tabelas_arqueacao` e `pontos_arqueacao`. | Volume exato ou interpolado; fora da faixa falha. |
| Emitir CACL | Tanque, período e medições inicial/final | `emitir_cacl_reconciliado` → `reconciliar_saidas_diarias_oficiais` → `emitir_cacl_reconciliado_impl` | Lê tanque/movimentos/medições; escreve `fechamentos_conversao_saida`, `cacl` e linhas de ajuste em `movimentacoes_tanque`. | Saídas consolidadas, esperado e resultado diário. |
| Consultar descargas e vendas | Período, base, produto e empresa | Página `contabil-fisico.vue` + leituras Supabase | Lê movimentações, certificados, saídas de tanque e fechamentos. | Diferenças e status; não grava até a ação explícita de volume fiscal. |
| Consultar tanque mensal | Período e terminal | Página `resultados.vue` + leituras Supabase | Lê CACLs emitidos, tanques e produtos. | Resultado diário e resumo mensal/CSV. |

**Atenção:** não são todos os tipos de operação que escrevem as mesmas tabelas ou usam a mesma sequência de trigger. A matriz descreve o caminho principal; compra, venda e transferência precisam de testes de contrato separados.

## 4. Mapa de cálculos no banco

| Cálculo | Funções/dados | Regra e limite relevante |
|---|---|---|
| Densidade de amostra a 20 °C | `lookup_tcd_alcool`, `lookup_tcd_petroleo` sobre `tcd_*` | Seleciona família por produto; bloqueia valores fora da grade. |
| FCV de certificado/calculadora | `lookup_tcv_alcool`, `lookup_tcv_petroleo`, `lookup_tcv_petroleo_detalhe` sobre `tcv_*` | TCV petróleo retorna também coluna efetiva no lookup detalhado; sem fator fixo em tela. |
| Volume a 20 °C de consulta | `useConversao.ts` + `volume20FromAmb` | `ambiente × FCV`, com arredondamento de 3 casas na utilidade de consulta. |
| FCV físico do CACL | `calcular_fcv_cacl` + `produtos.coeficiente_expansao_cacl` | Fórmula operacional específica; **não é** o lookup TCV do certificado. |
| Volume a 20 °C do CACL | `normalizar_calculo_oficial_cacl` | `round(round(ambiente) × FCV)` no banco. |
| Saída diária consolidada | `reconciliar_saidas_diarias_oficiais` + produto/medições elegíveis | Usa período do CACL, configuração de média/coeficiente e snapshot em `fechamentos_conversao_saida`. |
| Resultado do tanque | `emitir_cacl_reconciliado_impl` | `esperado = abertura + entradas − saídas`; `resultado = físico − esperado`, ambiente e a 20 °C separados. |
| Descarga | Consulta de `contabil-fisico.vue` | `certificado.destino_20c − movimentacao.qtd_faturada_20`. |
| Devolução de armazenagem | Consulta de `contabil-fisico.vue` | `saída_amb − saída_20`; status provisório/consolidado. Não é sinônimo de sobra física do tanque. |

As regras detalhadas e pendências de percentual mensal estão no [TRD](TRD.md) e no [PRD](PRD.md). Uma planilha operacional é caso de comparação, não fonte automática da implementação em tempo de execução.

## 5. Triggers e invariantes de maior impacto

| Grupo | Triggers/funções exemplares | Proteção ou efeito |
|---|---|---|
| Ordem e movimentação | `ordens_validar_lado_comercial`, `movimentacoes_validar_compartimentos`, `movimentacoes_validar_produto_operacao` | Consistência da operação, dos compartimentos e do produto autorizado. |
| Laboratório | `temp_e_dens_validar_medias_informadas`, `temp_e_dens_calcular_compartimentos`, `temp_e_dens_auditar` | Medições válidas, vínculo/resultado calculado e trilha de alterações. |
| Certificado | `ordens_analises_aplicar_medicao_laboratorio`, `ordens_analises_validar_integridade_estoque`, `ordens_analises_sincronizar_saida_tanque` | Associação à medição, validação de saldo e lançamento físico. |
| Produtos compostos | `ordens_analises_preparar_componentes_fcv`, `ordens_analises_zz_fcv_componentes_tanque` | Correntes físicas separadas conforme modo do terminal, com FCV e snapshot próprios. |
| Cancelamento de certificado | `ordens_analises_auditar_cancelamento`, `ordens_analises_bloquear_exclusao`, RPC `cancelar_certificado` | Evita tratar `DELETE` direto como fluxo operacional normal. |
| Livro de estoque | `movimentacoes_tanque_validar_livro` | Integridade dos lançamentos por tanque. |
| CACL | `cacl_normalizar_calculo_oficial` e RPC de emissão/cancelamento | Recalcula FCV/volume e registra reconciliação. |

Os nomes acima aparecem em migrations diferentes. A função ou trigger efetiva é a **última definição aplicada**; não copiar o corpo de uma migration intermediária sem verificar as posteriores.

## 6. Segurança e fronteiras de privilégio

```mermaid
flowchart LR
  U[Usuário autenticado] --> MW[Middleware Nuxt]
  U --> RLS[Policies RLS no Postgres]
  MW --> UI[Controle de rota e interface]
  RLS --> E[usuario_ativo + escopo_terminal + card_tabela]
  U --> API[server/api administrativo]
  API --> AD[requireUser / requireAdmin]
  AD --> SR[Service role somente no servidor]
```

- `app/middleware/auth.ts`, `admin.ts` e `guest.ts` controlam navegação; **não** substituem RLS.
- A migration `018_rls_operacional.sql` introduz leitura por usuário ativo/escopo de terminal e escrita com permissão de card/tabela. `card_tabela` liga tipo de card às tabelas.
- A migration posterior `020_escopo_sem_terminal.sql` **substitui** `escopo_terminal`: somente admin dispensa vínculo com terminal; usuário comum precisa ter terminal e só passa para o mesmo terminal ou linha corporativa sem terminal. Não documentar a regra antiga da `018` como se ainda estivesse ativa.
- RPCs `security definer` podem executar com privilégios do dono: revisar validação de usuário, escopo e `search_path` em cada uma; RLS sozinha não é prova de autorização.
- `server/utils/requireAdmin.ts` obtém o usuário da sessão, consulta `usuarios` no banco e exige status ativo e nível administrativo antes de rotas privilegiadas. A service role permanece no servidor.
- `server/api/` inclui rotas de usuários/cadastros e conta/senha; nenhum segredo deve ser enviado ao navegador ou versionado no Git.

## 7. Catálogo dos demais domínios

| Domínio | Tabelas principais identificadas no schema/migrations | Interface principal |
|---|---|---|
| Identidade e acesso | `usuarios`, `cards`, `permissoes`, `relacoes_cards_favoritos`, `cadastros_pendentes`, `card_tabela` | `app/pages/configuracoes/`, login/cadastro |
| Frota | `transportadoras`, `veiculos`, `motoristas`, `conjuntos` | `app/pages/frota/`; cadastro mínimo na criação da ordem |
| Bombeios e presets | `bombeios`, `medicoes`, `presets`, `preset_registro` | `app/pages/operacao/bombeios.vue`, `presets.vue` |
| Financeiro e suprimentos | `conta_corrente_lancamentos`, `tabela_precos_refinaria` | `app/pages/financeiro/`, `suprimentos/` |
| Gestão e apoio | `contratos`, `analises_conformidade`, `processos_juridicos`, `docs_juridicos`, `colaboradores`, `treinamentos_rh`, `ativos`, `os_manutencao`, `checklists_compliance`, `nao_conformidades`, `ajuda`, `arquivos_download` | Módulos correspondentes em `app/pages/` |

Esse catálogo não é um ERD completo desses módulos. Antes de expandi-lo, verificar FKs, políticas, triggers, consumidores e fluxos de alteração de cada domínio.

## 8. Como conferir ou evoluir este esquema

1. Conferir que `supabase_migrations.schema_migrations` do ambiente contém as versões esperadas. Não inferir paridade com produção apenas pelo Git.
2. Revisar FKs/constraints efetivas pelo catálogo PostgreSQL (`pg_constraint`) e comparar com o diagrama; os `Relationships: []` do arquivo TypeScript não listam as FKs para esse fim.
3. Para uma nova operação, acrescentar sua linha na matriz de eventos com tabelas **lidas** e **escritas**, RPC/trigger, checagem de autorização, casos de erro e teste.
4. Para uma mudança numérica, registrar unidade, origem, arredondamento, limite da tabela, exemplos reais aprovados e efeito em históricos. Atualizar PRD/TRD, teste SQL e teste operacional.
5. Para qualquer migration, executar em ambiente de desenvolvimento antes da publicação e confirmar o efeito remoto após aplicação. Código no GitHub e banco aplicado são estados independentes.

### Pontos ainda abertos

- Verificar no banco remoto o mapa físico completo e eventuais divergências entre schema aplicado e migrations versionadas.
- Testar a negação de acesso operacional ao usuário comum sem terminal e revisar a autorização de cada RPC `security definer`.
- Completar diagramas de frota, financeiro e demais módulos somente após priorização.
- Aprovar no PRD a regra do indicador mensal e de bombeio antes de desenhar sua arquitetura definitiva.
