@echo off
setlocal
set "ARGS="
:parse
if "%~1"=="" goto run
if /I "%~1"=="--build" (set "ARGS=%ARGS% -Build" & shift & goto parse)
if /I "%~1"=="--dev" (set "ARGS=%ARGS% -Dev" & shift & goto parse)
if /I "%~1"=="--no-browser" (set "ARGS=%ARGS% -NoBrowser" & shift & goto parse)
set "ARGS=%ARGS% %~1"
shift
goto parse

:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start.ps1" %ARGS%
endlocal
