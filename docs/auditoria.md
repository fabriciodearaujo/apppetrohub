# Auditoria operacional

Configurações → Auditoria é exclusiva do administrador nível 3 ativo. Há bloqueio
na rota e RLS na tabela. Não se concede acesso por card a operadores ou gestores.

Aplicar a migration 110 antes de disponibilizar a tela. Sem ela, a tela apresenta
erro explícito. O histórico começa na ativação: não há reconstrução retroativa.
Triggers registram alterações confirmadas em CACL, certificados, ordens,
movimentações, estoque por tanque, NFs, bombeios, medições, amostras,
tanques, terminais, usuários, permissões e vínculos de terminais. Alterações nos
campos monitorados entram na mesma transação; rollback também desfaz o evento.
Uma operação pode produzir vários eventos, correlacionados pela transação.

Uma lista explícita de campos operacionais limita os snapshots. Senhas, tokens,
cookies e cabeçalhos completos não são armazenados. Login, tentativas recusadas,
consultas e alterações de senha do Auth não são eventos desta primeira versão.

O autor vem de auth.uid(), nunca do usuário criador da linha. Operações com
service role ou SQL sem identidade autenticada são identificadas como serviço/SQL,
sem atribuição inventada a uma pessoa. IP é o primeiro endereço encaminhado no
cabeçalho da requisição, quando disponível; não é prova de identidade e pode ser
do servidor intermediário. A sessão vem somente do claim session_id, nunca do token.

O admin da aplicação tem somente SELECT. Não há endpoint de edição/exclusão de
auditoria; roles da API não têm escrita direta. O proprietário PostgreSQL continua
capaz de administrar a tabela: isto não é armazenamento externo inviolável.
Definir retenção e acesso a backups antes de eventual política de expurgo; esta
migration não apaga histórico automaticamente.

Validação: testes unitários em tests/auditoria.test.mjs e teste PostgreSQL isolado
via PGlite em tests/auditoria-banco.test.mjs (PGLITE_MODULE deve apontar ao módulo).
O teste isolado não substitui homologação das rotinas completas no Supabase.
