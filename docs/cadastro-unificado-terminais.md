# Cadastro operacional por terminal

O cadastro de locais de operação é feito em Configurações → Cadastros → Terminais.
“Base” é a denominação operacional do mesmo terminal, não um cadastro adicional.
Empresas e produtos continuam com cadastros próprios.

Em Usuários, o terminal principal define a preferência inicial e os terminais
autorizados definem os vínculos de acesso. As regras existentes de administrador,
RLS e seleção de terminais ativos não foram alteradas.

Filiais deixaram de ser oferecidas no cadastro operacional e no formulário de
usuários. Nenhum registro de filial ou vínculo histórico foi apagado. A edição
de usuários não envia filial_id, preservando o valor legado; novos usuários não
recebem esse vínculo pelo formulário. O confronto fiscal mantém seus vínculos
existentes.

Esta alteração não exige migration. Permanecem compatíveis o cookie da seleção,
a RPC salvar_bases_usuario e as tabelas usuario_terminais e filiais. A remoção
física de filiais do banco exigiria uma auditoria separada de dependências e não
faz parte desta simplificação.
