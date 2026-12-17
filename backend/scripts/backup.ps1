$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$helper = Join-Path $PSScriptRoot 'backup.py'
if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) {
	throw "PhoneStock backup helper is missing: $helper. Extract the complete project folder."
}
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
	throw 'Python 3.10+ was not found. Install Python and enable the Python launcher/PATH, then retry Backup-PhoneStock.bat.'
}
$pythonVersion = & python --version 2>&1
if ($LASTEXITCODE -ne 0 -or ($pythonVersion -join ' ') -notmatch 'Python 3\.(1[0-9]|[2-9][0-9])') {
	throw "Python 3.10+ is required for backups. Found: $($pythonVersion -join ' ')"
}
& python $helper --project-root $projectRoot
if ($LASTEXITCODE -ne 0) { throw 'Backup failed.' }
