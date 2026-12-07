@echo off
setlocal

rem ============================================================
rem  DeepSeek Harness (dsh) offline installer - Windows x64
rem
rem  Usage: unpack the archive, then run this script inside it
rem         (double-click install.cmd, or run it from cmd).
rem
rem  This script does NOT touch the network. It only:
rem    1) checks Node.js version and platform
rem    2) checks the entry file exists
rem    3) generates the dsh.cmd launcher
rem
rem  NOTE: kept ASCII-only, and free of parentheses / carets inside
rem  echo text, on purpose. cmd.exe parses .cmd files using the OEM
rem  codepage (936/GBK here), so non-ASCII text gets mangled and
rem  breaks parsing; bare parens inside an if-block do too.
rem  See dsh-offline-deploy-windows.md for the Chinese notes.
rem ============================================================

set "HERE=%~dp0"
if "%HERE:~-1%"=="\" set "HERE=%HERE:~0,-1%"
set "ENTRY=%HERE%\node_modules\@deepseek-ai\dsh\lib\bin.js"
set "LAUNCHER=%HERE%\dsh.cmd"

echo.
echo   DeepSeek Harness - offline install - Windows x64
echo   ================================================
echo.

rem ---- 1. check node ----
where node >nul 2>nul
if errorlevel 1 (
  echo   ERROR: node not found.
  echo          Install Node.js 24.22.3+ or 26.13.1+ first: https://nodejs.org/
  echo.
  pause
  exit /b 1
)

for /f "delims=" %%v in ('node -p "process.versions.node"') do set "NODE_VER=%%v"
node -e "const [a,b,c]=process.versions.node.split('.').map(Number);process.exit((a===24&&(b>22||(b===22&&c>=3)))||(a===26&&(b>13||(b===13&&c>=1)))||a>26?0:1)"
if errorlevel 1 (
  echo   ERROR: Node.js %NODE_VER% is too old.
  echo          dsh needs 24.22.3+ or 26.13.1+.
  echo.
  pause
  exit /b 1
)
echo   [1/3] Node.js %NODE_VER%  OK

rem ---- 2. check platform ----
for /f "delims=" %%p in ('node -p "process.platform + '-' + process.arch"') do set "PLAT=%%p"
if "%PLAT%"=="win32-x64" (
  echo   [2/3] platform %PLAT%  OK
) else (
  echo   [2/3] platform %PLAT%  WARNING
  echo         this build targets win32-x64; native modules may fail
)

rem ---- 3. check entry ----
if not exist "%ENTRY%" (
  echo   [3/3] entry file MISSING
  echo.
  echo   ERROR: not found: %ENTRY%
  echo          run this script from inside the unpacked directory
  echo.
  pause
  exit /b 1
)
echo   [3/3] entry file present

rem ---- 4. generate launcher; %%~dp0 makes the folder movable ----
> "%LAUNCHER%" echo @echo off
>>"%LAUNCHER%" echo node "%%~dp0node_modules\@deepseek-ai\dsh\lib\bin.js" %%*
echo   launcher written: %LAUNCHER%

echo.
echo   Done. Next steps:
echo.
echo     dsh.cmd --version        print version
echo     dsh.cmd web              start Web UI on http://127.0.0.1:3080
echo.
echo   To run dsh from any directory, add this folder to user PATH:
echo     setx PATH "%%PATH%%;%HERE%"
echo   setx writes a user-level env var; open a new terminal to use it.
echo.
echo   Model API settings - optional, can also go into
echo   %%USERPROFILE%%\.dsh\.env :
echo.
echo     set DEEPSEEK_API_KEY=sk-xxxx
echo     set DEEPSEEK_BASE_URL=https://your-gateway/v1
echo     set HTTPS_PROXY=http://your-proxy:8080
echo.
pause
