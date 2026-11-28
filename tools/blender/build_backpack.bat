@echo off
rem Builds the third-person player's backpack (git-ignored source, never committed):
rem   0. extract art_source\backpack\BagFree.rar to art_source\backpack\extracted
rem      (Windows: tar -xf BagFree.rar -C extracted)
rem   1. Blender: -> assets\models\gear\backpack_high/med/low.glb
rem   2. Godot imports them and sets their import options (gun_imports.gd:
rem      no auto LODs, VRAM textures), and imports again.
setlocal
cd /d "%~dp0..\.."
set "GODOT=C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
set "BLENDER=C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
if not exist art_source\backpack\extracted\bagFree.fbx (
  mkdir art_source\backpack\extracted
  tar -xf art_source\backpack\BagFree.rar -C art_source\backpack\extracted || goto :fail
)
"%BLENDER%" -b --factory-startup --python tools\blender\build_backpack.py || goto :fail
"%GODOT%" --headless --path . --import
"%GODOT%" --headless --path . --script res://tools/gun_imports.gd || goto :fail
"%GODOT%" --headless --path . --import
echo Backpack built.
endlocal
exit /b 0
:fail
echo Backpack build FAILED.
endlocal
exit /b 1
