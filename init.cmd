@echo off
setlocal
set PYTHONUTF8=1
if exist "%LocalAppData%\Programs\Python\Launcher\py.exe" (
  "%LocalAppData%\Programs\Python\Launcher\py.exe" -3 "%~dp0setup_local.py" %*
) else (
  python "%~dp0setup_local.py" %*
)
exit /b %errorlevel%
