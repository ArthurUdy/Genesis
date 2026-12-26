@echo off
setlocal
set PYTHONUTF8=1
if exist "%LocalAppData%\Programs\Python\Launcher\py.exe" (
  "%LocalAppData%\Programs\Python\Launcher\py.exe" -3 "%~dp0world.py" %*
) else (
  python "%~dp0world.py" %*
)
exit /b %errorlevel%
