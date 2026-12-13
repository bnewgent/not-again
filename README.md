# NOT AGAIN
A first-person roguelike shooter. Six bullets: shoot them, then go pick them back up and load them by hand. Huff paint to heal, and the grimy basement turns into breathing neon. Huff too much and you black out.


## Run it

1. Get [Godot 4.7](https://godotengine.org/download) (standard build).
2. Put the Godot exe in this folder and run `play.bat`, or open `project.godot` in the editor and press F5.

Everything (levels, models, sound, music) is generated in code, except the spray can you huff: that's cut from [Spray Paint](https://youtu.be/N977TkSyfcM) by Everyday Cinematic Sounds (`tools/sounds/spray_loop.py`).

## Controls

| Key | Action |
|---|---|
| WASD / Space | move / jump |
| Left mouse | fire (with cylinder open: load one round) |
| R | swing the cylinder open / shut |
| Right mouse or Q | huff paint |
| F or middle mouse | nail bat (bat spores back at them) |
| E | go deeper (at the exit) |
| Esc | pause (rebind any control and invert the mouse in there; saved to `user://settings.cfg`) |
| F11 or Alt+Enter | fullscreen |

## Layout

- `scripts/` game code (GDScript): `main.gd` runs the game, `level.gd` builds floors, `player.gd`, `enemy.gd`, `npc.gd`, `sfx.gd` (procedural audio)
- `shaders/` the trip: `postfx` (screen effects), `neon_surface` (walls that go neon when high), enemies, cinema screen

Start on a later floor: `play.bat 4` goes straight to the boss, `play.bat 5` starts in the woods, `play.bat 6` in the jungle.

Dev room: `play.bat castle` drops you in the great hall of Rook & Rot's act one castle (`../rooknrot`) with rats, shrooms, bats, a raccoon and a deer. The castle is a static snapshot, `dev/castle.scn` (the one asset file), made by `tools/castle_export` (instructions at the top of `na_export.gd`). Test flag: `--castle`.

Test screenshot: `Godot_v4.7.2-stable_win64.exe --path . -- --shot=out.png --floor=2 --fumes=0.7`
