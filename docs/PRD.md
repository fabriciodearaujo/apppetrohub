# PRD — PetroHub

- **Versão:** 0.1 (rascunho para validação)
- **Atualizado em:** 28/09/2026
- **Responsável pela aprovação das regras:** proprietário do produto e coordenação de bases
- **Estado:** não aprovado; descreve o produto existente e destaca decisões pendentes.

O [TRD do núcleo operacional](TRD.md) mapeia estes requisitos para componentes, dados, testes e lacunas técnicas.

## 1. Visão do produto

O PetroHub é uma aplicação para registrar e acompanhar a operação de bases de combustíveis, conectando ordens, medições de laboratório, certificados, movimentações, estoques, CACL e resultados de sobras/perdas. Seu objetivo é manter os volumes ambiente e a 20 °C rastreáveis, reduzir lançamentos manuais duplicados e permitir que a operação confira resultados por evento e por período.

Este PRD descreve **o comportamento observado no repositório nesta data**, não certifica a exatidão metrológica das tabelas nem substitui procedimentos, documentos fiscais ou requisitos regulatórios. Quando uma regra ainda depende de validação operacional, ela está identificada como **pendente**, não como funcionalidade pronta.

## 2. Usuários e necessidades

| Perfil | Necessidade principal |
|---|---|
| Operador de base | Criar e acompanhar ordens, informar cargas/descargas e medições, consultar saldos e fechar o dia sem repetir dados. |
| Laboratório | Registrar análises e consultar densidade corrigida, FCV e volumes a 20 °C com a mesma lógica usada nos certificados. |
| Coordenação de bases | Confrontar volumes previstos e medidos; investigar diferenças por base, produto, tanque, operação e período. |
| Administração | Configurar empresas, terminais, produtos, tanques, frota, usuários e permissões, preservando histórico. |

## 3. Objetivos e critérios de sucesso

1. Uma movimentação deve conservar vínculo identificável com ordem, produto, terminal, veículo/compartimento quando aplicável, medição, certificado e seus volumes relevantes.
2. Conversões a 20 °C devem usar a fonte tabular correspondente ao produto; o resultado deve expor entradas, densidade a 20 °C, densidade de consulta e FCV quando a rotina exigir. Valores fora da grade não podem virar fatores estimados silenciosamente.
3. O CACL deve confrontar abertura, entradas, saídas e fechamento físico do tanque no período correto, exibindo a diferença e sua origem.
4. Descargas, devoluções de armazenagem e resultados de tanque devem ser consultáveis separadamente, com filtros e consolidação mensal sem misturar suas bases de comparação.
5. Uma divergência deve poder ser investigada por dados de origem, regra de conversão, período, status de consolidação e arredondamento, sem ajuste manual oculto para “bater” com uma planilha.

**Métricas a acompanhar após instrumentação/validação:** percentual de eventos com todos os dados obrigatórios, quantidade de pendências por tipo, tempo para investigar uma divergência, diferença em litros entre relatório da base e PetroHub e percentual mensal de sobra/perda **com denominador aprovado para cada tipo**. O repositório não implementa hoje uma telemetria formal para essas métricas.

## 4. Escopo atual confirmado no código

| Área | Comportamento atual | Referência principal |
|---|---|---|
| Acesso | Login, usuários, permissões por card e políticas de banco com escopo operacional. | `app/stores/auth.ts`, `app/pages/configuracoes/`, `supabase/migrations/` |
| Circuito | Criação, visão geral e acompanhamento de ordens; análises e certificados ligados à operação. | `app/pages/circuito/`, `app/pages/operacao/certificados/` |
| Laboratório | Medições, conformidade e calculadora de correção apenas para consulta, sem criar movimentação ou certificado. | `app/pages/laboratorio/`, `app/composables/useConversao.ts` |
| Conversão | Lookups TCD/TCV no Supabase; rotinas diferentes podem ter regras de fechamento e arredondamento próprias. | `app/composables/useConversao.ts`, `app/utils/conversao.ts`, `supabase/seed_data/` |
| Estoque | Visões geral e por tanque, descargas, transferências e razão contábil × físico. | `app/pages/estoques/` |
| CACL | Abertura e fechamento por tanque, temperaturas, densidade, arqueação, volume ambiente/a 20 °C e resultado diário. | `app/pages/operacao/cacl/`, `app/pages/operacao/resultados.vue` |
| Frota | Cadastros de veículos, motoristas, transportadoras e documentos. | `app/pages/frota/` |
| Apoio | Bombeios, vendas, relatórios e módulos administrativos listados no catálogo. | `app/utils/modulos.ts` |

O [README](../README.md) descreve instalação e estrutura técnica; este documento descreve finalidade, fluxos e regras de produto. A presença de uma tela não significa que todos os cenários de negócio estejam validados.

## 5. Fluxos principais

### 5.1 Ordem, análise e certificado

1. O operador cria uma ordem com operação, produto, origem/destino, quantidades e dados de transporte/compartimentos aplicáveis.
2. A análise de laboratório fornece temperatura da amostra, densidade observada e temperatura do CT/tanque. A conversão consulta as tabelas de acordo com a classificação do produto.
3. A emissão do certificado registra os volumes apurados e permite rastrear a movimentação correspondente.
4. Uma compra/descarga depende do volume fiscal total a 20 °C para o confronto com o volume de destino apurado a 20 °C. Esse volume fiscal não deve ser inferido automaticamente do volume ambiente sem regra fiscal explícita.

### 5.2 Medição diária e CACL

1. O operador informa ou consulta a altura e o volume de arqueação, temperatura do tanque, temperatura e densidade da amostra na abertura e no fechamento.
2. A tabela de arqueação ativa do tanque fornece o volume ambiente quando disponível. Temperatura do tanque e temperatura da amostra são campos distintos.
3. O período e os horários delimitam quais entradas e saídas entram na apuração. Abertura e fechamento precisam ser identificados sem ambiguidade quanto ao dia operacional.
4. O resultado a 20 °C é comparado com o fechamento físico; o histórico permanece associado ao tanque e à data.

### 5.3 Consulta gerencial

O usuário filtra por período, base/terminal e, onde a tela permite, produto/empresa; consulta linhas operacionais, pendências, totais e exportações CSV. Resultados de descarga e de venda ficam em `Contábil × físico`; resultado do tanque fica em `Sobras e perdas dos tanques`.

## 6. Glossário e regras de cálculo existentes

| Termo | Significado neste produto |
|---|---|
| Volume ambiente | Volume apurado na temperatura da operação/medição; não é automaticamente o volume fiscal a 20 °C. |
| Densidade observada | Densidade da amostra na temperatura da amostra. A entrada pode ser expressa em kg/L ou kg/m³ conforme a rotina; a conversão normaliza a unidade. |
| Densidade a 20 °C | Resultado da consulta TCD para a amostra informada, dentro da faixa disponível. |
| Densidade utilizada na TCV | Coluna efetivamente escolhida na tabela para obter o FCV; pode diferir da densidade a 20 °C antes do arredondamento tabular. |
| FCV | Fator de correção de volume retornado pela consulta apropriada ao produto e à temperatura do CT/tanque. |
| Volume convertido a 20 °C | Volume ambiente × FCV, respeitando o arredondamento da rotina operacional correspondente. |
| Volume fiscal total a 20 °C | Valor declarado no documento fiscal para comparação com a descarga; não é sinônimo do volume ambiente. |

### 6.1 Apurações de diferença

| Tipo | Comparação implementada | Sinal/estado | Onde aparece |
|---|---|---|---|
| Descarga | Volume de destino do certificado a 20 °C **menos** volume fiscal informado a 20 °C. | Positivo = sobra; negativo = perda. Sem um dos dois valores = pendente. | `Contábil × físico` |
| Devolução de armazenagem na venda | Volume ambiente de saída **menos** volume de saída convertido a 20 °C, agrupado por ordem e produto. | A tela chama a diferença de resíduo; distingue resultado provisório de consolidado. Não equiparar automaticamente esse resíduo a ganho físico de tanque. | `Contábil × físico` |
| Tanque | Fechamento físico a 20 °C **menos** (abertura a 20 °C + entradas a 20 °C − saídas a 20 °C). | Positivo = sobra; negativo = perda. Exige fechamento emitido e resultado disponível. | `Sobras e perdas dos tanques` / CACL |
| Bombeio | Existe cadastro/apuração de bombeios, mas **não foi confirmada** nesta revisão uma série gerencial equivalente aos três tipos acima. | Regra e denominador pendentes. | `Gestão de bombeios` |

O índice exibido para os resumos implementados usa `diferença ÷ base × 100` quando a base é positiva. **As bases não são iguais entre tipos**: descarga usa o volume físico a 20 °C; devolução usa o ambiente consolidado; tanque usa saídas a 20 °C. A regra mensal oficial do coordenador — inclusive soma de sobras/perdas ou resultado líquido e tratamento de mês sem movimentação — ainda requer aprovação explícita. Não usar esses percentuais como um indicador único consolidado antes disso.

### 6.2 Conversões e limites

- As tabelas TCD/TCV são dados versionados e carregados no Supabase; o frontend compartilha os lookups em `useConversao.ts`. Não criar fator fixo por produto nem uma segunda lógica independente por tela.
- Consultas fora da faixa da tabela devem informar o limite e bloquear o cálculo tabular. A calculadora de arqueação tem texto antigo que menciona “fallback”, mas o caminho de lookup atual propaga erro fora da faixa; esse texto precisa ser corrigido antes de ser tratado como promessa funcional.
- A calculadora de correção do Laboratório é consulta, não lançamento. Volume ambiente é opcional; sem ele, retorna densidades e FCV.
- O CACL usa fórmula operacional própria para FCV e arredonda o volume conforme a convenção implementada em `volume20CaclFromAmb`; a equivalência dessa regra com planilhas de cada base deve ser validada em casos de referência.
- Caso conhecido para regressão da calculadora de correção: Gasolina A, amostra 29,5 °C, densidade observada 0,7130 kg/L e CT 33,0 °C → densidade a 20 °C 0,7209 kg/L, coluna TCV 0,720 kg/L e FCV 0,9847.

## 7. Requisitos funcionais a preservar

| ID | Requisito | Critério de aceite observável |
|---|---|---|
| RF-01 | Controlar acesso por usuário e módulo, respeitando terminal e permissões do banco. | Usuário sem permissão não grava nem consulta dados fora do seu escopo. |
| RF-02 | Manter rastreabilidade de ordem, análise, certificado e movimentação. | Cada resultado permite localizar seus registros de origem; alterações não apagam o histórico necessário. |
| RF-03 | Exibir separadamente volume ambiente, volume a 20 °C e volume fiscal a 20 °C. | Rótulos e exportações não tratam os três números como equivalentes. |
| RF-04 | Reutilizar as mesmas tabelas e regras de conversão nas rotinas que as consultam. | Casos idênticos têm densidade/FCV idênticos quando contexto e método são iguais; diferenças por método são explicitadas. |
| RF-05 | Apurar CACL por tanque e período operacional. | O fechamento esperado, o físico e a diferença em litros são reproduzíveis a partir dos dados registrados. |
| RF-06 | Exibir descarga, devolução de armazenagem e tanque como resultados distintos. | Cada linha indica referência, valor apurado, diferença, status e dimensão de agrupamento. |
| RF-07 | Sinalizar dados faltantes e cálculos fora da faixa. | Nenhuma pendência recebe automaticamente diferença zero ou FCV estimado. |

## 8. Requisitos não funcionais

- **Precisão e auditoria:** preservar entradas originais, unidade, fonte tabular, versão da regra e critério de arredondamento; não corrigir diferenças alterando valores históricos sem trilha de auditoria.
- **Integridade:** funções, constraints e políticas do Supabase são parte das regras de gravação; migrations aplicadas não devem ser removidas do histórico.
- **Segurança:** autenticação, RLS e segregação por terminal/empresa conforme permissões existentes; segredos apenas no servidor.
- **Usabilidade:** mensagens em português, com valores formatados, unidades e orientação para erros; telas adaptadas a desktop e mobile.
- **Operação:** consultas em períodos extensos devem paginar dados; exportações não devem mascarar linhas pendentes ou provisórias.
- **Verificação:** lint, typecheck, testes, build e casos SQL de conversão após mudança em regra numérica ou migration.

## 9. Pendências de decisão (não implementar como regra definitiva sem validação)

1. **Indicador mensal oficial:** numerador (sobras e perdas separadas ou saldo líquido), denominador para cada tipo, dimensão de agregação (base/produto/tanque) e tratamento de movimentação zero.
2. **Bombeio:** volumes de referência, instante de medição, diferença, sentido do sinal, rateio entre empresas e relação com descarga/tanque para evitar dupla contagem.
3. **Produtos compostos por base:** registrar formalmente quais bases medem componentes separados e quais recebem produto misturado, e a partir de quando vale cada configuração.
4. **Devolução de armazenagem:** confirmar nomenclatura e significado contábil do `ambiente − 20 °C`, inclusive resultados negativos, arredondamento e condição de consolidação.
5. **Planilha oficial da operação:** versionar exemplos de entrada e saída e definir tolerância aceitável de arredondamento por etapa; divergências não devem ser zeradas por ajuste ad hoc.
6. **Calculadora de arqueação:** distinguir estimativa proporcional por altura de consulta à tabela oficial do tanque; retirar a promessa de fallback não implementado e melhorar mensagens de densidade fora da faixa.
7. **Implantação e histórico:** definir fonte do saldo inicial por base/produto/tanque e política de correções retroativas, para não confundir implantação com movimentação do dia.

## 10. Fora do escopo deste PRD inicial

Este documento não autoriza alterar cálculos, migrar dados, mudar especificações de qualidade de combustíveis, automatizar decisões fiscais nem publicar indicadores não aprovados. Não transforma uma diferença entre volume ambiente e a 20 °C em sobra física real por definição. Integrações externas, SLA e metas quantitativas dependerão de requisitos adicionais.

## 11. Fontes de verificação no repositório

- `README.md` e `app/utils/modulos.ts`: visão técnica e catálogo de rotinas.
- `app/pages/circuito/`, `app/pages/operacao/certificados/` e `app/pages/laboratorio/`: fluxo de ordem, análise e certificado.
- `app/pages/estoques/contabil-fisico.vue` e `app/pages/operacao/resultados.vue`: diferenças e resumos exibidos hoje.
- `app/pages/operacao/cacl/`, `app/composables/useConversao.ts` e `app/utils/conversao.ts`: medições e conversões.
- `supabase/migrations/` e `supabase/seed_data/`: schema, regras de banco e dados TCD/TCV.
- `tests/`: casos automatizados e testes SQL de regressão.

**Próximo passo de produto:** revisar com operador e coordenação os itens da seção 9, anexar casos reais aprovados e então elevar o documento para versão 1.0.
