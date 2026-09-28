# TRD — PetroHub: núcleo operacional

- **Versão:** 0.1 — levantamento técnico para revisão
- **Data-base do código:** 28/09/2026, branch `main` com migrations até `087`
- **Estado:** rascunho; descreve a implementação inspecionada, não uma homologação metrológica nem aprovação das regras pendentes do [PRD](PRD.md).
- **Escopo desta versão:** ordens, laboratório, certificados, conversão, estoque, arqueação, CACL e sobras/perdas. Módulos administrativos e de apoio ficam mapeados em alto nível na seção 12.

## 1. Propósito e regras de manutenção

Este documento liga requisitos de produto a componentes, entidades, cálculos e verificações. Deve responder **onde** uma regra roda, **quais dados** consome e produz, **como** conferir seu resultado e **o que ainda não está decidido**. Para mudanças futuras:

1. Aprovar a regra de negócio no PRD antes de tratá-la como requisito técnico definitivo.
2. Alterar código e/ou banco por migration cumulativa; não editar migrations já aplicadas para corrigi-las.
3. Atualizar casos de regressão, este TRD e o README quando o comportamento mudar.
4. Separar números de diferentes métodos: CACL, certificado, razão de estoque e documento fiscal não são intercambiáveis só porque estão em litros a 20 °C.

**Fontes verificadas:** páginas e composables em `app/`, utilitários em `app/utils/`, API em `server/api/`, migrations em `supabase/migrations/`, dados tabulares em `supabase/seed_data/` e testes em `tests/`. Para o estado efetivo do banco, considerar **a aplicação cumulativa** das migrations; uma migration antiga isolada pode ter sido substituída por outra.

## 2. Arquitetura e limites de responsabilidade

```text
Operador / Laboratório / Coordenação / Administrador
                    │
              Nuxt 4 + Vue 3
       páginas, composables, Pinia
                    │
       @nuxtjs/supabase + autenticação
                    │
      Supabase Postgres: tabelas e RLS
        RPCs, triggers e migrations
                    │
        tabelas de arqueação e TCD/TCV

Rotas administrativas privilegiadas: Nuxt server/api → Supabase
```

| Camada | Responsabilidade atual | Local |
|---|---|---|
| Páginas | Formulários, consultas, estados de tela, filtros e exportações. | `app/pages/` |
| Compartilhamento no cliente | Conversão, parsing, formatação, organização das linhas e estado. | `app/composables/`, `app/utils/`, `app/stores/` |
| API Nuxt | Operações administrativas específicas, como usuários e senha. | `server/api/`, `server/utils/` |
| Banco | Persistência, RLS, integridade, reconciliação e lookups oficiais da aplicação. | `supabase/migrations/` |
| Dados tabulares | TCD/TCV importadas para tabelas PostgreSQL. | `supabase/seed_data/`, `supabase/seed_tcv_tcd.sql` |

O frontend usa `useSupabaseClient()` e `useSupabaseUser()` conforme a convenção do projeto; não instancia outro cliente. O catálogo de rotas/cards fica em `app/utils/modulos.ts`. Um card visível não substitui a autorização no banco.

## 3. Modelo de dados essencial

| Entidade | Papel e vínculos principais | Observação técnica |
|---|---|---|
| `terminais`, `empresas`, `filiais`, `produtos` | Contexto operacional, comercial e fiscal. | `produtos.tabela_alcool` escolhe família tabular; o terminal tem modo de estoque de produtos compostos. |
| `tanques` | Tanque vinculado a produto e terminal; capacidade e lastro. | O lastro é referência operacional, mas integridade do certificado não deve permitir saldo negativo. |
| `tabelas_arqueacao`, `pontos_arqueacao` | Versões da tabela de cada tanque e pares altura/volume. | A consulta usa versão ativa, ponto exato ou interpolação autorizada dentro da faixa. |
| `ordens` | Cabeçalho da operação e vínculos de origem/destino. | Pode agrupar movimentações por produto/compartimento. |
| `movimentacoes` | Lançamentos comerciais/logísticos com volumes ambiente e a 20 °C. | Guarda `qtd_faturada_20` para descarga; não confundir com `entrada_vinte`. |
| `movimentacoes_tanque` | Efeitos físicos/contábeis no tanque, vinculados à movimentação quando aplicável. | Linhas de reconciliação do CACL têm `cacl_id`; consultas operacionais filtram essas linhas quando necessário. |
| `temp_e_dens` | Medição de laboratório e análise do produto/CT. | Alimenta certificado e, quando aplicável, consolidação das saídas. |
| `ordens_analises` | Certificado/resultado analítico ligado a ordem e movimentação. | Triggers validam e sincronizam efeitos de estoque; cancelamento tem regras de auditoria. |
| `cacl` | Abertura, fechamento e resultado diário por tanque. | Persiste volumes, temperaturas, densidades, FCV, entradas, saídas e esperado. |
| `fechamentos_conversao_saida` | Snapshot da consolidação diária da saída a 20 °C. | Usado para distinguir saídas provisórias/consolidadas e impedir recálculo silencioso. |
| `produto_composicoes`, `produto_composicao_itens` | Formação de produtos compostos por componentes. | O modo do terminal determina tanque de produto misturado ou correntes separadas. |

**Relação operacional simplificada:** `ordens → movimentacoes → ordens_analises`; `movimentacoes → movimentacoes_tanque → tanques`; `tanques → tabelas_arqueacao → pontos_arqueacao`; `tanques + movimentacoes_tanque → cacl → resultado_dia_20`. Os vínculos reais incluem outras colunas e triggers; usar as migrations e `app/types/database.types.ts` para alterações de schema.

## 4. Contratos e fluxo de ordens/certificados

### 4.1 Criação da ordem

- A página `app/pages/circuito/criar-ordem.vue` chama `criar_ordens_e_cadastrar_frota(jsonb, jsonb, jsonb)`, introduzida em `069_frota_automatica_pela_ordem.sql`.
- A ordem contém uma ou mais movimentações; o produto e os compartimentos devem continuar rastreáveis. A visão geral e o detalhe acompanham as etapas (`app/pages/circuito/`).
- Não duplicar ordem ou movimentação como efeito de uma consulta. Regras de preenchimento e permissões de cada tipo estão distribuídas entre página, RPC, triggers e constraints; uma alteração precisa verificar as quatro superfícies.

### 4.2 Medição e certificado

- `app/pages/laboratorio/temp-densidade.vue` mantém medições; a tela de certificado consulta `buscar_medicao_laboratorio` e associa a medição ao registro `ordens_analises`.
- A emissão em `app/pages/operacao/certificados/ordem/[id].vue` insere em `ordens_analises`. Triggers do banco validam campos, estoque e componentes e sincronizam saídas; ver migrations `025`, `030`, `031`, `033`, `037`, `042`, `073`, `079` e `085`.
- Para produto composto, `terminais.modo_produtos_compostos` distingue `produto_misturado` de `componentes_separados`; o certificado grava snapshot `modo_estoque_composto`. `073` configura Janaúba como componentes separados. Não assumir que toda base usa esse modo.
- Uma compra/descarga compara `ordens_analises.destino_20c` ao `movimentacoes.qtd_faturada_20`. A função `atualizar_volume_fiscal_20` permite preenchimento posterior; a regra de obrigatoriedade durante o circuito precisa continuar consistente entre UI e banco.

**Critérios de integridade:** impedir certificado duplicado para o mesmo produto/ordem, impedir baixa além do saldo disponível, preservar medição/fator associados e não excluir certificado concluído como atalho de correção sem o processo auditável. Os detalhes efetivos são as constraints/triggers cumulativas, não apenas a validação visual.

## 5. Contrato numérico de conversão

### 5.1 Unidades e entradas

| Campo | Unidade de apresentação | Tratamento implementado |
|---|---|---|
| Temperatura da amostra | °C | Entrada da TCD. |
| Densidade observada | kg/L ou kg/m³ conforme rotina | `normalizarDens` converte valores menores que 10 para kg/m³ multiplicando por 1.000. |
| Densidade a 20 °C | kg/m³ internamente; kg/L em parte da UI | Saída da TCD. |
| Temperatura do CT/tanque | °C | Entrada da TCV para certificado/calculadora; temperatura do tanque no FCV próprio do CACL. |
| FCV | adimensional | Valor tabular ou resultado da regra operacional específica. |
| Volume ambiente / a 20 °C | L | `ambiente × FCV`, com arredondamento próprio de cada fluxo. |

Não converter texto de interface em número sem validação. Valores fora das tabelas devem falhar com mensagem; não extrapolar nem usar a função aproximada em operação sem requisito aprovado.

### 5.2 Caminhos que não devem ser fundidos

| Uso | Fonte de densidade/FCV | Arredondamento/efeito | Local |
|---|---|---|---|
| Certificado e Calculadora de Correção | `lookup_tcd_alcool` + `lookup_tcv_alcool`, ou `lookup_tcd_petroleo` + `lookup_tcv_petroleo`/`lookup_tcv_petroleo_detalhe`; família conforme `produtos.tabela_alcool`. | O lookup do petróleo usa a coluna TCV par escolhida pela regra tabular. A calculadora opcional aplica `Number((volume × FCV).toFixed(3))` e **não grava**. | `useConversao.ts`, `app/pages/laboratorio/calculadora-correcao.vue`, migrations `065`, `068`, `084`, `086`, `087` |
| CACL físico do tanque | TCD para a densidade exibida; `calcular_fcv_cacl(produto, temperatura_tanque)` usa `produtos.coeficiente_expansao_cacl`. | FCV = `round(1 / (1 + (T_tanque − 20) × coeficiente), 4)`. Volume a 20 °C = `round(round(volume_ambiente) × FCV)`; trigger recalcula antes de gravar. | `useConversao.ts`, `app/utils/conversao.ts`, migration `077` |
| Consolidação das saídas do dia | Método de média/coeficiente de saída configurado por produto e medições elegíveis no período. | O CACL consolida as saídas físicas do período e registra o fechamento; certificados isolados não são o denominador da média. | migrations `078`, `081`, `082`; `tests/conversao-saida-diaria.test.mjs` |
| Arqueação do tanque | Tabela ativa de altura × volume em `tabelas_arqueacao` e `pontos_arqueacao`. | Ponto exato ou interpolação linear até 3 casas quando permitida; altura fora da faixa falha. Não é conversão térmica. | migration `060`; `app/pages/estoques/arqueacao.vue` |

**Exemplo de regressão TCD/TCV:** Gasolina A; amostra 29,5 °C, densidade 0,7130 kg/L, CT 33 °C → densidade a 20 °C 0,7209 kg/L, coluna TCV 0,720 kg/L, FCV 0,9847. `tests/conversao-tcd-tcv-smoke.sql` verifica o lookup detalhado e o legado.

**Limite conhecido:** a TCD de álcool carregada cobre, a 29,5 °C, densidade observada de 772 a 809 kg/m³. Uma entrada de 0,8283 kg/L (828,3 kg/m³) deve ser rejeitada, não substituída por uma coluna próxima. A mensagem atual pode expor casas espúrias de ponto flutuante; isso é defeito de apresentação, não autorização para extrapolar.

## 6. CACL: arqueação, período e reconciliação

1. `app/pages/operacao/cacl/index.vue` coleta data, tanque, produto, horários, alturas, temperaturas e densidades nas fases inicial/final. A leitura de arqueação chama `consultar_volume_arqueacao(tanque_id, altura_mm)`.
2. A UI consulta `lookupCacl` e mostra o FCV; o trigger `normalizar_calculo_oficial_cacl` recalcula fator e volume ao gravar os campos correspondentes. O banco é a proteção contra divergência entre tela e persistência.
3. `emitir_cacl_reconciliado` chama a consolidação das saídas e a implementação de reconciliação. O período usa horário local `America/Sao_Paulo`; entradas/saídas de tanque com `data_mov > abertura` e `<= fechamento` entram no dia. Linhas de ajuste com `cacl_id` não entram novamente como movimentações operacionais.
4. Para cada tanque, `esperado_20 = abertura_20 + entradas_20 − saídas_20`; `resultado_dia_20 = fechamento_físico_20 − esperado_20`. Positivo é sobra, negativo é perda.
5. A reconciliação pode criar linhas próprias em `movimentacoes_tanque` para alinhar a abertura e registrar o resultado do fechamento. Elas devem permanecer identificáveis pelo `cacl_id`, para evitar dupla contagem nos relatórios.

**Invariantes para mudança:** não associar saída operacional a um CACL como se ela fosse uma linha de ajuste; não incluir medições de produto sem saída física na média do período; não reaplicar fechamento oficial sem conferir o snapshot. As migrations `075`, `078`, `081` e `082` registram essas separações.

## 7. Estoque e sobras/perdas

| Visão | Fonte e consulta | Fórmula implementada | Agregação/status |
|---|---|---|---|
| Razão ambiente/a 20 °C | `movimentacoes`; `montarLinhasFiscais` em `app/utils/estoqueFiscal.ts`. | Saldo anterior + entradas − saídas, sem apresentar o saldo acumulado como resultado de um único produto quando a visão contém vários. | Filtros por período, empresa, terminal e produto; CSV. |
| Descarga | `movimentacoes.qtd_faturada_20` e `ordens_analises.destino_20c` concluída. | `diferença = destino_20c − fiscal_20`. | Por descarga; resumo mensal por base/produto; pendente se falta fiscal ou certificado. |
| Devolução de armazenagem | Vendas e saídas operacionais em `movimentacoes_tanque` com `cacl_id IS NULL`; consulta `fechamentos_conversao_saida`. | `resíduo = saída_amb − saída_20`. | Agrupamento por ordem/produto; resultado provisório até consolidar o período. |
| Tanque | `cacl` emitido com `resultado_dia_20` e abertura disponível. | `fechamento_físico_20 − (abertura_20 + entradas_20 − saídas_20)`. | Diário por tanque/produto e resumo mensal; CSV. |
| Bombeio | `bombeios` e sua sincronização de movimentações. | Não foi confirmado um confronto gerencial equivalente aos três anteriores. | Regra, base e tela de indicador pendentes de validação. |

As telas atuais calculam `percentual = diferença / base × 100` apenas quando `base > 0`: descarga usa `físico_20`; devolução consolidada usa `ambiente`; tanque usa `saídas_20`. Essas escolhas são **estado do código**, não homologação de um índice mensal único. A definição oficial por tipo continua pendente no PRD. Somar litros de categorias diferentes pode contar o mesmo evento mais de uma vez.

## 8. Segurança, permissões e auditoria

- O módulo `@nuxtjs/supabase` conduz autenticação/redirecionamento; `app/stores/auth.ts` mantém o estado funcional. Páginas operacionais usam middleware `auth`; páginas administrativas têm proteção adicional.
- RLS no Supabase restringe leitura/escrita. O catálogo de cards e `card_tabela` mapeiam permissões; verificar tanto política como chamada de RPC antes de criar um novo caminho de gravação.
- Funções `security definer` exigem revisão especial de checagens de autorização e `search_path`; não presumir que RLS protege automaticamente todo seu corpo.
- Ações de cancelamento de certificado/CACL e ajustes de estoque exigem trilha verificável. Migrations pontuais históricas não são modelo para alteração manual rotineira de dados.
- Chaves secretas do Supabase não entram no cliente nem no Git; endpoints privilegiados ficam em `server/api/`.

## 9. Erros, observabilidade e desempenho

| Situação | Resposta técnica esperada | Estado observado/lacuna |
|---|---|---|
| TCD/TCV sem linha ou entrada fora da faixa | Bloquear consulta, mostrar campo, unidade e faixa sem inventar fator. | RPCs bloqueiam; apresentação de decimais longos pode ser melhorada. |
| Arqueação fora da grade | Bloquear ou usar interpolação **somente** se a tabela ativa permitir. | Implementado em `consultar_volume_arqueacao`. |
| Falta de volume fiscal ou certificado | Resultado pendente, nunca diferença zero presumida. | Implementado na descarga. |
| Saída ainda não consolidada | Marcar provisória e preservar snapshot ao consolidar. | Implementado na consulta de devolução. |
| Diferença entre planilha e sistema | Expor dados, temperatura, densidade, FCV, arredondamento e período; não ajustar litros sem causa identificada. | Requer casos de aceitação versionados por base. |

Consultas de CACL e estoque usam paginação em lotes em telas críticas; alterações devem manter paginação, filtros por terminal e ordem estável. Não há SLA ou meta formal de latência no repositório: medir antes de definir limites. Logs de UI não substituem auditoria no banco.

## 10. Testes e critérios técnicos de aceite

| Nível | Comando/arquivo | Cobertura atual | Complemento necessário |
|---|---|---|---|
| Lint | `npm run lint` | Estilo e erros estáticos configurados. | Executar a cada alteração. |
| Tipos | `npm run typecheck` | Nuxt/Vue/TypeScript e tipos do banco versionados. | Atualizar `database.types.ts` quando contrato RPC/schema mudar. |
| Testes JS | `node --test tests/*.test.mjs` | Consolidação de saídas, médias e compartimentos. | Mais casos de PRD por tipo/base e arredondamento. |
| Smoke SQL | `tests/conversao-tcd-tcv-smoke.sql`; `tests/agrupamento-ordens-smoke.sql` | TCD/TCV, limite tabular e agrupamento. | Rodar em banco de desenvolvimento com schema/seed compatíveis; ambos devem manter rollback. |
| Build | `npm run build` | Compilação de produção. | Conferir fluxo no navegador desktop/mobile antes de liberar. |
| Aceitação operacional | Casos assinados pela coordenação. | Não versionados como suíte completa. | Para cada caso: entradas, método, saída esperada, tolerância e responsável pela aprovação. |

**Aceite mínimo de alteração numérica:** reproduzir caso positivo, limite inferior/superior, entrada fora da grade, produto composto no modo misturado e separado, ausência de movimentação no dia, cancelamento e emissão repetida. Comparar litros antes/depois da alteração em casos históricos sem editar os registros de produção para fazer o teste passar.

## 11. Implantação e compatibilidade

1. `supabase/migrations/` é histórico cumulativo; aplicar na ordem pelo fluxo de Supabase e conferir versão remota. `supabase/seed_tcv_tcd.sql` carrega as grades TCD/TCV após preparar o schema de um ambiente novo.
2. Uma mudança de cálculo deve declarar se afeta **somente novos lançamentos** ou também exige reprocessamento controlado de históricos. Reprocessamento é migração de dados separada, com inventário de alvos, validação e plano de recuperação.
3. Mudanças de função ou tipo RPC exigem sincronizar migrations, `app/types/database.types.ts`, composables, testes SQL e telas consumidoras.
4. Publicar código no GitHub e aplicar migrations no Supabase são ações distintas; deploy da aplicação deve ser verificado separadamente. Este TRD não presume uma plataforma de hospedagem.

## 12. Módulos fora do detalhamento desta versão

O catálogo atual também inclui frota, programação de vendas, suprimentos, financeiro, jurídico, contratos, RH, almoxarifado, manutenção, compliance, suporte e relatórios. Essas áreas possuem páginas e tabelas, mas **não** receberam neste TRD uma análise de contratos, invariantes e testes equivalente à do núcleo operacional. Sua especificação técnica deve ser acrescentada por domínio, conforme prioridade do PRD, sem assumir completude pela existência da rota.

## 13. Matriz PRD → implementação → verificação → lacuna

| PRD | Implementação principal | Verificação disponível | Lacuna para aprovar TRD 1.0 |
|---|---|---|---|
| RF-01 — acesso e escopo | `app/stores/auth.ts`, middlewares, RLS e `card_tabela`. | Lint/tipos; policies nas migrations. | Matriz de permissões por papel/terminal e teste de negação. |
| RF-02 — rastreabilidade | `ordens`, `movimentacoes`, `temp_e_dens`, `ordens_analises`, triggers. | Teste de agrupamento/compartimentos e smoke SQL. | Caso fim a fim com cancelamento e auditoria. |
| RF-03 — separar volumes | Campos `*_amb`, `*_vinte`, `qtd_faturada_20`; telas de certificado e confronto. | Tipos e casos SQL parciais. | Teste de rótulos/exportação e origem do valor fiscal. |
| RF-04 — conversões consistentes | `useConversao.ts`, RPCs TCD/TCV, seeds versionados. | `conversao-tcd-tcv-smoke.sql`. | Matriz por produto/base, limites e precisão de apresentação. |
| RF-05 — CACL por período | Tela CACL, `calcular_fcv_cacl`, emissão/reconciliação, arqueação. | `conversao-saida-diaria.test.mjs`. | Casos integrados abertura/fechamento e timezone por base. |
| RF-06 — apurações separadas | `contabil-fisico.vue`, `resultados.vue`, `fechamentos_conversao_saida`. | Inspeção das fórmulas em código. | Homologar base e sinal dos percentuais; regra de bombeio. |
| RF-07 — pendência/faixa | Validação de RPCs, status provisório e pendente. | Smoke SQL de fora da grade. | Mensagens padronizadas, caso sem medição/saída e UX mobile. |

## 14. Decisões abertas para revisão

1. Qual é, por tipo, o numerador e denominador do percentual mensal oficial? O índice líquido e as sobras/perdas separadas devem coexistir?
2. Como relacionar bombeio, descarga e CACL sem dupla contagem? Quais medições e documentos são a referência de cada um?
3. Quais bases usam produto misturado ou componentes separados, com vigência e critérios de migração de configuração?
4. Qual tolerância por etapa da conversão a 20 °C e qual fonte aprovada para casos de referência de certificados e CACL?
5. Quem pode corrigir volume fiscal, cancelar certificado/CACL e reprocessar histórico, e qual trilha de autorização é exigida?
6. Qual a regra de implantação de saldo por base/produto/tanque para ambientes novos e como distingui-lo do movimento do dia?
7. A calculadora de arqueação deve continuar oferecendo estimativa proporcional por altura ou ser restrita à tabela oficial do tanque? O texto de “fallback” atual deve ser removido ou formalizado?

**Próxima revisão:** validar esta matriz com operador, coordenação de bases e responsável técnico; transformar decisões aprovadas em casos de aceite antes de promover o TRD a 1.0.
