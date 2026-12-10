@echo off
rem Open the 3D physics sandbox (Godot 4.5.1 in %USERPROFILE%\Godot\4.5.1)
start "" "%USERPROFILE%\Godot\4.5.1\Godot_v4.5.1-stable_win64.exe" --path "%~dp0." res://view/arena3d/sandbox_3d.tscn
