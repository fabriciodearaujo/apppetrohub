# Execute em PowerShell como administrador, após publicar API e aplicar migration.
# Requer Node.js 24 instalado para todos os usuários em Program Files.
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Abra o PowerShell como administrador.' }
$nodeExe = Join-Path $env:ProgramFiles 'nodejs\node.exe'
if (-not (Test-Path -LiteralPath $nodeExe)) { throw 'Instale Node.js 24 para todos os usuários primeiro.' }
$version = & $nodeExe --version
if ($version -notmatch '^v24\.') { throw 'Este piloto foi validado com Node.js 24.' }
$destination = Join-Path $env:ProgramData 'PetroHubVeeder'
if (Test-Path -LiteralPath $destination) { throw 'Instalação existente. Não será sobrescrita; revise antes de reinstalar.' }
$endpoint = Read-Host 'URL completa HTTPS do PetroHub terminando em /api/telemetria/leituras'
$parsed = [uri]$endpoint
if ($parsed.Scheme -ne 'https' -or $parsed.AbsolutePath -ne '/api/telemetria/leituras' -or $parsed.Query -or $parsed.Fragment -or $parsed.UserInfo) { throw 'URL inválida.' }
$deviceIp = Read-Host 'IP privado do TLS4 (Petronol: 10.0.0.31)'
$secureToken = Read-Host 'Credencial exclusiva gerada no painel Medição automática' -AsSecureString
$tokenPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
try { $collectorToken = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($tokenPtr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($tokenPtr) }
if ($collectorToken -notmatch '^phc_[a-f0-9]{64}$') { throw 'Credencial inválida.' }
[void](New-Item -ItemType Directory -Path $destination)
# ACL por SID: somente SYSTEM e administradores; aplicado antes de salvar o segredo.
& icacls.exe $destination /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Não foi possível proteger a pasta. Instalação interrompida.' }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'collector.mjs') -Destination (Join-Path $destination 'collector.mjs')
$config = @{ host = $deviceIp; endpoint = $endpoint; token = $collectorToken } | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path $destination 'config.json'), $config, [Text.UTF8Encoding]::new($false))
$collectorToken = $null
$config = $null
$action = New-ScheduledTaskAction -Execute $nodeExe -Argument ('"{0}" "{1}"' -f (Join-Path $destination 'collector.mjs'), (Join-Path $destination 'config.json')) -WorkingDirectory $destination
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RestartCount 10 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName 'PetroHub-Veeder' -Action $action -Trigger $trigger -Settings $settings -User 'SYSTEM' -RunLevel Highest | Out-Null
Start-ScheduledTask -TaskName 'PetroHub-Veeder'
Write-Host 'Coletor instalado. Confira collector.log e o painel; não considere a instalação validada antes da primeira leitura.'
Write-Host 'Configure o Windows para não suspender. O monitor pode desligar normalmente.'
