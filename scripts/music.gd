extends Node
## Adaptive soundtrack. One looping track split into stems (drums, bass, keys, lead) that play in lockstep;
## the game turns each one up or down from what's going on:
##   title          keys only
##   first room     keys, a little bass
##   exploring      keys, bass, the drums low
##   something has seen you (or the boss is up)   everything but the lead, full
##   high (fumes / trip) while fighting, or the boss   the lead comes in
##   dead           keys only, sinking
## New layers come in on the next beat; layers leaving fade over a few seconds.
## Stems come from tools/music/drive.py: python drive.py loop SEED BPM

const TRACK := "drive_s1"
const STEMS := ["drums", "bass", "keys", "lead"]
const FIGHT_RANGE := 30.0   # an awake enemy further off than this doesn't count
const FIGHT_HOLD := 5.0     # seconds the fight music hangs on after the last awake enemy

var player: AudioStreamPlayer
var sync: AudioStreamSynchronized
var bpm := 92.0
var ok := false
var vol := {}         # stem -> current 0..1
var target := {}      # stem -> where it's heading
var fight_t := 0.0
var last_beat := -1
var force := ""       # test runs: "title", "calm", "explore", "fight", "high", "dead"
var log_t := -1.0
var muted := false    # M. the track keeps running underneath, so unmuting picks up in time


func _ready() -> void:
	player = AudioStreamPlayer.new()
	player.volume_db = -3.0
	add_child(player)
	var meta := "res://music/%s.json" % TRACK
	if FileAccess.file_exists(meta):
		bpm = float(JSON.parse_string(FileAccess.get_file_as_string(meta)).get("bpm", bpm))
	sync = AudioStreamSynchronized.new()
	sync.stream_count = STEMS.size()
	ok = true
	for i in STEMS.size():
		var s := _load("res://music/%s_%s.ogg" % [TRACK, STEMS[i]])
		if s == null:
			push_warning("music: missing stem %s, music off" % STEMS[i])
			ok = false
			return
		sync.set_sync_stream(i, s)
		vol[STEMS[i]] = 0.0
		target[STEMS[i]] = 0.0
		sync.set_sync_stream_volume(i, -80.0)
	player.stream = sync
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--music="):   # pin the mix to one state
			force = a.substr(8)
		elif a == "--musictest":       # print the mix twice a second
			log_t = 0.0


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


func toggle_mute() -> void:
	muted = not muted
	player.volume_db = -80.0 if muted else -3.0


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
	if G.state == "play":
		fight_t = FIGHT_HOLD if _awake_enemy_near() else maxf(0.0, fight_t - real_dt)
	var want: Dictionary = {
		"title":   {"drums": 0.0, "bass": 0.0, "keys": 0.8, "lead": 0.0},
		"calm":    {"drums": 0.0, "bass": 0.3, "keys": 0.75, "lead": 0.0},
		"explore": {"drums": 0.35, "bass": 0.7, "keys": 0.85, "lead": 0.0},
		"fight":   {"drums": 1.0, "bass": 1.0, "keys": 1.0, "lead": 0.0},
		"high":    {"drums": 1.0, "bass": 1.0, "keys": 1.0, "lead": 1.0},
		"dead":    {"drums": 0.0, "bass": 0.0, "keys": 0.5, "lead": 0.0},
	}[state()]
	# going down: right away. going up: wait for the next beat so the layer lands on it
	var beat := int(player.get_playback_position() * bpm / 60.0)
	var on_beat := beat != last_beat
	last_beat = beat
	for k in STEMS:
		if want[k] < target[k] or on_beat:
			target[k] = want[k]
		var up: bool = target[k] > vol[k]
		vol[k] = move_toward(vol[k], target[k], real_dt * (4.0 if up else 0.35))
		sync.set_sync_stream_volume(STEMS.find(k), linear_to_db(maxf(vol[k], 0.0001)))
	if log_t >= 0.0:
		log_t += real_dt
		if log_t >= 0.5:
			log_t = 0.0
			print("[music] %s  pos %.2f  pitch %.2f  drums %.2f bass %.2f keys %.2f lead %.2f" % [state(),
				player.get_playback_position(), player.pitch_scale, vol.drums, vol.bass, vol.keys, vol.lead])


func _exit_tree() -> void:
	player.stop()
	player.stream = null
	sync = null
