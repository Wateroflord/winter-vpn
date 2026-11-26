@echo off
rem Winter VPN: install the engine as a Windows service (needs administrator rights).
rem The installer runs it with one Windows "Yes/No" prompt:
rem   install - copy the engine to Program Files, (re)install and start the WinterVPN service
rem   remove  - stop and delete the service and the engine
setlocal
set "SRC=%~dp0engine"
set "DST=%ProgramFiles%\Winter VPN"
if /i "%~1"=="remove" goto remove

sc query WinterVPN >nul 2>&1
if errorlevel 1 goto copyfiles
sc stop WinterVPN >nul 2>&1
call :waitstop

:copyfiles
taskkill /f /im winter-vpn-service.exe >nul 2>&1
if not exist "%DST%" mkdir "%DST%"
set TRIES=0
:copyagain
copy /y "%SRC%\*" "%DST%\" >nul && goto copied
set /a TRIES+=1
if %TRIES% geq 10 exit /b 2
ping -n 2 127.0.0.1 >nul
goto copyagain
:copied
sc query WinterVPN >nul 2>&1
if errorlevel 1 "%DST%\winter-vpn-service.exe" install-system-daemon || exit /b 3
sc start WinterVPN >nul 2>&1
exit /b 0

:remove
sc query WinterVPN >nul 2>&1
if not errorlevel 1 "%DST%\winter-vpn-service.exe" uninstall-system-daemon
taskkill /f /im winter-vpn-service.exe >nul 2>&1
rmdir /s /q "%DST%" >nul 2>&1
exit /b 0

:waitstop
for /l %%i in (1,1,20) do (
  sc query WinterVPN | find "STOPPED" >nul && exit /b 0
  ping -n 2 127.0.0.1 >nul
)
exit /b 0
