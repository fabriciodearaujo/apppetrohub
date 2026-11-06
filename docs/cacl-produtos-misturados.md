# CACL de produtos armazenados misturados

A migration 120 seleciona `tabela_petroleo` para Diesel B S-10, Diesel B
S-500 e Gasolina C que ainda não possuem coeficiente CACL. Os demais
produtos permanecem em `coeficiente_operacional`; valores existentes não
são substituídos.

O volume ambiente continua vindo da arqueação. A nova RPC
`calcular_correcao_cacl` consulta a TCD pela temperatura/densidade da amostra
e a TCV pela temperatura do tanque e densidade a 20 °C. São as mesmas
consultas usadas pelo laboratório, sem aproximação quando a tabela não
cobre o ponto. Mantém o arredondamento do CACL para litros inteiros.

O trigger recalcula no banco, inclusive em alterações da amostra e dos
campos derivados. Não basta informar manualmente um FCV para contornar a
validação. A variação noturna utiliza a mesma RPC.

Para os produtos no método por tabela, as saídas permanecem nos volumes
a 20 °C já registrados pelas operações/certificados: não são reescritas
pela consolidação diária de coeficiente fixo. O fluxo legado continua
inalterado para os demais produtos. Nenhum histórico é reprocessado.

## Publicação

Aplicar a migration 120 antes de publicar o frontend que chama a nova RPC.
Testar em produção com os dados reais da amostra do tanque antes de emitir
o CACL; os testes locais usam fixtures TCD/TCV para validar roteamento,
trigger, preservação de saídas e compatibilidade do método legado, não
para certificar o conteúdo das tabelas carregadas no banco remoto.

Teste SQL local: definir `PGLITE_MODULE` para o módulo PGlite e executar
`node --test tests/cacl-produtos-misturados.test.mjs`.
