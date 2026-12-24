@echo off
setlocal EnableExtensions
set "PROJECT_ROOT=%~dp0"
set "NODE_HOME=%PROJECT_ROOT%.tools\node22\node-v22.24.0-win-x64"

if not exist "%NODE_HOME%\node.exe" goto missing_node
if not exist "%NODE_HOME%\npm.cmd" goto missing_node
set "PATH=%NODE_HOME%;%PATH%"
set "npm_config_cache=%PROJECT_ROOT%.tools\npm-cache"
cd /d "%PROJECT_ROOT%"

rem Create safe local defaults only when no .env exists. Existing config and keys are preserved.
if not exist "%PROJECT_ROOT%.env" (
  (
    echo PORT=3001
    echo HOST=127.0.0.1
    echo REQUEST_ANALYTICS_RETENTION_DAYS=90
    echo REQUEST_ANALYTICS_MAX_ROWS=100000
  ) > "%PROJECT_ROOT%.env"
)

rem Restore dependencies only if the project has not been installed yet.
if not exist "%PROJECT_ROOT%node_modules\better-sqlite3\package.json" (
  echo Installing project dependencies. This may take a few minutes on first run...
  call npm.cmd ci
  if errorlevel 1 goto dependency_error
)

rem Rebuild the native SQLite module only if it cannot load under the bundled Node 22 runtime.
node.exe -e "require('better-sqlite3')" >nul 2>&1
if errorlevel 1 (
  echo Preparing the SQLite driver for the bundled Node.js runtime...
  call npm.cmd rebuild better-sqlite3
  if errorlevel 1 goto dependency_error
  node.exe -e "require('better-sqlite3')" >nul 2>&1
  if errorlevel 1 goto dependency_error
)

echo FreeLLMAPI uses project-local Node.js:
node.exe --version
echo.

rem If both services are already healthy, just open the chat page.
powershell.exe -NoProfile -Command "$ProgressPreference='SilentlyContinue'; try { $ui=Invoke-WebRequest -Uri 'http://127.0.0.1:5173/' -UseBasicParsing -TimeoutSec 2; $api=Invoke-WebRequest -Uri 'http://127.0.0.1:3001/api/auth/status' -UseBasicParsing -TimeoutSec 2; if ($ui.StatusCode -eq 200 -and $api.StatusCode -eq 200) { Start-Process 'http://localhost:5173/playground'; exit 0 } } catch {}; exit 1"
if not errorlevel 1 goto done

rem Avoid starting a duplicate server if either expected port is already occupied.
powershell.exe -NoProfile -Command "$p=@(Get-NetTCPConnection -State Listen -LocalPort 3001,5173 -ErrorAction SilentlyContinue); if ($p.Count -gt 0) { exit 0 }; exit 1"
if not errorlevel 1 goto ports_busy

echo Starting FreeLLMAPI. Keep the service window open while using the chatbot.
start "FreeLLMAPI services" /D "%PROJECT_ROOT%" cmd.exe /k "set PATH=%NODE_HOME%;%PATH% && set npm_config_cache=%npm_config_cache% && npm.cmd run dev"

echo Waiting for the dashboard and API to become ready...
powershell.exe -NoProfile -Command "$ProgressPreference='SilentlyContinue'; for ($i=0; $i -lt 120; $i++) { try { $ui=Invoke-WebRequest -Uri 'http://127.0.0.1:5173/' -UseBasicParsing -TimeoutSec 2; $api=Invoke-WebRequest -Uri 'http://127.0.0.1:3001/api/auth/status' -UseBasicParsing -TimeoutSec 2; if ($ui.StatusCode -eq 200 -and $api.StatusCode -eq 200) { Start-Process 'http://localhost:5173/playground'; exit 0 } } catch {}; Start-Sleep -Seconds 1 }; exit 1"
if errorlevel 1 goto not_ready
echo Chatbot opened in your default browser.
goto done

:missing_node
echo Project-local Node.js 22 runtime is missing from:
echo %NODE_HOME%
echo The app setup files cannot start without that runtime.
pause
goto done

:dependency_error
echo Dependency setup failed. Check the message above and your network connection, then run this file again.
pause
goto done

:ports_busy
echo One FreeLLMAPI port is already in use, but both services did not pass the ready check.
echo Close the existing FreeLLMAPI service window, then run this file again.
pause
goto done

:not_ready
echo The dashboard did not become ready within 120 seconds.
echo Check the FreeLLMAPI services window for the startup error, then run this file again.
pause

:done
endlocal
