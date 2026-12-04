# NOT AGAIN

Charlie wakes up in a strange place. He fell asleep down here sniffin' paint with the ghost of his homie. A synthwave rat walks up and hands him a gun.

A first-person roguelike shooter. Six heavy bullets: shoot them, then go pick them back up and load them by hand. Huff paint to heal, and the grimy basement turns into breathing neon. Huff too much and you black out.

Floors go basement, laundry room, a cinema where the laundry room used to be, then the root cellar, where something big lives. Kill it and it all repeats, harder.

## Run it

1. Get [Godot 4.7](https://godotengine.org/download) (standard build).
2. Put the Godot exe in this folder and run `play.bat`, or open `project.godot` in the editor and press F5.

Everything (levels, models, sound, music) is generated in code. There are no asset files.

## Controls

| Key | Action |
|---|---|
| WASD / Space | move / jump |
| Left mouse | fire (with cylinder open: load one round) |
| R | swing the cylinder open / shut |
| Right mouse or Q | huff paint |
| F or middle mouse | nail bat (bat spores back at them) |
| E | go deeper (at the exit) |
| Esc | pause |
| F11 or Alt+Enter | fullscreen |

## Layout

- `scripts/` game code (GDScript): `main.gd` runs the game, `level.gd` builds floors, `player.gd`, `enemy.gd`, `npc.gd`, `sfx.gd` (procedural audio)
- `shaders/` the trip: `postfx` (screen effects), `neon_surface` (walls that go neon when high), enemies, cinema screen

Start on a later floor: `play.bat 4` goes straight to the boss.

Test screenshot: `Godot_v4.7.2-stable_win64.exe --path . -- --shot=out.png --floor=2 --fumes=0.7`
