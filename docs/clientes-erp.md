# Cadastro de clientes do ERP

O cadastro é corporativo, disponível para usuários ativos de todas as bases. Usuários anônimos e inativos não podem consultar. Escrita é restrita a administradores; a migração não concede acesso a outras tabelas.

## Importação inicial

- Fonte: `clientes.xlsx`, aba `clientes`, A1:L4392.
- 4.391 registros, com 4.391 códigos distintos.
- 9 documentos aparecem em dois códigos diferentes: não foram unificados.
- 2 documentos falham na verificação dos dígitos (linhas 240 e 4230): preservados conforme a fonte e sinalizados para conferência.
- Código e documento são texto; documentos são armazenados sem pontuação. Os demais campos da fonte foram preservados.
- SHA-256 da fonte: `25234e1ed944cce70591b4ef991be108d7411b0f8bbfec9c879d340a5311adfd`.
- Os dados pessoais e o script de carga não devem ser versionados no Git. A migration 112 contém somente estrutura, permissões e busca; a carga foi executada separadamente dentro da mesma transação de implantação.

## Busca e seleção

Busca no servidor por código exato/prefixo, nome, fantasia e CPF/CNPJ com ou sem pontuação. Nome não diferencia maiúsculas/minúsculas ou acentos comuns. Limite de 30 resultados; refinar termos quando necessário.

Seletores em Pedidos de venda e em Criar ordem (cliente padrão e por boca). Na programação, o cliente continua vindo do pedido confirmado. A referência gravada nos atuais campos textuais é `código - nome`, sem CPF/CNPJ. Isso evita misturar homônimos e mantém compatibilidade com a conferência de pedidos. Não é uma integração ou sincronização automática com o ERP nem uma chave estrangeira nas movimentações antigas.

Lançamentos anteriores não foram renomeados ou vinculados automaticamente. Alterações futuras no cadastro não devem reescrever o histórico operacional. O arquivo original não foi alterado.

## Verificação

`node --experimental-strip-types --test tests/clientes-erp.test.mjs`

Com `PGLITE_MODULE`, testa a migration, pesquisa, códigos diferentes com o mesmo documento e bloqueios de acesso/escrita. Build e checagem TypeScript complementam os testes.
