param(
    [Parameter(Mandatory = $true)]
    [string]$ServerUrl,
    [string]$Repo = "TrungNguyen2k8/student-schedule-system",
    [string]$Branch = "server-config",
    [string]$Mode = "cloudflared"
)

$ErrorActionPreference = "Stop"

$normalized = $ServerUrl.Trim().TrimEnd('/')
if ([string]::IsNullOrWhiteSpace($normalized)) {
    throw "ServerUrl must not be empty."
}
if ($normalized -notmatch '^https?://') {
    throw "ServerUrl must start with http:// or https:// (got '$normalized')."
}

$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if (-not $ghCmd) {
    throw "GitHub CLI ('gh') is not installed or not on PATH. Install 'gh' and run 'gh auth login'."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$existingSha = $null
try {
    $shaOut = & $ghCmd.Source api "repos/$Repo/contents/server_config.json?ref=$Branch" --jq .sha 2>$null
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($shaOut)) {
        $existingSha = $shaOut.Trim()
    }
} catch {
    $existingSha = $null
}

$payloadObj = [ordered]@{
    server_url = $normalized
    updated_at = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ")
    mode       = $Mode
}
$jsonText = ($payloadObj | ConvertTo-Json) + "`n"
$contentBase64 = [Convert]::ToBase64String($utf8NoBom.GetBytes($jsonText))

$bodyObj = [ordered]@{
    message = "Update server_config.json ($Mode): $normalized"
    content = $contentBase64
    branch  = $Branch
}
if ($existingSha) {
    $bodyObj["sha"] = $existingSha
}

$tmpFile = [System.IO.Path]::GetTempFileName()
try {
    [System.IO.File]::WriteAllText($tmpFile, ($bodyObj | ConvertTo-Json -Compress), $utf8NoBom)
    & $ghCmd.Source api -X PUT "repos/$Repo/contents/server_config.json" --input $tmpFile | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to update server_config.json on $Repo ($Branch)."
    }
} finally {
    Remove-Item $tmpFile -ErrorAction SilentlyContinue
}

Write-Host "[publish] Updated $Repo ($Branch) -> $normalized" -ForegroundColor Green
