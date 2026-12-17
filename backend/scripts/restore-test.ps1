param([Parameter(Mandatory = $true)][string]$Archive)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Archive -PathType Leaf)) {
    throw "Backup archive not found: $Archive"
}
$archivePath = (Resolve-Path -LiteralPath $Archive).Path
$scriptPath = Join-Path $PSScriptRoot 'restore_test.py'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
    throw "Restore test helper is missing: $scriptPath. Extract the complete server package."
}

$python = Get-Command python -ErrorAction SilentlyContinue
if (-not $python) { throw 'Python 3.10 or newer is required for the restore test helper. This is separate from normal server startup.' }
$pythonVersion = & python --version 2>&1
if ($LASTEXITCODE -ne 0 -or ($pythonVersion -join ' ') -notmatch 'Python 3\.(1[0-9]|[2-9][0-9])') {
    throw "Python 3.10 or newer is required for the restore test. Found: $($pythonVersion -join ' ')"
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Docker CLI was not found. Start Docker Desktop before running this isolated restore test.' }
& docker info *> $null
if ($LASTEXITCODE -ne 0) { throw 'Docker Engine is unavailable. Start Docker Desktop before running this isolated restore test.' }

Write-Host 'This test uses a newly named disposable PostgreSQL container with no published port.'
Write-Host 'It does not connect to the PhoneStock Compose project or its production database.'
& python $scriptPath $archivePath
if ($LASTEXITCODE -ne 0) { throw 'Isolated restore test failed. The live PhoneStock database was not targeted.' }
