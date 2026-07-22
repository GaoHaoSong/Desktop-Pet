@echo off
cd /d "%~dp0"

echo [1/3] Converting spritesheet.webp...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -Force
if errorlevel 1 goto :failed

echo [2/3] Validating the sprite atlas...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\validate-pet.ps1"
if errorlevel 1 goto :failed

echo [3/3] Building the configured EXE...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build-exe.ps1" -StopRunningPet -SkipValidation
if errorlevel 1 goto :failed

echo.
echo Done. The EXE was saved in the project root.
pause
exit /b 0

:failed
echo.
echo Build failed. Review the message above.
pause
exit /b 1
