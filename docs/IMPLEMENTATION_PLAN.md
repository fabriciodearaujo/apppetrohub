# Plano de implementação — núcleo operacional do PetroHub

- **Versão:** 0.1 — proposta para revisão
- **Data-base:** 28/09/2026
- **Referências:** [PRD](PRD.md), [TRD](TRD.md) e [esquema do backend](BACKEND_SCHEMA.md)
- **Escopo:** conversão a 20 °C, ordens/certificados, estoque, CACL e apurações de sobras/perdas. Não é autorização para alterar dados históricos ou publicar uma regra ainda não aprovada.

## Ponto de partida

O PetroHub **já implementa** consultas TCD/TCV, certificados, arqueação por tabela, CACL, apuração de descarga, devolução de armazenagem e resultado de tanque. O trabalho proposto é homologar essas regras com exemplos reais, cobrir lacunas de testes e segurança, corrigir problemas comprovados e completar o indicador mensal e o bombeio **somente depois de definir suas regras**. A presença de uma tela não prova que o cálculo foi homologado pela operação.

Este plano não atribui prazos nem assume que as migrations no Git correspondem ao estado de todos os bancos remotos. Cada fase deve ter uma entrega revisável e um critério de saída antes da próxima.

## Sequência de execução

| Fase | Prioridade e dependência | Entrega verificável | Critério de saída |
|---|---|---|---|
| **0. Homologar regras** | Primeiro; bloqueia novas fórmulas de bombeio e índice mensal. | Matriz assinada por tipo de diferença, com sinal, volume-base, dimensão, período, arredondamento, status e exemplos da planilha. Decisão sobre compostos por base, saldo de implantação e histórico. | PRD atualizado com decisões explícitas; casos de aceite com entrada e saída esperada. Ambiguidades restantes ficam marcadas como pendentes, não recebem regra presumida. |
| **1. Congelar referência e ampliar regressão** | Após reunir casos reais; pode avançar em paralelo à discussão de regras que não mudam o comportamento atual. | Inventário de versões aplicadas no banco-alvo, testes automatizados e conjunto de cenários aprovados para conversão, certificados, CACL, descarga, devolução e tanque. | Casos atuais reproduzidos sem alterar produção; divergências registradas com causa ou hipótese, sem ajuste de litros para forçar coincidência. |
| **2. Corrigir confiabilidade e apresentação** | Após fase 1 para detectar regressão; independe da fórmula mensal. | Mensagens de faixa TCD/TCV com unidade e precisão legíveis; texto da arqueação alinhado ao comportamento real; rótulos distintos para ambiente, convertido e fiscal; consulta desktop/mobile. | Entradas inválidas bloqueadas sem extrapolação, sem lançamento ou fator fictício; Laboratório e Calculadora de Correção mantêm o mesmo lookup. |
| **3. Fortalecer integridade, segurança e rastreabilidade** | Usa a matriz de testes da fase 1; correções de banco exigem migration própria. | Matriz de autorização por perfil/terminal, auditoria de RPCs `security definer`, testes de cancelamento/reemissão e cadeia ordem → medição → certificado → movimentação → CACL. | Acesso indevido negado no banco, cancelamentos rastreáveis e nenhuma saída operacional contada como ajuste de CACL. |
| **4. Completar apurações gerenciais** | Exige fase 0 aprovada para cada cálculo novo e fases 1–3 para evitar dupla contagem. | Descarga, devolução e tanque conferidos com casos oficiais; apuração de bombeio se houver dados/regras suficientes; percentuais mensais por tipo e dimensões aprovadas; status de pendência/provisório/consolidado. | Cada linha e total podem ser reconstruídos das fontes; numerador e denominador são visíveis; mês sem base válida não mostra 0% enganoso; eventos compartilhados não são somados duas vezes. |
| **5. Homologar e publicar** | Depois de aceite técnico e operacional das fases afetadas. | Testes completos, validação em homologação, procedimento de implantação e monitoramento inicial. | Evidência de aceite, migration aplicada quando necessária, versão publicada e comparação pós-publicação com casos de referência. |

## Decisões obrigatórias da fase 0

Para cada tipo (**bombeio, descarga, devolução de armazenagem e tanque**), registrar a origem exata dos litros comparados, fórmula e sentido do sinal, base do percentual, forma de somar no mês, filtros por terminal/produto/tanque, tratamento de zero/ausência de dados e possíveis sobreposições. Não apresentar um percentual global somando tipos diferentes até comprovar que isso é válido.

Também precisam de decisão explícita:

1. Se `ambiente − volume a 20 °C` na venda deve se chamar devolução de armazenagem, qual seu significado contábil e como tratar resultado negativo. Esse resíduo **não é automaticamente** uma sobra física do tanque.
2. Como medir bombeio: volume de origem e destino, instante e instrumento de medição, rateio e relação com descarga/CACL.
3. Quais terminais medem produto composto e quais medem componentes separados, com data de vigência. O modo de Janaúba não deve ser presumido para todas as bases.
4. Qual planilha e versão são referência para cada caso, e em que etapa ocorre cada arredondamento. Registrar entradas brutas, saídas esperadas e tolerância, sem trocar tabelas TCD/TCV por um fator fixo.
5. Fonte do saldo de implantação por base/produto/tanque, quem pode corrigir histórico e se uma mudança afeta apenas novos lançamentos ou requer reprocessamento controlado.

## Pacotes de trabalho e testes de aceite

| Pacote | Implementação/validação prevista | Testes mínimos |
|---|---|---|
| **Conversão e certificados** (RF-02/03/04/07) | Usar `useConversao.ts` e RPCs TCD/TCV existentes; auditar unidades, seleção da coluna de densidade, precisão do FCV e volume final. Não criar cálculo paralelo. | Gasolina A: 29,5 °C / 0,7130 kg/L / CT 33 °C → densidade a 20 °C 0,7209, coluna 0,720, FCV 0,9847; limites inferior/superior e fora da grade; álcool, petróleo e composto; emissão/cancelamento de certificado. |
| **CACL e arqueação** (RF-04/05/07) | Testar altura × tabela ativa, horário operacional, abertura, entradas, saídas e fechamento. Preservar distinção entre FCV próprio do CACL e TCV do certificado. | Dia com e sem movimento; entrada/saída no limite temporal; fuso `America/Sao_Paulo`; medição em componente separado/misturado; reemissão/cancelamento; diferença `físico − esperado`. |
| **Descarga e devolução** (RF-03/06/07) | Conferir fórmulas já existentes com exemplos aprovados; exibir fonte fiscal e status. | Falta de volume fiscal ou certificado → pendente; venda sem consolidação → provisória; resultado positivo/negativo; agrupamento por ordem/produto; exportação igual à tela. |
| **Bombeio e indicador mensal** (RF-06) | Implementar somente o que a fase 0 aprovar, reutilizando entidades existentes quando suficientes. Separar tipo, base e numerador no relatório. | Soma de casos diários reproduz o mês; filtros por base/produto/tanque; movimento zero; prevenção de dupla contagem; comparação com planilha oficial. |
| **Segurança e histórico** (RF-01/02) | Conferir esquema remoto versus migrations, RLS, permissões das RPCs e trilha de cancelamento/correção. | Usuário sem terminal/acesso negado; usuário de outro terminal negado; admin autorizado; alterações e reprocessamentos auditáveis. |

Os testes automatizados devem entrar na suíte existente em `tests/`; SQL de regressão deve rodar em banco de desenvolvimento com schema e seed TCD/TCV compatíveis. Casos operacionais podem começar documentados, mas não devem permanecer apenas como conferência visual de planilha quando forem estáveis e repetíveis.

## Estratégia de mudança e publicação

1. Para cada pacote, registrar **antes/depois**, regra aprovada, dados usados, arquivos afetados, necessidade de migration e impacto em registros históricos. Evitar alterar um cálculo e reprocessar produção na mesma mudança sem plano específico.
2. Se houver mudança de banco, criar migration cumulativa; nunca editar ou apagar migration já aplicada. Atualizar tipos de banco, consumidores, teste SQL e documentação no mesmo pacote.
3. Validar em ambiente de desenvolvimento/homologação: `npm run lint`, `npm run typecheck`, `node --test tests/*.test.mjs`, testes SQL relevantes e `npm run build`; verificar os fluxos no navegador em desktop e mobile.
4. Antes de qualquer reprocessamento histórico, identificar registros-alvo, guardar comparação/backup recuperável, testar em cópia e obter autorização específica. Não corrigir dados de produção para apenas igualar uma planilha.
5. Publicar código, aplicar migration no Supabase e publicar a aplicação como etapas separadas, conferindo cada estado. Monitorar diferenças por tipo e capacidade de reconstruir os cálculos após a liberação.

## Riscos e limites

- **Regra incompleta:** indicador mensal e bombeio não podem ser concluídos com segurança sem decisão da fase 0.
- **Métodos diferentes:** CACL e certificado têm regras de FCV/arredondamento distintas; números diferentes podem ser legítimos. Homologar cada caminho separadamente.
- **Dados tabulares e implantação:** um ambiente novo sem `supabase/seed_tcv_tcd.sql` ou com migrations divergentes não reproduz a conversão esperada.
- **Histórico operacional:** recalcular lançamentos antigos pode mudar estoque, certificados e relatórios; tratar como projeto controlado, não efeito implícito de um deploy.
- **Escopo deste plano:** não inclui um redesenho completo de frota, financeiro, RH e demais módulos; eles podem receber planos próprios após priorização.

**Próxima ação recomendada:** transformar a planilha escolhida pelo coordenador em uma pequena matriz de casos de aceite para os quatro tipos, aprovar as decisões da fase 0 e então iniciar a fase 1. Nenhuma alteração de código ou banco decorre automaticamente deste documento.
