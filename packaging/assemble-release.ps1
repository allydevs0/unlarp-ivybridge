param(
    [string]$OutDir = "dist\Larp",
    [string]$ZipPath = "dist\unlarp-ivybridge-windows-nvidia.zip"
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

$exe = "target\release\unlarp-ivybridge.exe"
if (-not (Test-Path $exe)) {
    throw "Release binary not found at $exe. Run: cargo build --release -p unlarp-ivybridge"
}

if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force "$OutDir\bin\D3D12", "$OutDir\bin\dlss", "$OutDir\bin\fsr" | Out-Null

Copy-Item $exe "$OutDir\bin\unlarp-ivybridge.exe"
if (Test-Path "target\shader-replace") {
    Copy-Item -Recurse "target\shader-replace" "$OutDir\bin\shader-replace"
}
if (Test-Path "docs\controls.example.ini") {
    Copy-Item "docs\controls.example.ini" "$OutDir\controls.example.ini"
}

# Bundle VC++ runtime DLLs from the Windows host/runner when present
foreach ($dll in @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")) {
    $sysDll = Join-Path $env:SystemRoot "System32\$dll"
    if (Test-Path $sysDll) {
        Copy-Item $sysDll "$OutDir\bin\$dll"
    }
}

@'
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\configure.ps1"
pause
'@ | Set-Content "$OutDir\configure.cmd" -Encoding ASCII

@'
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" -SeriesS %*
pause
'@ | Set-Content "$OutDir\series-s.cmd" -Encoding ASCII

@'
@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" %*
pause
'@ | Set-Content "$OutDir\series-x.cmd" -Encoding ASCII

@'
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $PSScriptRoot
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
$dlg.Description = 'Select your game folder (the folder containing game_scarlett_master.exe)'
if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Host 'Cancelled.'
    exit 1
}
$title = Join-Path $dlg.SelectedPath 'game_scarlett_master.exe'
if (-not (Test-Path $title)) {
    throw "game_scarlett_master.exe not found in $($dlg.SelectedPath)"
}
$dlg.SelectedPath | Set-Content (Join-Path $here 'game-dir.txt') -Encoding UTF8
Write-Host "Saved game-dir.txt -> $($dlg.SelectedPath)"
'@ | Set-Content "$OutDir\bin\configure.ps1" -Encoding UTF8

@'
param([switch]$Intro, [switch]$SeriesS)
$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
$here = Split-Path -Parent $bin

$gameFile = Join-Path $here 'game-dir.txt'
if (-not (Test-Path $gameFile)) { throw 'no game-dir.txt: run configure.cmd first' }
$gameDir = (Get-Content $gameFile -TotalCount 1).Trim()
$title = Join-Path $gameDir 'game_scarlett_master.exe'
if (-not (Test-Path $title)) { throw "no game at ${title}: run configure.cmd again" }

$ini = Join-Path $here 'options.ini'
$opt = @{ frame_rate = '60'; stream_budget = '3000'; card_budget = 'default' }
if (Test-Path $ini) {
    foreach ($line in Get-Content $ini) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t) { continue }
        $k, $v = $t -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $v -or -not $opt.ContainsKey($k)) { throw "${ini}: not an option: $line" }
        $opt[$k] = $v
    }
}
if ($opt['frame_rate'] -notin '30', '40', '60') {
    throw "${ini}: frame_rate is 30, 40 or 60, not $($opt['frame_rate'])"
}
if ($opt['stream_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') {
    throw "${ini}: stream_budget is default or a number of MB (as 1500), not $($opt['stream_budget'])"
}
if ($opt['card_budget'] -notmatch '^(default|[1-9][0-9]{0,6})$') {
    throw "${ini}: card_budget is default or a number of MB (as 4600), not $($opt['card_budget'])"
}

Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
$env:LARP_CACHE_DIR = Join-Path $here 'cache'
$env:LARP_DATA_DIR = Join-Path $here 'data'
$env:LARP_FRAME_RATE = $opt['frame_rate']
$env:LARP_DLSS_PATH = Join-Path $bin 'dlss'
$env:LARP_FSR_PATH = Join-Path $bin 'fsr'
$env:LARP_SHADER_REPLACE = Join-Path $bin 'shader-replace'
$env:LARP_DS_TRIGGERS = '1'
$env:LARP_PROMPTS = 'auto'
$env:LARP_TRAINER = '1'
$env:LARP_ON_DEMAND_PIPELINES = '1'
$env:LARP_PIPELINE_WAIT_MS = '8'
$env:LARP_PIPELINE_ASYNC_GRAPHICS = '1'
$env:LARP_KEEP_DRAWN_PIPELINES = '0'
$env:LARP_PRELOAD_THREADS = '4'
$env:LARP_DSTORAGE_WORKERS = '4'

$logs = Join-Path $here 'logs'
New-Item -ItemType Directory -Force $env:LARP_CACHE_DIR, $env:LARP_DATA_DIR, $logs | Out-Null
$log = Join-Path $logs 'play.log'
Set-Location $here
$args_ = @('run', "`"$title`"", '--execute')
if ($SeriesS) { $args_ += @('--console', 'series-s') }
if ($opt['stream_budget'] -ne 'default') { $args_ += @('--stream-budget', $opt['stream_budget']) }
if ($opt['card_budget'] -ne 'default') { $args_ += @('--card-budget', $opt['card_budget']) }
$args_ += '--'
if (-not $Intro) { $args_ += '-skipToIIS' }
Write-Host "game: $title, as an Xbox Series $(if ($SeriesS) { 'S' } else { 'X' })"
Write-Host "options.ini: $($opt['frame_rate']) frames a second, stream budget $($opt['stream_budget']), card budget $($opt['card_budget'])"
Write-Host "log:  $log"
$p = Start-Process -FilePath (Join-Path $bin 'unlarp-ivybridge.exe') -ArgumentList $args_ -NoNewWindow -PassThru `
    -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$null = $p.Handle
$p.WaitForExit()
Get-Content "$log.err" | Add-Content $log
Remove-Item -LiteralPath "$log.err"
Write-Host "exit $($p.ExitCode)"
exit $p.ExitCode
'@ | Set-Content "$OutDir\bin\launch.ps1" -Encoding UTF8

@'
; What series-x.cmd and series-s.cmd start the game with: read at each launch.
frame_rate = 60
stream_budget = 3000
card_budget = default
'@ | Set-Content "$OutDir\options.ini" -Encoding ASCII

@'
@echo off
setlocal
set "PKG_DIR=%~dp0"
if "%PKG_DIR:~-1%"=="\" set "PKG_DIR=%PKG_DIR:~0,-1%"
set "BUILD_EXE=%PKG_DIR%\bin\unlarp-ivybridge.exe"
set "GAME_DIR_FILE=%PKG_DIR%\game-dir.txt"

if not exist "%BUILD_EXE%" (
    echo [ERRO] Nao encontrado: %BUILD_EXE%
    pause
    exit /b 1
)
if not exist "%GAME_DIR_FILE%" (
    echo [ERRO] game-dir.txt nao encontrado. Execute configure.cmd primeiro!
    pause
    exit /b 1
)
set /p GAME_DIR=<"%GAME_DIR_FILE%"
set "GAME_EXE=%GAME_DIR%\game_scarlett_master.exe"
if not exist "%GAME_EXE%" (
    echo [ERRO] Nao encontrado: %GAME_EXE%. Execute configure.cmd novamente!
    pause
    exit /b 1
)

set "LARP_CACHE_DIR=%PKG_DIR%\cache"
set "LARP_DATA_DIR=%PKG_DIR%\data"
set "LARP_FRAME_RATE=60"
set "LARP_DLSS_PATH=%PKG_DIR%\bin\dlss"
set "LARP_FSR_PATH=%PKG_DIR%\bin\fsr"
set "LARP_SHADER_REPLACE=%PKG_DIR%\bin\shader-replace"
set "LARP_DS_TRIGGERS=1"
set "LARP_PROMPTS=auto"
set "LARP_TRAINER=1"
set "LARP_LOG=info"
set "LARP_RESOLUTION=720p"
set "LARP_UPSCALER=fsr"
set "LARP_FRAME_GENERATION=off"
set "LARP_TEXTURE_DETAIL=2 levels down"
set "LARP_PIPELINE_HOLD_PRIORITY=normal"
set "LARP_ON_DEMAND_PIPELINES=1"
set "LARP_PIPELINE_WAIT_MS=8"
set "LARP_PIPELINE_ASYNC_GRAPHICS=1"
set "LARP_KEEP_DRAWN_PIPELINES=0"
set "LARP_PRELOAD_THREADS=4"
set "LARP_SUBRENDER_WORKERS=5"
set "LARP_DSTORAGE_WORKERS=4"

cd /d "%PKG_DIR%"
echo Executando unlarp-ivybridge (perfil GTX 1660 SUPER / Series S + 720p): %BUILD_EXE%
"%BUILD_EXE%" run "%GAME_EXE%" --execute --console series-s --stream-budget 3000 --card-budget 4600 -- -skipToIIS
echo.
echo Saiu com codigo %ERRORLEVEL%
pause
'@ | Set-Content "$OutDir\run-play.bat" -Encoding ASCII

@'
@echo off
setlocal
set "PKG_DIR=%~dp0"
if "%PKG_DIR:~-1%"=="\" set "PKG_DIR=%PKG_DIR:~0,-1%"
set "BUILD_EXE=%PKG_DIR%\bin\unlarp-ivybridge.exe"
set "GAME_DIR_FILE=%PKG_DIR%\game-dir.txt"

if not exist "%BUILD_EXE%" (
    echo [ERRO] Nao encontrado: %BUILD_EXE%
    pause
    exit /b 1
)
if not exist "%GAME_DIR_FILE%" (
    echo [ERRO] game-dir.txt nao encontrado. Execute configure.cmd primeiro!
    pause
    exit /b 1
)
set /p GAME_DIR=<"%GAME_DIR_FILE%"
set "GAME_EXE=%GAME_DIR%\game_scarlett_master.exe"
if not exist "%GAME_EXE%" (
    echo [ERRO] Nao encontrado: %GAME_EXE%. Execute configure.cmd novamente!
    pause
    exit /b 1
)

set "LARP_CACHE_DIR=%PKG_DIR%\cache"
set "LARP_DATA_DIR=%PKG_DIR%\data"
set "LARP_FRAME_RATE=60"
set "LARP_DLSS_PATH=%PKG_DIR%\bin\dlss"
set "LARP_FSR_PATH=%PKG_DIR%\bin\fsr"
set "LARP_SHADER_REPLACE=%PKG_DIR%\bin\shader-replace"
set "LARP_DS_TRIGGERS=1"
set "LARP_PROMPTS=auto"
set "LARP_TRAINER=1"
set "LARP_LOG=info,larp_loader=debug,larp_hle=debug,larp_gpu=debug"
set "LARP_STACKS=5,15"
set "LARP_RESOLUTION=720p"
set "LARP_PIPELINE_HOLD_PRIORITY=normal"
set "LARP_ON_DEMAND_PIPELINES=1"
set "LARP_PIPELINE_WAIT_MS=8"
set "LARP_PIPELINE_ASYNC_GRAPHICS=1"
set "LARP_KEEP_DRAWN_PIPELINES=0"

cd /d "%PKG_DIR%"
echo Executando unlarp-ivybridge (modo diagnostico): %BUILD_EXE%
"%BUILD_EXE%" run "%GAME_EXE%" --execute --console series-s --stream-budget 3000 --card-budget 4600 -- -skipToIIS
echo.
echo Saiu com codigo %ERRORLEVEL%
pause
'@ | Set-Content "$OutDir\run-diag.bat" -Encoding ASCII

@'
@echo off
setlocal
set "PKG_DIR=%~dp0"
if "%PKG_DIR:~-1%"=="\" set "PKG_DIR=%PKG_DIR:~0,-1%"
set "BUILD_EXE=%PKG_DIR%\bin\unlarp-ivybridge.exe"
set "GAME_DIR_FILE=%PKG_DIR%\game-dir.txt"

if not exist "%BUILD_EXE%" (
    echo [ERRO] Nao encontrado: %BUILD_EXE%
    pause
    exit /b 1
)
if not exist "%GAME_DIR_FILE%" (
    echo [ERRO] game-dir.txt nao encontrado. Execute configure.cmd primeiro!
    pause
    exit /b 1
)
set /p GAME_DIR=<"%GAME_DIR_FILE%"
set "GAME_EXE=%GAME_DIR%\game_scarlett_master.exe"
if not exist "%GAME_EXE%" (
    echo [ERRO] Nao encontrado: %GAME_EXE%. Execute configure.cmd novamente!
    pause
    exit /b 1
)

set "LARP_CACHE_DIR=%PKG_DIR%\cache"
set "LARP_DATA_DIR=%PKG_DIR%\data"
set "LARP_DLSS_PATH=%PKG_DIR%\bin\dlss"
set "LARP_FSR_PATH=%PKG_DIR%\bin\fsr"
set "LARP_SHADER_REPLACE=%PKG_DIR%\bin\shader-replace"
set "LARP_PRELOAD=1"
set "LARP_PRELOAD_THREADS=4"
set "LARP_PIPELINE_HOLD_PRIORITY=normal"
set "LARP_LOG=info"

cd /d "%PKG_DIR%"
echo Pre-compilando pipelines para cache em disco (LARP_PRELOAD=1)...
"%BUILD_EXE%" run "%GAME_EXE%" --execute --console series-s --stream-budget 3000 -- -skipToIIS
echo.
echo Saiu com codigo %ERRORLEVEL%
pause
'@ | Set-Content "$OutDir\preload-pipelines.bat" -Encoding ASCII

@'
unlarp-ivybridge (Windows NVIDIA / Ivy Bridge Build) - GPL-3.0-or-later
========================================================================

Built for CPUs without AVX2/FMA/BMI1/BMI2/LZCNT/MOVBE (Intel Ivy Bridge /
Sandy Bridge and older x86_64 processors).

HOW TO RUN (Windows)
--------------------
1. Extract this ZIP anywhere. You get a "Larp" folder.
2. Run  configure.cmd  once and point it at your game folder
   (the one with game_scarlett_master.exe). It writes game-dir.txt.
3. Run  run-play.bat  (tuned for GTX 1660 SUPER / Series S + 720p + FSR)
   or  series-s.cmd  /  series-x.cmd.

GitHub: https://github.com/allydevs0/unlarp-ivybridge
'@ | Set-Content "$OutDir\README.txt" -Encoding ASCII

$sha = (Get-FileHash "$OutDir\bin\unlarp-ivybridge.exe" -Algorithm SHA256).Hash
$rev = (git rev-parse --short HEAD).Trim()
"unlarp-ivybridge [Windows NVIDIA / Ivy Bridge] - main $rev - bin\unlarp-ivybridge.exe SHA-256 $sha" | Set-Content "$OutDir\BUILD.txt" -Encoding ASCII

$zipParent = Split-Path -Parent $ZipPath
if ($zipParent) { New-Item -ItemType Directory -Force $zipParent | Out-Null }
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
Compress-Archive -Path $OutDir -DestinationPath $ZipPath
Write-Host "Assembled $OutDir and zipped $ZipPath"
