@echo off
rem Winter VPN: install the engine as a Windows service (needs administrator rights).
rem The installer runs it with one Windows "Yes/No" prompt:
rem   install - copy the engine to Program Files, (re)install and start the WinterVPN service
rem   remove  - stop and delete the service and the engine
rem Log: vpn-setup.log next to this file.
setlocal
call :main %* > "%~dp0vpn-setup.log" 2>&1
exit /b %errorlevel%

:main
set "SRC=%~dp0engine"
rem The installer may start us as a 32-bit process: there %ProgramFiles% is "Program Files (x86)".
if defined ProgramW6432 (set "DST=%ProgramW6432%\Winter VPN") else (set "DST=%ProgramFiles%\Winter VPN")
echo %DATE% %TIME% %1 SRC=%SRC% DST=%DST%
if /i "%~1"=="remove" goto remove

sc query WinterVPN >nul 2>&1
if errorlevel 1 goto copyfiles
echo stopping service
sc stop WinterVPN
call :waitstop

:copyfiles
taskkill /f /im winter-vpn-service.exe >nul 2>&1
if not exist "%DST%" mkdir "%DST%"
set TRIES=0
:copyagain
copy /y "%SRC%\*" "%DST%\" && goto copied
set /a TRIES+=1
if %TRIES% geq 10 (
  echo copy failed
  exit /b 2
)
ping -n 2 127.0.0.1 >nul
goto copyagain
:copied
sc query WinterVPN >nul 2>&1
if not errorlevel 1 goto start
echo installing service
"%DST%\winter-vpn-service.exe" install-system-daemon
if errorlevel 1 (
  echo install-system-daemon failed
  exit /b 3
)
:start
sc start WinterVPN
echo done
exit /b 0

:remove
sc query WinterVPN >nul 2>&1
if not errorlevel 1 "%DST%\winter-vpn-service.exe" uninstall-system-daemon
taskkill /f /im winter-vpn-service.exe >nul 2>&1
rmdir /s /q "%DST%"
echo removed
exit /b 0

:waitstop
for /l %%i in (1,1,20) do (
  sc query WinterVPN | find "STOPPED" >nul && exit /b 0
  ping -n 2 127.0.0.1 >nul
)
exit /b 0
