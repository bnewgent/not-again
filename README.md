# PAINT HUFFING SIMULATOR
A first-person roguelike shooter. Six bullets: shoot them, then go pick them back up and load them by hand. Huff paint to heal, and the grimy basement turns into breathing neon. Huff too much and you black out.


## Run it

1. Get [Godot 4.7](https://godotengine.org/download) (standard build).
2. Put the Godot exe in this folder and run `play.bat`, or open `project.godot` in the editor and press F5.

Everything (levels, models, sound, music) is generated in code, except the menu font (Anton, `fonts/`) and a few sounds: the spray can you huff is cut from [Spray Paint](https://youtu.be/N977TkSyfcM) by Everyday Cinematic Sounds (`tools/sounds/spray_loop.py`), the revolver's reload from [Revolver Reload Sound Effects](https://youtu.be/l1Yn07MHcs0) by GordonFreeman (`tools/sounds/reload_cuts.py`), and the bear trap from [Big Bear Trap Snaps Shut Take 6](https://youtu.be/V8yo6CFHP3s), The Hollywood Edge Sound Effects Library (`tools/sounds/trap_cut.py`).

## Controls

| Key | Action |
|---|---|
| WASD / Space | move / jump |
| Left mouse | fire (with cylinder open: load one round) |
| R | swing the cylinder open / shut |
| Right mouse or Q | huff paint |
| F or middle mouse | nail bat (bat spores back at them) |
| E | pick up the gun / go deeper (at the exit) |
| Esc | pause: settings (mouse speed, field of view, volume, fullscreen) and controls (rebind anything), also on the title screen; saved to `user://settings.cfg` |
| F11 or Alt+Enter | fullscreen |

## Layout

- `scripts/` game code (GDScript): `main.gd` runs the game, `level.gd` builds floors, `player.gd`, `enemy.gd`, `npc.gd`, `sfx.gd` (procedural audio)
- `shaders/` the trip: `postfx` (screen effects), `neon_surface` (walls that go neon when high), enemies, cinema screen

Start on a later floor: `play.bat 4` goes straight to the boss, `play.bat 5` starts in the woods, `play.bat 6` in the jungle. `play.bat elephant` is the war elephant boss, which isn't in the normal run yet.

Test screenshot: `Godot_v4.7.2-stable_win64.exe --path . -- --shot=out.png --floor=2 --fumes=0.7`
