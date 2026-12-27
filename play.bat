@echo off
rem play.bat       normal game
rem play.bat 4     start on floor 4 (the boss), 5 is the woods
rem play.bat woods    the woods, over and over (a new one each time you go deeper)
rem play.bat elephant the war elephant boss (being tried out, not in the normal run)
rem play.bat jungle   same for the jungle (floor 6)
rem play.bat watch [rat]   watch one enemy (Tab cycles to the next) go at a dummy of you (rat shroom bat raccoon deer marmoset cat roach elephant)
cd /d "%~dp0"
if "%~1"=="watch" (
  start "" "Godot_v4.7.2-stable_win64.exe" --path . -- --watch=%~2
) else if "%~1"=="visuals" (
  start "" "Godot_v4.7.2-stable_win64.exe" --path . -- --visuals
) else if "%~1"=="" (
  start "" "Godot_v4.7.2-stable_win64.exe" --path .
) else (
  start "" "Godot_v4.7.2-stable_win64.exe" --path . -- --start=%~1
)
