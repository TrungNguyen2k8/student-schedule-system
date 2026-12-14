$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$CfRoot = Split-Path -Parent $ScriptDir
$RepoRoot = Split-Path -Parent $CfRoot
$BackupsDir = Join-Path $RepoRoot "backend\data\backups"

New-Item -ItemType Directory -Force -Path $BackupsDir | Out-Null

$Ts = (Get-Date).ToUniversalTime().ToString("yyyyMMdd_HHmmss")
$RelOutput = "..\backend\data\backups\d1_backup_$Ts.sql"

Push-Location $CfRoot
try {
    npx wrangler d1 export bkcal-db --remote --output $RelOutput
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Write-Host "Exported remote D1 backup to $RelOutput"
}
finally {
    Pop-Location
}
