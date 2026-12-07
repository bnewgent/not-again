@echo off
rem play.bat       normal game
rem play.bat 4     start on floor 4 (the boss), 5 is the woods
cd /d "%~dp0"
if "%~1"=="" (
  start "" "Godot_v4.7.2-stable_win64.exe" --path .
) else (
  start "" "Godot_v4.7.2-stable_win64.exe" --path . -- --start=%~1
)
