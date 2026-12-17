$ErrorActionPreference = 'Stop'

$backendRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectRoot = (Resolve-Path (Join-Path $backendRoot '..')).Path
$composeFile = Join-Path $backendRoot 'docker-compose.yml'
$envFile = Join-Path $backendRoot '.env'

foreach ($requiredPath in @($composeFile, (Join-Path $backendRoot 'Dockerfile'), (Join-Path $backendRoot '.env.example'))) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw "PhoneStock server file is missing: $requiredPath. Extract the complete server package and keep the backend folder beside the launcher."
    }
}
Set-Location $backendRoot

$os = Get-CimInstance -ClassName Win32_OperatingSystem
Write-Host "Windows host: $($os.Caption), version $($os.Version)"
if ($os.Caption -notmatch 'Windows 11') {
    Write-Warning 'PhoneStock server instructions target Windows 11. Continuing because Docker may still work on this Windows version.'
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker CLI was not found. Install Docker Desktop for Windows, start it, then run Start-PhoneStock.bat again.'
}

if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
    Copy-Item -LiteralPath (Join-Path $backendRoot '.env.example') -Destination $envFile
    throw 'Created backend\.env from the safe example. Set POSTGRES_PASSWORD, TOKEN_SECRET, and BOOTSTRAP_CODE, then run Start-PhoneStock.bat again.'
}

$settings = @{}
foreach ($line in Get-Content -LiteralPath $envFile) {
    if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#') { continue }
    if ($line -notmatch '^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$') {
        throw "Invalid backend\.env line. Expected KEY=value syntax: $line"
    }
    $settings[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
}

foreach ($key in @('POSTGRES_PASSWORD', 'TOKEN_SECRET', 'BOOTSTRAP_CODE')) {
    if (-not $settings.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($settings[$key]) -or $settings[$key] -match 'replace-with|change-me') {
        throw "Set a unique value for $key in backend\.env. Do not use the example placeholder."
    }
}
if ($settings['POSTGRES_PASSWORD'] -notmatch '^[A-Za-z0-9_-]{24,}$') {
    throw 'POSTGRES_PASSWORD must contain at least 24 letters, digits, underscores, or hyphens. Hexadecimal is recommended because Compose embeds this value in the database URL.'
}
if ($settings['TOKEN_SECRET'] -notmatch '^[A-Za-z0-9_-]{32,}$') {
    throw 'TOKEN_SECRET must contain at least 32 letters, digits, underscores, or hyphens.'
}
if ($settings['BOOTSTRAP_CODE'] -notmatch '^[A-Za-z0-9_-]{24,}$') {
    throw 'BOOTSTRAP_CODE must contain at least 24 letters, digits, underscores, or hyphens.'
}

Write-Host 'Host Python is not required; the API and its Python dependencies run inside Docker.'
Write-Host 'Checking Docker Desktop and Compose...'
& docker info *> $null
if ($LASTEXITCODE -ne 0) { throw 'Docker Engine is unavailable. Start Docker Desktop, wait for Engine running, and retry.' }
& docker compose version
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose v2 is unavailable. Update Docker Desktop and retry.' }

$composePrefix = @('compose', '--env-file', $envFile, '--file', $composeFile, '--project-directory', $backendRoot)
& docker @composePrefix config --quiet
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose configuration is invalid. Check backend\.env and backend\docker-compose.yml.' }

Write-Host 'Starting PostgreSQL and API containers. PostgreSQL remains private to the Compose network.'
& docker @composePrefix up -d --build
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose could not start PhoneStock. Run Check-PhoneStock.bat for service logs.' }

$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
    try {
        $health = Invoke-RestMethod 'http://127.0.0.1:8000/health' -TimeoutSec 3
        if ($health.status -eq 'ok') { $ready = $true; break }
    } catch {
        Start-Sleep -Seconds 2
    }
}
if (-not $ready) {
    & docker @composePrefix logs --tail 100 api db
    throw 'PhoneStock did not pass its API/database health check. Review the logs above; the server is not reported as ready.'
}

$dbReady = & docker @composePrefix exec --no-TTY db pg_isready -U phonestock -d phonestock
if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL is not accepting connections. Review Check-PhoneStock.bat logs.' }

$pythonVersion = & docker @composePrefix exec --no-TTY api python --version
if ($LASTEXITCODE -ne 0) { throw 'Could not verify the API container Python runtime.' }
$dependencies = & docker @composePrefix exec --no-TTY api python -c 'import fastapi, sqlalchemy, psycopg, alembic'
if ($LASTEXITCODE -ne 0) { throw 'An API Python dependency is missing from the container. Rebuild with Start-PhoneStock.bat and inspect API logs.' }

$migrationCurrent = & docker @composePrefix exec --no-TTY api alembic current
if ($LASTEXITCODE -ne 0) { throw 'Could not read the database migration revision.' }
if (($migrationCurrent -join "`n") -notmatch '\(head\)') {
    throw "Database migrations are not at the latest Alembic head. Current output: $($migrationCurrent -join ' ')"
}

Write-Host "PhoneStock is healthy at http://127.0.0.1:8000 (API container $pythonVersion)."
Write-Host 'The health endpoint also queries PostgreSQL. Alembic migrations reached the current head.'
Write-Host 'Host Python is not required; no host PostgreSQL service is used or exposed.'
Write-Host 'Phone URLs on active network adapters:'
Get-NetIPConfiguration -ErrorAction SilentlyContinue |
    Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address } |
    ForEach-Object {
        $alias = $_.InterfaceAlias
        foreach ($address in $_.IPv4Address) {
            if ($address.IPAddress -notlike '127.*' -and $address.IPAddress -notlike '169.254.*') {
                Write-Host "  ${alias}: http://$($address.IPAddress):8000"
            }
        }
    }
Write-Host "Project files: $projectRoot"
Write-Host 'Allow only TCP 8000 on the Windows Private firewall profile. Do not expose PostgreSQL or forward ports on the router.'
