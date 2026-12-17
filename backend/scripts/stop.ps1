$ErrorActionPreference = 'Stop'
$backendRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$composeFile = Join-Path $backendRoot 'docker-compose.yml'
$envFile = Join-Path $backendRoot '.env'

if (-not (Test-Path -LiteralPath $composeFile -PathType Leaf)) {
    throw "PhoneStock Compose file is missing: $composeFile. Extract the complete server package."
}
if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
    throw 'backend\.env is missing. Run Start-PhoneStock.bat to initialize the server configuration first.'
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker CLI was not found. Install Docker Desktop and start it.'
}

Set-Location $backendRoot
$composePrefix = @('compose', '--env-file', $envFile, '--file', $composeFile, '--project-directory', $backendRoot)
& docker @composePrefix stop
if ($LASTEXITCODE -ne 0) { throw 'Could not stop PhoneStock services. Database and image volumes were not removed.' }
Write-Host 'PhoneStock containers stopped. Database and image volumes are preserved.'
