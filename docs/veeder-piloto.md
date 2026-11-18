# Piloto TLS4 — Petronol

## Limites

Somente monitoramento. Único comando transmitido: SOH + I20100. Nenhuma alteração de central, CACL, movimentação ou saldo. Números dos tanques são identificadores externos, não IDs do cadastro. TC-VOLUME zero fica indisponível; mesmo um valor não zero NÃO é rotulado como volume a 20 °C. Confirmar unidades, arqueação, temperatura de referência e relógios com o instalador.

## Implantação (ainda requer execução no ambiente)

1. Aplicar `122_telemetria_veeder.sql` pelo fluxo de migrations do projeto, após revisão. Publicar o aplicativo com a chave de serviço Supabase apenas no servidor.
2. Como admin, abrir Estoque geral → Medição automática. Selecionar PETRONOL, conferir a base e gerar uma credencial. A base é vinculada no servidor: o coletor não escolhe terminal no envio.
3. No PC da base, instalar Node.js 24 para todos os usuários. Copiar `collector.mjs` e `install.ps1` juntos. Executar o instalador em PowerShell elevado: `& .\install.ps1`. Não desabilitar a política de execução global; se bloqueado, submeter ao responsável de TI.
4. Informar a URL HTTPS pública real do PetroHub com `/api/telemetria/leituras`, IP `10.0.0.31` e a credencial. Não usar chave Supabase no PC. O instalador guarda configuração em `%ProgramData%\PetroHubVeeder`, com acesso somente a SYSTEM/administradores, e cria a tarefa `PetroHub-Veeder`.
5. Conferir a primeira leitura e comparar os quatro tanques com a central. O coletor consulta a cada 60s, o painel atualiza a cada 30s e sinaliza atraso após 3min. A idade usa o relógio do PC, não o do TLS4. Sincronizar Windows e confirmar o fuso; não corrigir automaticamente a central.
6. Deixar PC ligado, conectado e sem suspensão. Fazer reserva DHCP com TI para o IP do TLS4. Não abrir portas no roteador. Rever proteção da central com instalador; não mudar configuração de interfaces existentes sem avaliar impacto.

## Validação de campo obrigatória

- Confirmar dados, unidades e relógios. Testar reinício do Windows sem login: tarefa deve executar como SYSTEM (inclusive acesso Wi-Fi da máquina).
- Desconectar internet, mantendo rede local, por alguns minutos: arquivos devem permanecer na pasta `queue`. Reconectar: arquivos confirmados devem desaparecer, sem duplicar registros.
- Interromper conexão ao TLS4: painel deve ficar desatualizado, nunca mostrar zero como nova leitura.
- Revogar coletor no painel: servidor deve rejeitar novos envios e preservar fila local.
- Nada disso foi considerado testado apenas por testes locais do código.

## Operação e recuperação

Logs limitados a dois arquivos de aproximadamente 1 MB, sem token. Fila com até 10000 leituras (~7 dias); se atingir limite, suspende novas coletas e preserva existentes. Não apaga arquivo antes de confirmação HTTP com o mesmo UUID. Retransmissões são idempotentes no banco. Dados históricos reenviados não substituem a leitura atual. Arquivos `.tmp` após queda de energia devem ser inspecionados antes de recuperação manual, nunca descartados automaticamente.

Não executar duas cópias manuais do coletor. A tarefa impede instâncias simultâneas. Para parar: `Stop-ScheduledTask -TaskName PetroHub-Veeder`. Para impedir próximo boot: `Disable-ScheduledTask -TaskName PetroHub-Veeder`. Revogar também a credencial no painel. Histórico não é apagado; definir política de retenção antes de expansão do piloto.

Ao migrar para mini-PC, parar o antigo, criar nova credencial, instalar e validar o novo, e revogar a antiga. Não copiar credenciais para chats/Git. A fila do antigo precisa ser enviada antes da revogação ou arquivada de forma protegida para recuperação.

## Referências

- [Consulta I20100, Veeder-Root](https://docs.veeder.com/gold/download.cfm?doc_id=11256)
- [Segurança TLS4](https://www.veeder.com/us/tls4-series-security-settings)

O protocolo de rede pode estar sem criptografia dentro da LAN. Restringir acesso à rede da automação. HTTPS protege apenas o trecho coletor → PetroHub. O piloto não implementa controle de equipamentos.
