# Acesso a múltiplas bases

## Modelo

- `terminal_id` identifica a base dos lançamentos. `filial_id` continua sendo o cadastro societário/comercial e não substitui o terminal operacional.
- `usuarios.terminal_id` permanece como base principal por compatibilidade. `usuario_terminais` define as bases autorizadas.
- `permissoes` continua definindo as rotinas permitidas. A RLS combina permissão da rotina com o vínculo à base; o seletor visual não concede acesso.
- Administradores (`nivel >= 3`) podem consultar todas as bases. Usuários não administradores só podem consultar/gravar nas bases atribuídas.
- O relatório de sobras e perdas pode consolidar as bases autorizadas. Lançamentos continuam exigindo base específica.

## Implantação

1. Aplicar `100_usuarios_multiplas_bases.sql` antes de publicar a interface. A migração preserva os usuários existentes copiando a base principal para `usuario_terminais`.
2. Conferir a contagem de vínculos e a ausência de usuários operacionais ativos sem base atribuída (exceto os intencionalmente corporativos).
3. Publicar a aplicação. No cadastro de usuários, escolher bases autorizadas e uma base principal para cada usuário.
4. Testar com um operador de uma base, um gestor de duas bases e um administrador. Confirmar tanto a interface quanto chamadas diretas às tabelas e RPCs.

## Cenários de aceite

- Operador de uma base não lista nem grava tanques, ordens, CACL ou certificados de outra base, mesmo alterando manualmente `terminal_id` na chamada.
- Gestor de duas bases consegue alternar o contexto, mas cada lançamento continua associado somente à base escolhida.
- Ao revogar uma base, a próxima carga do perfil ignora uma seleção antiga salva no navegador; a RLS bloqueia o acesso imediatamente.
- Administrador pode consultar o consolidado de todas as bases no relatório de sobras e perdas.
- Usuários legados mantêm acesso à mesma base após a migração.

## Limite desta etapa

Esta implementação trata autorização por base operacional. Isolamento entre empresas diferentes exige uma política própria de concessão de bases por `empresa_id`/`relacoes_terminais` e revisão das RPCs `SECURITY DEFINER` que consultam ou alteram dados de mais de uma empresa.
