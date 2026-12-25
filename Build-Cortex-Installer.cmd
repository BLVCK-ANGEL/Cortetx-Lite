@echo off
setlocal
cd /d "%~dp0"
if not defined LIBCLANG_PATH if exist "C:\Program Files\LLVM\bin\libclang.dll" set "LIBCLANG_PATH=C:\Program Files\LLVM\bin"
if not defined CORTEX_DIST_DIR set "CORTEX_DIST_DIR=%CD%\cortex-dist"
cargo run --locked --package xtask -- package --unsigned --allow-dirty
if errorlevel 1 (
    echo Setup build failed. See the first error above.
    pause
    exit /b 1
)
echo Local unsigned setup: "%CORTEX_DIST_DIR%\cortex-setup.exe"
pause
