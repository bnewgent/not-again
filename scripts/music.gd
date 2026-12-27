extends Node
## Adaptive soundtrack. Each area has its own track, split into stems (drums, bass, keys, lead)
## that play in lockstep; the game turns each one up or down from what's going on:
##   title          keys only
##   first room     keys, a little bass
##   exploring      keys, bass, the drums back
##   something has seen you (or the boss is up)   everything but the lead
##   high (fumes / trip) while fighting, or the boss   the lead comes in
##   dead           keys only, sinking
## Intensity is mostly brightness, not loudness: the music runs through a lowpass on its own
## bus that is shut down while you explore and opens up in a fight, while the stem levels move
## only a little, and slowly. New layers come in on the next beat.
## A new area crossfades to its track. Stems come from tools/music/drive.py:
##   python drive.py loop SEED BPM TONIC NAME

## area -> track
const TRACKS := {"basement": "drive_s1", "laundry": "drive_s2", "club": "drive_s2", "carnival": "drive_s6", "house": "drive_s6", "theater": "drive_s3",
		"cellar": "drive_s4", "woods": "drive_s5", "jungle": "drive_s7"}
const DEFAULT_TRACK := "drive_s1"
const STEMS := ["drums", "bass", "keys", "lead"]
const FIGHT_RANGE := 30.0   # an awake enemy further off than this doesn't count
const FIGHT_HOLD := 5.0     # seconds the fight music hangs on after the last awake enemy
const BASE_DB := -3.0
## How each state is mixed: stem levels, and how far the lowpass is open (Hz).
const MIX := {
	"title":   {"drums": 0.0, "bass": 0.0, "keys": 0.8, "lead": 0.0, "cut": 2200.0},
	"calm":    {"drums": 0.0, "bass": 0.6, "keys": 0.85, "lead": 0.0, "cut": 2400.0},
	"explore": {"drums": 0.6, "bass": 0.8, "keys": 0.8, "lead": 0.0, "cut": 3200.0},
	"fight":   {"drums": 0.85, "bass": 0.85, "keys": 0.8, "lead": 0.0, "cut": 9000.0},
	"high":    {"drums": 0.85, "bass": 0.85, "keys": 0.8, "lead": 0.7, "cut": 20000.0},
	"dead":    {"drums": 0.0, "bass": 0.0, "keys": 0.5, "lead": 0.0, "cut": 700.0},
}
const RISE := 0.5           # level per second a layer comes up (about 2 s from silent)
const FALL := 0.35
const CUT_TIME := 1.5       # seconds for the filter to get most of the way

var player: AudioStreamPlayer
var sync: AudioStreamSynchronized
var track := ""
var bpm := 122.0
var ok := false
var vol := {}         # stem -> current 0..1
var target := {}      # stem -> where it's heading
var fight_t := 0.0
var last_beat := -1
var force := ""       # test runs: "title", "calm", "explore", "fight", "high", "dead"
var log_t := -1.0
var muted := false    # M. the track keeps running underneath, so unmuting picks up in time
var lowpass: AudioEffectLowPassFilter
var cut := 2200.0
var fade := 1.0       # 0..1, for the crossfade between areas
var next_track := ""  # waiting to come in once the old one has faded


func _ready() -> void:
	player = AudioStreamPlayer.new()
	player.volume_db = BASE_DB
	add_child(player)
	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, "Music")
	AudioServer.set_bus_send(bus, "Master")
	lowpass = AudioEffectLowPassFilter.new()
	lowpass.cutoff_hz = cut
	AudioServer.add_bus_effect(bus, lowpass)
	player.bus = "Music"
	for k in STEMS:
		vol[k] = 0.0
		target[k] = 0.0
	ok = _load_track(DEFAULT_TRACK)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--music="):   # pin the mix to one state
			force = a.substr(8)
		elif a == "--musictest":       # print the mix twice a second
			log_t = 0.0


## Build the synced stems for a track. False if any stem is missing.
func _load_track(name: String) -> bool:
	var s := AudioStreamSynchronized.new()
	s.stream_count = STEMS.size()
	for i in STEMS.size():
		var st := _load("res://music/%s_%s.ogg" % [name, STEMS[i]])
		if st == null:
			push_warning("music: %s is missing its %s stem" % [name, STEMS[i]])
			return false
		s.set_sync_stream(i, st)
		s.set_sync_stream_volume(i, linear_to_db(maxf(vol[STEMS[i]], 0.0001)))
	var meta := "res://music/%s.json" % name
	if FileAccess.file_exists(meta):
		bpm = float(JSON.parse_string(FileAccess.get_file_as_string(meta)).get("bpm", bpm))
	sync = s
	track = name
	var was := player.playing
	player.stream = sync
	if was:
		player.play()
	return true


func _load(path: String) -> AudioStreamOggVorbis:
	var s: AudioStreamOggVorbis = null
	if ResourceLoader.exists(path):
		s = load(path)
	elif FileAccess.file_exists(path):
		s = AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))
	if s != null:
		s.loop = true
	return s


func start() -> void:
	if ok and not player.playing:
		player.play()


## A new area: fade out what's playing and bring in its track.
func set_area(theme: String) -> void:
	var want: String = TRACKS.get(theme, DEFAULT_TRACK)
	if want == track and next_track == "":
		return
	next_track = want


func toggle_mute() -> void:
	muted = not muted


## Beats since the track started, for things that keep time with it (the club's lights)
func beats() -> float:
	if not ok or not player.playing:
		return Time.get_ticks_msec() * 0.001 * bpm / 60.0
	return player.get_playback_position() * bpm / 60.0


## 0..1 through the current beat, for things that move to the music (the rat nods)
func beat_phase() -> float:
	if not ok or not player.playing:
		return fmod(Time.get_ticks_msec() * 0.001, 60.0 / bpm) / (60.0 / bpm)
	return fmod(player.get_playback_position() * bpm / 60.0, 1.0)


func state() -> String:
	if force != "":
		return force
	if G.state == "title":
		return "title"
	if G.state == "dead":
		return "dead"
	var high := G.fumes > 0.5 or G.trip > 0.35
	var boss = G.main.boss
	if boss != null and is_instance_valid(boss) and not (boss.state in ["sleep", "dead"]):
		return "high"
	if fight_t > 0.0:
		return "high" if high else "fight"
	if G.main.peace:   # the first room of a floor, before anything's stirred
		return "calm"
	return "explore"


func _awake_enemy_near() -> bool:
	var p = G.player
	if p == null:
		return false
	for e in G.main.enemies:
		if is_instance_valid(e) and e.active and not e.dying \
				and e.global_position.distance_to(p.global_position) < FIGHT_RANGE:
			return true
	return false


func _process(delta: float) -> void:
	if not ok:
		return
	var real_dt := delta / maxf(Engine.time_scale, 0.01)
	# crossfade between areas: out, swap, in
	if next_track != "":
		fade = move_toward(fade, 0.0, real_dt / 1.2)
		if fade <= 0.0:
			if not _load_track(next_track):
				_load_track(DEFAULT_TRACK)
			next_track = ""
	else:
		fade = move_toward(fade, 1.0, real_dt / 1.5)
	player.volume_db = -80.0 if muted else BASE_DB + linear_to_db(maxf(fade * G.tuned["vol_music"], 0.0001))
	if G.state == "play":
		fight_t = FIGHT_HOLD if _awake_enemy_near() else maxf(0.0, fight_t - real_dt)
	var want: Dictionary = MIX[state()]
	# going down: right away. going up: wait for the next beat so the layer lands on it
	var beat := int(player.get_playback_position() * bpm / 60.0)
	var on_beat := beat != last_beat
	last_beat = beat
	for k in STEMS:
		if want[k] < target[k] or on_beat:
			target[k] = want[k]
		var up: bool = target[k] > vol[k]
		vol[k] = move_toward(vol[k], target[k], real_dt * (RISE if up else FALL))
		sync.set_sync_stream_volume(STEMS.find(k), linear_to_db(maxf(vol[k], 0.0001)))
	# the filter glides in octaves, so opening up sounds even all the way
	cut = exp(lerpf(log(cut), log(float(want["cut"])), 1.0 - exp(-real_dt * 3.0 / CUT_TIME)))
	lowpass.cutoff_hz = cut
	if log_t >= 0.0:
		log_t += real_dt
		if log_t >= 0.5:
			log_t = 0.0
			print("[music] %s %s  pos %.2f  cut %5.0f  drums %.2f bass %.2f keys %.2f lead %.2f" % [track, state(),
				player.get_playback_position(), cut, vol.drums, vol.bass, vol.keys, vol.lead])


func _exit_tree() -> void:
	player.stop()
	player.stream = null
	sync = null
