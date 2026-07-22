@echo off
cd /d "%~dp0"
set "PET_ROOT=%~dp0"
if exist "%~dp0dist\active-exe-name.txt" (
    powershell.exe -NoProfile -WindowStyle Hidden -Command "$name=(Get-Content -LiteralPath (Join-Path $env:PET_ROOT 'dist\active-exe-name.txt') -Raw -Encoding UTF8).Trim(); $exe=Join-Path $env:PET_ROOT $name; if(Test-Path -LiteralPath $exe){Start-Process -FilePath $exe; exit 0}; exit 1"
    if not errorlevel 1 exit /b 0
)
wscript.exe "%~dp0dist\start-pet.vbs"
