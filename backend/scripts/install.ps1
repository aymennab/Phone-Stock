$ErrorActionPreference = 'Stop'

$backendRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectRoot = (Resolve-Path (Join-Path $backendRoot '..')).Path
$composeFile = Join-Path $backendRoot 'docker-compose.yml'
$envFile = Join-Path $backendRoot '.env'
$startScript = Join-Path $PSScriptRoot 'start.ps1'

foreach ($requiredPath in @($composeFile, (Join-Path $backendRoot 'Dockerfile'), $startScript)) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw "PhoneStock installation file is missing: $requiredPath. Extract the complete project folder and keep its directory structure."
    }
}

$os = Get-CimInstance -ClassName Win32_OperatingSystem
Write-Host "Windows host: $($os.Caption), version $($os.Version)"
if ($os.Caption -notmatch 'Windows 11') {
    throw 'PhoneStock server installation supports Windows 11. No files or database have been changed.'
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker Desktop was not found. Install Docker Desktop for Windows with the WSL 2 backend, start it, then run Install-PhoneStock.bat again.'
}
& docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw 'Docker Engine is not running. Start Docker Desktop, wait for Engine running, then retry. Existing PhoneStock data has not been changed.'
}
& docker compose version *> $null
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose v2 is unavailable. Update Docker Desktop and retry.' }

$bootstrapCode = $null
if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
    function New-HexSecret {
        $bytes = New-Object 'System.Byte[]' 32
        $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $generator.GetBytes($bytes) }
        finally { $generator.Dispose() }
        return ([System.BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant()
    }

    $postgresPassword = New-HexSecret
    $tokenSecret = New-HexSecret
    $bootstrapCode = New-HexSecret
    $lines = @(
        "DATABASE_URL=postgresql+psycopg://phonestock:$postgresPassword@db:5432/phonestock",
        "TOKEN_SECRET=$tokenSecret",
        "BOOTSTRAP_CODE=$bootstrapCode",
        "POSTGRES_PASSWORD=$postgresPassword",
        'IMAGE_ROOT=./data/images',
        'BACKUP_ROOT=./data/backups',
        'ACCESS_TOKEN_MINUTES=15',
        'REFRESH_TOKEN_DAYS=30',
        'MAX_IMAGE_BYTES=12582912'
    )
    [System.IO.File]::WriteAllLines($envFile, [string[]]$lines, [System.Text.Encoding]::ASCII)
    Write-Host 'Created backend\.env with new random secrets. Existing configuration is never overwritten.'
    Write-Host ''
    Write-Host 'ONE-TIME OWNER SETUP CODE (save it privately before closing this window):' -ForegroundColor Yellow
    Write-Host $bootstrapCode -ForegroundColor Yellow
    Write-Host 'Use this code only when creating the first PhoneStock account. It is also stored in backend\.env.'
} else {
    Write-Host 'Keeping the existing backend\.env configuration unchanged.'
    Write-Host 'If the first owner account has not been created yet, retrieve BOOTSTRAP_CODE from backend\.env and keep it private.'
}

$backupDirectory = Join-Path $backendRoot 'data\backups'
New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null

$python = Get-Command python -ErrorAction SilentlyContinue
if (-not $python) {
    Write-Warning 'Python 3.10+ was not found. The PhoneStock server itself runs in Docker, but the current backup and restore-test helpers need host Python. Install Python before using those helpers.'
} else {
    $pythonVersion = & python --version 2>&1
    if ($LASTEXITCODE -ne 0 -or ($pythonVersion -join ' ') -notmatch 'Python 3\.(1[0-9]|[2-9][0-9])') {
        Write-Warning "Host Python 3.10+ is recommended for backup and restore-test helpers. Found: $($pythonVersion -join ' ')"
    } else {
        Write-Host "Host Python available for backup helpers: $($pythonVersion -join ' ')"
    }
}

Write-Host "Project folder: $projectRoot"
Write-Host 'Validating Compose configuration and starting the database and API.'
try {
    & $startScript
} catch {
    Write-Host "Installation/startup did not complete: $($_.Exception.Message)" -ForegroundColor Red
    throw
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $firewallRule = Get-NetFirewallRule -DisplayName 'PhoneStock API (Private LAN)' -ErrorAction SilentlyContinue
    if (-not $firewallRule) {
        New-NetFirewallRule -DisplayName 'PhoneStock API (Private LAN)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8000 -Profile Private | Out-Null
        Write-Host 'Created the inbound TCP 8000 firewall rule for the Private profile only.'
    } else {
        Write-Host 'The PhoneStock Private-profile firewall rule already exists; it was not changed.'
    }
} else {
    Write-Host 'For phone access, run this once in PowerShell opened as Administrator:'
    Write-Host 'New-NetFirewallRule -DisplayName "PhoneStock API (Private LAN)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8000 -Profile Private'
}

Write-Host ''
Write-Host 'Installation finished only after the API and PostgreSQL health checks succeeded.'
Write-Host 'Allow only TCP 8000 on the Windows Private firewall profile. Do not expose PostgreSQL or configure router port forwarding.'
Write-Host 'For backups, run Backup-PhoneStock.bat and copy the archive to an external drive.'