@echo off
rem Builds the weapon attachment models (tools/blender/build_attachments.py)
rem into assets\models\attachments\attachments.glb, then imports them.
setlocal
cd /d "%~dp0..\.."
set "GODOT=C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
set "BLENDER=C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
"%BLENDER%" -b --factory-startup --python tools\blender\build_attachments.py || goto :fail
"%GODOT%" --headless --path . --import
echo Attachments built.
endlocal
exit /b 0
:fail
echo Attachments build FAILED.
endlocal
exit /b 1
