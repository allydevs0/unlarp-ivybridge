@echo off
setlocal
set "LARP_PKG=C:\Users\denise\Downloads\larp-v1.1.12-windows-nvidia-UPDATE\Larp"
set "BUILD_EXE=%~dp0target\release\unlarp-ivybridge.exe"
set "GAME_EXE=E:\Games\GTA6.Xbox.v1.0.2.1\game_scarlett_master.exe"

if not exist "%BUILD_EXE%" (
    echo [ERRO] Nao encontrado: %BUILD_EXE%
    pause
    exit /b 1
)

set "LARP_CACHE_DIR=%LARP_PKG%\cache"
set "LARP_DATA_DIR=%LARP_PKG%\data"
set "LARP_FRAME_RATE=60"
set "LARP_DLSS_PATH=%LARP_PKG%\bin\dlss"
set "LARP_FSR_PATH=%LARP_PKG%\bin\fsr"
set "LARP_SHADER_REPLACE=%~dp0target\shader-replace"
set "LARP_DS_TRIGGERS=1"
set "LARP_PROMPTS=auto"
set "LARP_TRAINER=1"
set "LARP_LOG=info"
set "LARP_RESOLUTION=720p"
set "LARP_UPSCALER=fsr"
set "LARP_UPSCALER_SCALE=balanced"
set "LARP_FRAME_GENERATION=off"
set "LARP_TEXTURE_DETAIL=2 levels down"
set "LARP_PIPELINE_HOLD_PRIORITY=normal"
set "LARP_ON_DEMAND_PIPELINES=1"
set "LARP_PIPELINE_WAIT_MS=8"
set "LARP_PIPELINE_ASYNC_GRAPHICS=1"
set "LARP_KEEP_DRAWN_PIPELINES=0"
set "LARP_PRELOAD_THREADS=2"
set "LARP_SUBRENDER_WORKERS=4"
set "LARP_DSTORAGE_WORKERS=2"

cd /d "%~dp0"
echo Executando unlarp-ivybridge (perfil GTX 1660 SUPER + i5-3570K): %BUILD_EXE%
"%BUILD_EXE%" run "%GAME_EXE%" --execute --console series-s --stream-budget 1500 --card-budget 4600 -- -skipToIIS
echo.
echo Saiu com codigo %ERRORLEVEL%
pause
