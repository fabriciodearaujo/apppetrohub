-- Após criar o usuário em Authentication > Users, rode (substitua os valores):

 insert into public.usuarios (
   id, nome, nome_apelido, email, nivel, senha_temporaria, layout, status
 ) values (
   '84900a82-3d47-4e3f-9509-ad0d913a3717',
   'Admin Petrohub',
   'Admin',
   'admin@petrohub.local',
   3,
   false,
   1,
   'ativo'
 );
