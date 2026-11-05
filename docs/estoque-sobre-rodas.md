# Estoque sobre rodas — primeira versão

Migração 115, inicialmente apenas nas quatro posições comerciais de Teixeira.
Não representa tanque físico, não possui arqueação e não participa diretamente do CACL.

## Recebimento

No certificado de destino, informar as parcelas retidas por movimentação, placa e
compartimento e o instante efetivo (Brasília). A NF é obtida da movimentação, não
digitada novamente. A compra conserva o volume total apurado; o livro do tanque
recebe somente o restante. A parcela a 20 °C é proporcional à apuração total do
certificado, com precisão de três casas; o restante físico absorve arredondamentos.
Sem parcelas, o fluxo anterior continua inalterado. Na retenção integral, a última
parcela absorve o arredondamento para preservar exatamente o volume total.

## Descarga posterior

Informar tanque, horário e volumes ambiente e a 20 °C apurados, com referência da
apuração nas observações. O mesmo volume a 20 °C sai do lote e entra no tanque.
O ambiente de referência do caminhão é baixado proporcionalmente; ele não é uma
nova leitura física. Não há conversão automática entre temperaturas diferentes.
Diferenças reais de apuração não são ajustadas automaticamente nesta versão.
Venda direta do caminhão e cancelamento de descarga posterior não estão disponíveis.
Recebimento que já teve descarga posterior não pode ser cancelado.

## Controles

- RPC de descarga exige usuário ativo, permissão de certificados e escopo do terminal.
- Lotes e descargas não admitem escrita direta pelo cliente.
- Chave idempotente, bloqueio do lote, capacidade física e limite por posição.
- Períodos com CACL emitido não podem receber retroativos deste fluxo.
- Auditoria operacional registra criação/cancelamento de lotes e descargas.
- Estoque geral distingue consolidado de tanques + rodas do movimento físico.

## Publicação

Aplicar a migração antes de publicar o frontend. Validar em ambiente de teste:
recebimento parcial, retenção integral, descarga parcial e final, saldo insuficiente,
duplicidade, cancelamento, capacidade, terminal incorreto e CACL fechado.
Nenhum saldo antigo é migrado automaticamente e nenhuma compra real é criada
por esta migração.
