@echo off
rem play.bat       normal game
rem play.bat 4     start on floor 4 (the boss), 5 is the woods
rem play.bat woods    the woods, over and over (a new one each time you go deeper)
rem play.bat jungle   same for the jungle (floor 6)
rem play.bat castle   dev room: Rook & Rot's castle with our enemies in it
cd /d "%~dp0"
if "%~1"=="" (
  start "" "Godot_v4.7.2-stable_win64.exe" --path .
) else (
  start "" "Godot_v4.7.2-stable_win64.exe" --path . -- --start=%~1
)
