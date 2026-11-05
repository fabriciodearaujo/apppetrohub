# Pedidos de venda e conferência da programação

## Fluxo

1. Vendas → Pedidos de venda: registrar cliente, data prevista, observações, produto, aditivação e litros ambiente. Sem NF, veículo ou movimentação de estoque nesta etapa.
2. Salvar rascunho e depois confirmar, ou confirmar diretamente. Um rascunho não pode ser programado.
3. Na programação, selecionar um pedido confirmado em cada boca. Cliente vem do pedido. Informar produto, aditivação, quantidade, pagamento e NF por boca.
4. O banco confere terminal, cliente, produto, aditivação e saldo agregado de todas as bocas. Uma falha desfaz toda a chamada, inclusive ordens e vínculos anteriores da mesma chamada.
5. A ordem aparece no fluxo existente do circuito. Seu detalhe mostra a solicitação original e a quantidade programada, usando a revisão preservada no momento do vínculo.

Um caminhão pode atender vários pedidos. Um pedido pode ser programado parcialmente, em vários caminhões. O saldo é pedido menos quantidade programada, não quantidade efetivamente carregada. O operador continua emitindo certificados pelo fluxo existente.

## Revisões e cancelamento

Pedidos confirmados exigem motivo para revisão/cancelamento. O histórico registra usuário, antes/depois e revisão. Edição concorrente de uma revisão antiga é rejeitada.

Não é permitido reduzir abaixo do que já foi programado, remover itens programados ou trocar o cliente de um pedido já vinculado. As movimentações vinculadas ficam protegidas contra alterações dos campos conferidos.

**Cancelar saldo pendente não cancela ordens, certificados ou estoque.** A programação vinculada não é excluída nem libera saldo automaticamente. Cancelamento/reprogramação de ordens vinculadas exige uma rotina específica futura; não reutilizar saldo manualmente.

## Escopo e implantação

- Sem integração com ERP. A conferência verifica os dados digitados contra o pedido; não verifica autenticidade fiscal ou confirmação externa do cliente.
- A obrigatoriedade de vínculo aplica-se à rotina de programação de vendas. Vendas avulsas criadas diretamente no Circuito e registros legados não foram convertidos.
- Migration `111_pedidos_venda.sql`: novas tabelas/RLS/RPC, histórico, auditoria e proteção dos vínculos. Não altera saldos nem cria ordens para pedidos existentes.
- Aplicar a migration junto à publicação da interface. A interface antiga de programação sem `pedido_id` será rejeitada após a migration.
- Administradores têm acesso. Usuários com permissão de programação podem gerenciar pedidos pelo link na Programação; o novo card pode ser liberado na administração de permissões. Consulta respeita o terminal do usuário. Permissão só do card Pedidos não concede emissão de ordens.
- Antes de produção, validar com perfil comercial e operador e um pedido de teste no ambiente de homologação. Nenhuma migration de produção é aplicada automaticamente pelo build.

## Validação local

`node --experimental-strip-types --test tests/pedidos-venda.test.mjs tests/programacao-nf.test.mjs`

Defina `PGLITE_MODULE` para executar também o teste SQL em PostgreSQL embarcado. Esse teste usa um substituto da rotina preexistente de criação de ordens, cobrindo o novo wrapper, saldo, revisão, rollback e permissões; não substitui homologação do fluxo completo no Supabase nem teste concorrente em duas conexões.
