$ErrorActionPreference = 'Stop'
$backendRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$composeFile = Join-Path $backendRoot 'docker-compose.yml'
$envFile = Join-Path $backendRoot '.env'

if (-not (Test-Path -LiteralPath $composeFile -PathType Leaf)) {
    throw "PhoneStock Compose file is missing: $composeFile. Extract the complete server package."
}
if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
    throw 'backend\.env is missing. Run Start-PhoneStock.bat once to create the template and configure its secrets.'
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker CLI was not found. Install Docker Desktop and start it.'
}
Set-Location $backendRoot
$composePrefix = @('compose', '--env-file', $envFile, '--file', $composeFile, '--project-directory', $backendRoot)

Write-Host 'PhoneStock service status:'
& docker @composePrefix ps
if ($LASTEXITCODE -ne 0) { throw 'Could not read Compose status. Start Docker Desktop and retry.' }

Write-Host 'Local server URL: http://127.0.0.1:8000'
Write-Host 'API port: TCP 8000'
Write-Host 'Current LAN addresses:'
$addresses = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue |
    Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address } |
    ForEach-Object {
        $alias = $_.InterfaceAlias
        foreach ($address in $_.IPv4Address) {
            if ($address.IPAddress -notlike '127.*' -and $address.IPAddress -notlike '169.254.*') {
                "${alias}: http://$($address.IPAddress):8000"
            }
        }
    })
if ($addresses.Count -eq 0) {
    Write-Host '  No active non-loopback IPv4 address found.'
} else {
    $addresses | ForEach-Object { Write-Host "  $_" }
}

$failed = $false
try {
    $databaseReady = & docker @composePrefix exec --no-TTY db pg_isready -U phonestock -d phonestock
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL readiness check failed.' }
    Write-Host "PostgreSQL: available ($($databaseReady -join ' '))"
} catch {
    Write-Host "PostgreSQL: unavailable ($($_.Exception.Message))" -ForegroundColor Red
    $failed = $true
}

try {
    $health = Invoke-RestMethod 'http://127.0.0.1:8000/health' -TimeoutSec 3
    if ($health.status -ne 'ok') { throw "Unexpected health response: $($health | ConvertTo-Json -Compress)" }
    Write-Host 'API health: ok (the endpoint also checked the PostgreSQL connection).'
} catch {
    Write-Host "API health check failed: $($_.Exception.Message)"
    Write-Host 'Recent service logs:'
    & docker @composePrefix logs --tail 80 api db
    exit 1
}

Write-Host 'Recent service logs:'
& docker @composePrefix logs --tail 40 api db
if ($LASTEXITCODE -ne 0) { throw 'Could not read recent service logs.' }
if ($failed) { exit 1 }
