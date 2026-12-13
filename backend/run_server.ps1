param(
    [string]$BindHost = "0.0.0.0",
    [int]$Port = 8000,
    [switch]$LocalOnly,
    [string]$StaticUrl = ""
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$VenvDir = Join-Path $ScriptDir ".venv"
$VenvActivate = Join-Path $VenvDir "Scripts\Activate.ps1"
$VenvPython = Join-Path $VenvDir "Scripts\python.exe"
$RequirementsFile = Join-Path $ScriptDir "requirements.txt"
$ToolsDir = Join-Path $ScriptDir "tools"
$PublishScript = Join-Path $ScriptDir "publish_server_url.ps1"

function Ensure-Cloudflared {
    $cmd = Get-Command cloudflared -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    $localExe = Join-Path $ToolsDir "cloudflared.exe"
    if (Test-Path $localExe) {
        return $localExe
    }

    if (-not (Test-Path $ToolsDir)) {
        New-Item -ItemType Directory -Path $ToolsDir -Force | Out-Null
    }

    $downloadUrl = "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe"
    Write-Host "[tunnel] Downloading cloudflared to $localExe ..." -ForegroundColor Cyan
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $downloadUrl -OutFile $localExe -UseBasicParsing
    if (-not (Test-Path $localExe)) {
        throw "cloudflared download failed."
    }
    return $localExe
}

$tunnelProc = $null
Push-Location $ScriptDir
try {
    if (-not (Test-Path $VenvDir)) {
        Write-Host "[setup] Creating Python virtual environment at $VenvDir ..." -ForegroundColor Cyan
        python -m venv $VenvDir
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create virtual environment."
        }

        if (Test-Path $VenvActivate) {
            . $VenvActivate
        }

        if (Test-Path $RequirementsFile) {
            Write-Host "[setup] Installing backend dependencies from requirements.txt ..." -ForegroundColor Cyan
            & $VenvPython -m pip install --upgrade pip
            & $VenvPython -m pip install -r $RequirementsFile
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to install Python dependencies."
            }
        }

        Write-Host "[setup] Installing Playwright Chromium browser (optional for MyBK sync) ..." -ForegroundColor Cyan
        try {
            & $VenvPython -m playwright install chromium
        } catch {
            Write-Warning "Playwright Chromium install failed or was skipped. Run 'python -m playwright install chromium' later to enable MyBK scraping."
        }
    } else {
        Write-Host "[env] Activating existing virtual environment at $VenvDir ..." -ForegroundColor Green
        if (Test-Path $VenvActivate) {
            . $VenvActivate
        }

        if ((Test-Path $RequirementsFile) -and (Test-Path $VenvPython)) {
            & $VenvPython -c "import uvicorn" 2>$null
            if ($LASTEXITCODE -ne 0) {
                Write-Host "[setup] Installing missing backend dependencies ..." -ForegroundColor Cyan
                & $VenvPython -m pip install -r $RequirementsFile
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to install Python dependencies."
                }
            }
        }
    }

    if (-not (Test-Path $VenvPython)) {
        $VenvPython = "python"
    }

    # Collect local LAN IPv4 addresses
    $lanIps = @()
    try {
        $lanIps = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object {
                $_.IPAddress -ne "127.0.0.1" -and
                $_.IPAddress -notlike "169.254.*" -and
                $_.AddressState -eq "Preferred"
            } |
            Select-Object -ExpandProperty IPAddress -Unique
    } catch {
        try {
            $lanIps = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
                Where-Object {
                    $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                    $_.IPAddressToString -ne "127.0.0.1" -and
                    $_.IPAddressToString -notlike "169.254.*"
                } |
                ForEach-Object { $_.IPAddressToString } |
                Select-Object -Unique
        } catch {
            $lanIps = @()
        }
    }

    $publicUrl = $null
    if (-not [string]::IsNullOrWhiteSpace($StaticUrl)) {
        $publicUrl = $StaticUrl.Trim().TrimEnd('/')
        try {
            & $PublishScript -ServerUrl $publicUrl -Mode "static"
        } catch {
            Write-Warning "Could not publish static URL to GitHub: $($_.Exception.Message)"
        }
    } elseif (-not $LocalOnly) {
        if (-not (Test-Path $ToolsDir)) {
            New-Item -ItemType Directory -Path $ToolsDir -Force | Out-Null
        }

        try {
            $cloudflaredExe = Ensure-Cloudflared
            $logFile = Join-Path $ToolsDir "cloudflared.log"
            $outLogFile = Join-Path $ToolsDir "cloudflared.out.log"
            $maxAttempts = 3
            $retryDelays = @(5, 10)

            for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
                Remove-Item $logFile, $outLogFile -ErrorAction SilentlyContinue
                Write-Host "[tunnel] Starting Cloudflare Quick Tunnel (attempt $attempt/$maxAttempts) for http://127.0.0.1:$Port ..." -ForegroundColor Cyan

                $tunnelProc = Start-Process -FilePath $cloudflaredExe `
                    -ArgumentList @("tunnel", "--url", "http://127.0.0.1:$Port", "--no-autoupdate") `
                    -RedirectStandardError $logFile `
                    -RedirectStandardOutput $outLogFile `
                    -NoNewWindow `
                    -PassThru

                $rateLimited = $false
                $deadline = (Get-Date).AddSeconds(25)
                while ((Get-Date) -lt $deadline) {
                    Start-Sleep -Milliseconds 500
                    if ($tunnelProc.HasExited) {
                        break
                    }
                    foreach ($candidateLog in @($logFile, $outLogFile)) {
                        if (Test-Path $candidateLog) {
                            $logText = Get-Content $candidateLog -Raw -ErrorAction SilentlyContinue
                            if ($logText -match '(https://[a-z0-9-]+\.trycloudflare\.com)') {
                                $publicUrl = $Matches[1]
                                break
                            }
                            if ($logText -match '(?i)\b429\b|too many requests') {
                                $rateLimited = $true
                                break
                            }
                        }
                    }
                    if ($publicUrl -or $rateLimited) {
                        break
                    }
                }

                if ($publicUrl) {
                    try {
                        & $PublishScript -ServerUrl $publicUrl -Mode "cloudflared"
                    } catch {
                        Write-Warning "Tunnel started ($publicUrl), but failed to publish to GitHub: $($_.Exception.Message)"
                    }
                    break
                }

                if ($tunnelProc -and -not $tunnelProc.HasExited) {
                    Stop-Process -Id $tunnelProc.Id -Force -ErrorAction SilentlyContinue
                }
                $tunnelProc = $null

                if ($attempt -lt $maxAttempts) {
                    $delaySec = $retryDelays[$attempt - 1]
                    $reason = if ($rateLimited) { "Cloudflare rate-limited (429)" } else { "Cloudflare tunnel failed or timed out" }
                    Write-Warning "$reason on attempt $attempt/$maxAttempts. Retrying in ${delaySec}s..."
                    Start-Sleep -Seconds $delaySec
                }
            }
        } catch {
            if ($tunnelProc -and -not $tunnelProc.HasExited) {
                Stop-Process -Id $tunnelProc.Id -Force -ErrorAction SilentlyContinue
            }
            $tunnelProc = $null
            Write-Warning "Cloudflare Tunnel setup failed: $($_.Exception.Message)."
        }

        if (-not $publicUrl) {
            $sshCmd = Get-Command ssh -ErrorAction SilentlyContinue
            if ($sshCmd) {
                try {
                    $sshLogFile = Join-Path $ToolsDir "ssh_tunnel.log"
                    $sshErrLogFile = Join-Path $ToolsDir "ssh_tunnel.err.log"
                    Remove-Item $sshLogFile, $sshErrLogFile -ErrorAction SilentlyContinue

                    Write-Host "[tunnel] Cloudflare failed; falling back to localhost.run via SSH ..." -ForegroundColor Yellow
                    $tunnelProc = Start-Process -FilePath $sshCmd.Source `
                        -ArgumentList @(
                            "-o", "StrictHostKeyChecking=no",
                            "-o", "ExitOnForwardFailure=yes",
                            "-o", "ServerAliveInterval=30",
                            "-R", "80:127.0.0.1:$Port",
                            "nokey@localhost.run"
                        ) `
                        -RedirectStandardOutput $sshLogFile `
                        -RedirectStandardError $sshErrLogFile `
                        -NoNewWindow `
                        -PassThru

                    $sshDeadline = (Get-Date).AddSeconds(20)
                    while ((Get-Date) -lt $sshDeadline) {
                        Start-Sleep -Milliseconds 500
                        if ($tunnelProc.HasExited) {
                            break
                        }
                        foreach ($candidateLog in @($sshLogFile, $sshErrLogFile)) {
                            if (Test-Path $candidateLog) {
                                $sshText = Get-Content $candidateLog -Raw -ErrorAction SilentlyContinue
                                if ($sshText -match '(https://[a-z0-9.-]+\.lhr\.life)') {
                                    $publicUrl = $Matches[1]
                                    break
                                }
                            }
                        }
                        if ($publicUrl) {
                            break
                        }
                    }

                    if ($publicUrl) {
                        try {
                            & $PublishScript -ServerUrl $publicUrl -Mode "localhost.run"
                        } catch {
                            Write-Warning "localhost.run tunnel started ($publicUrl), but failed to publish to GitHub: $($_.Exception.Message)"
                        }
                    } else {
                        if ($tunnelProc -and -not $tunnelProc.HasExited) {
                            Stop-Process -Id $tunnelProc.Id -Force -ErrorAction SilentlyContinue
                        }
                        $tunnelProc = $null
                    }
                } catch {
                    if ($tunnelProc -and -not $tunnelProc.HasExited) {
                        Stop-Process -Id $tunnelProc.Id -Force -ErrorAction SilentlyContinue
                    }
                    $tunnelProc = $null
                    Write-Warning "localhost.run fallback failed: $($_.Exception.Message)."
                }
            }
        }

        if (-not $publicUrl) {
            $lanHint = if ($lanIps.Count -gt 0) { "http://$($lanIps[0]):$Port" } else { "http://<LAN_IP>:$Port" }
            Write-Warning "All public tunnel attempts failed. Server will continue running locally ($lanHint)."
        }
    }

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " Student Schedule System Backend Server" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
    if ($publicUrl) {
        Write-Host " Public HTTPS Server : $publicUrl" -ForegroundColor Green
        Write-Host " Public Admin Panel  : $publicUrl/admin" -ForegroundColor Green
    }
    Write-Host " Local PC / Admin Dashboard : http://127.0.0.1:$Port/admin"
    Write-Host " Android Emulator URL       : http://10.0.2.2:$Port"
    if ($lanIps.Count -gt 0) {
        Write-Host " Android Device (LAN Wi-Fi) :" -ForegroundColor Yellow
        foreach ($ip in $lanIps) {
            Write-Host "   -> http://${ip}:$Port" -ForegroundColor Yellow
        }
    } else {
        Write-Host " Android Device (LAN Wi-Fi) : Could not auto-detect LAN IPv4 (run 'ipconfig')." -ForegroundColor Yellow
    }
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host ""

    & $VenvPython -m uvicorn app.main:app --host $BindHost --port $Port
}
finally {
    if ($tunnelProc -and -not $tunnelProc.HasExited) {
        Write-Host "[tunnel] Stopping Cloudflare Quick Tunnel..." -ForegroundColor Yellow
        Stop-Process -Id $tunnelProc.Id -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
