@echo off
cd /d "%~dp0"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
  echo Nao encontrei o compilador do .NET Framework 4 neste Windows.> erros-compilacao.txt
  type erros-compilacao.txt
  exit /b 1
)
for %%I in ("%CSC%") do set "CSCDIR=%%~dpI"
set "WINMD=%WINDIR%\System32\WinMetadata"
set "BASE=/nologo /target:exe /out:ControlePS4.exe /win32manifest:app.manifest /reference:System.ServiceProcess.dll"
del erros-compilacao.txt >nul 2>&1

echo Criando ControlePS4.exe ... (tentativa 1 de 4)
"%CSC%" %BASE% /define:WINRT /reference:"%CSCDIR%System.Runtime.WindowsRuntime.dll" /reference:"%CSCDIR%System.Runtime.dll" /reference:"%CSCDIR%System.Threading.Tasks.dll" /reference:"%WINMD%\*.winmd" ControlePS4.cs > erro1.txt 2>&1
if not errorlevel 1 goto ok

echo (tentativa 2 de 4)
"%CSC%" %BASE% /define:WINRT /reference:"%CSCDIR%System.Runtime.WindowsRuntime.dll" /reference:"%CSCDIR%System.Runtime.dll" /reference:"%WINMD%\*.winmd" ControlePS4.cs > erro2.txt 2>&1
if not errorlevel 1 goto ok

echo (tentativa 3 de 4)
"%CSC%" %BASE% /define:WINRT /reference:"%CSCDIR%System.Runtime.WindowsRuntime.dll" /reference:"%WINMD%\*.winmd" ControlePS4.cs > erro3.txt 2>&1
if not errorlevel 1 goto ok

echo (tentativa 4 de 4 - versao simples)
"%CSC%" %BASE% ControlePS4.cs > erro4.txt 2>&1
if not errorlevel 1 goto ok

copy /b erro1.txt+erro2.txt+erro3.txt+erro4.txt erros-compilacao.txt >nul
echo.
echo ===== ERROS ENCONTRADOS =====
type erro4.txt
echo =============================
echo Os erros de todas as tentativas foram salvos em: %~dp0erros-compilacao.txt
del erro1.txt erro2.txt erro3.txt erro4.txt >nul 2>&1
exit /b 1

:ok
del erro1.txt erro2.txt erro3.txt erro4.txt >nul 2>&1
echo EXE criado com sucesso.
exit /b 0
