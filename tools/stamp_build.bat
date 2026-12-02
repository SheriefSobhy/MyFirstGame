@echo off
rem Writes build_info.gd: LABEL = "<yyyy-mm-dd> <short commit>[*]" (* = uncommitted changes).
rem Called by build_all.bat and publish.bat before exporting.
setlocal
cd /d "%~dp0.."
for /f %%h in ('git rev-parse --short HEAD') do set "HASH=%%h"
for /f %%d in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd"') do set "DAY=%%d"
set "DIRTY="
git diff --quiet HEAD -- . ":(exclude)build_info.gd" || set "DIRTY=*"
(
echo extends RefCounted
echo ## The build label on the main menu ^(date + short commit^). The build scripts
echo ## ^(build_all.bat, publish.bat via tools/stamp_build.bat^) rewrite LABEL just
echo ## before exporting; "dev" = run from the editor / a test.
echo.
echo const LABEL := "%DAY% %HASH%%DIRTY%"
) > build_info.gd
echo Build label: %DAY% %HASH%%DIRTY%
