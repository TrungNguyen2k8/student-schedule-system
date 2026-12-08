param(
    [string]$BindHost = "0.0.0.0",
    [int]$Port = 8000
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$VenvDir = Join-Path $ScriptDir ".venv"
$VenvActivate = Join-Path $VenvDir "Scripts\Activate.ps1"
$VenvPython = Join-Path $VenvDir "Scripts\python.exe"
$RequirementsFile = Join-Path $ScriptDir "requirements.txt"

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

    # Collect local LAN IPv4 addresses so the user knows what URL to enter in the Android app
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

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " Student Schedule System Backend Server" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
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
    Pop-Location
}
