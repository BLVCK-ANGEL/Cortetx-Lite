@echo off
setlocal
cd /d "%~dp0"
echo Cortex build - pinned GPUI dependency and release compilation
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Build-Cortex.ps1" %*
set "BUILD_EXIT=%ERRORLEVEL%"
echo.
if "%BUILD_EXIT%"=="0" (
    echo Operation finished successfully.
) else (
    echo Build or dependency setup failed. Check the error above.
)
pause
exit /b %BUILD_EXIT%
