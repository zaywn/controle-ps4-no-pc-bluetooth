@echo off
cd /d "%~dp0"
if not exist "ControlePS4.exe" call "%~dp0Construir-EXE.bat"
if exist "ControlePS4.exe" (
  start "" "ControlePS4.exe"
  exit /b
)
echo.
echo Nao consegui criar o EXE (erros acima). Aperte uma tecla para usar a versao PowerShell.
pause >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ControlePS4.ps1"
pause
