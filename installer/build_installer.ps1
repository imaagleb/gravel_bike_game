# Builds graveloop.exe (Godot), bridge.exe (PyInstaller) and graveloop-setup.exe (Inno Setup).
# Usage:
#   powershell -ExecutionPolicy Bypass -File installer\build_installer.ps1
#   powershell -ExecutionPolicy Bypass -File installer\build_installer.ps1 -SkipGame -SkipBridge
param(
    [string]$Godot = "",
    [switch]$SkipGame,
    [switch]$SkipBridge,
    [switch]$SkipSiteCopy
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$installerDir = Join-Path $root "installer"
$windowsDir = Join-Path $root "build\windows"
$templatePath = Join-Path $root "build\templates\windows_release_x86_64.exe"

function Find-FirstExisting([string[]]$paths) {
    foreach ($p in $paths) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}

New-Item -ItemType Directory -Force -Path $windowsDir | Out-Null

# 1. Game (Godot export)
if (-not $SkipGame) {
    if (-not $Godot) {
        $Godot = Find-FirstExisting @(
            $env:GODOT,
            (Join-Path $root "..\Godot_v4.7.2-stable_win64_console.exe"),
            (Join-Path $root "..\Godot_v4.7.2-stable_win64.exe"),
            (Get-Command godot -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
        )
    }
    if (-not $Godot) { throw "Godot not found. Pass -Godot <path to Godot console exe>." }
    if (-not (Test-Path $templatePath)) {
        throw "Export template missing: $templatePath. Extract templates/windows_release_x86_64.exe from the Godot 4.7.2 export templates .tpz into build\templates\."
    }

    Write-Host "==> Importing Godot resources..."
    & $Godot --headless --path (Join-Path $root "godot") --import | Out-Null

    Write-Host "==> Exporting Godot game..."
    & $Godot --headless --path (Join-Path $root "godot") --export-release "Windows Desktop" (Join-Path $windowsDir "graveloop.exe")
    if ($LASTEXITCODE -ne 0) { throw "Godot export failed ($LASTEXITCODE)" }
}

# 2. Bridge (PyInstaller)
if (-not $SkipBridge) {
    Write-Host "==> Building bridge.exe..."
    Push-Location $root
    try {
        python -m PyInstaller --noconfirm `
            --distpath (Join-Path $root "build\pyinstaller\dist") `
            --workpath (Join-Path $root "build\pyinstaller\work") `
            (Join-Path $root "bridge\bridge.spec")
        if ($LASTEXITCODE -ne 0) { throw "PyInstaller failed ($LASTEXITCODE)" }
    } finally { Pop-Location }
    Copy-Item (Join-Path $root "build\pyinstaller\dist\bridge.exe") (Join-Path $windowsDir "bridge.exe") -Force
}

if (-not (Test-Path (Join-Path $windowsDir "graveloop.exe"))) { throw "build\windows\graveloop.exe not found" }
if (-not (Test-Path (Join-Path $windowsDir "bridge.exe"))) { throw "build\windows\bridge.exe not found" }

# 3. Installer (Inno Setup)
$iscc = Find-FirstExisting @(
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe"),
    (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
    (Get-Command iscc -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
)
if (-not $iscc) { throw "Inno Setup 6 (ISCC.exe) not found. Install it: winget install JRSoftware.InnoSetup" }

Write-Host "==> Compiling installer..."
& $iscc (Join-Path $installerDir "graveloop.iss")
if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }

$setup = Join-Path $root "build\installer\graveloop-setup.exe"
if (-not (Test-Path $setup)) { throw "Installer was not created: $setup" }
Write-Host "==> Ready: $setup ($([math]::Round((Get-Item $setup).Length / 1MB, 1)) MB)"

# 4. Publish to the site folder
if (-not $SkipSiteCopy) {
    $downloads = Join-Path $root "site\downloads"
    New-Item -ItemType Directory -Force -Path $downloads | Out-Null
    Copy-Item $setup (Join-Path $downloads "graveloop-setup.exe") -Force
    Write-Host "==> Copied to site\downloads\graveloop-setup.exe"
}
