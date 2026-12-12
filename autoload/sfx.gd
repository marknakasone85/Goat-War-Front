extends Node
## Every sound in Jacob's War Front, made in code (no sound files, nothing downloaded).
##   Sfx.play3d(name, pos, volume_db = 0.0, pitch = 1.0)   a one-shot sound at a place in the world
##   Sfx.play2d(name, volume_db = 0.0, pitch = 1.0)        a one-shot sound with no place (menus, cockpit, your own hits)
##   Sfx.engine(kind) -> AudioStreamPlayer3D               a looping engine; add it to the vehicle, then play()
##   Sfx.set_engine(player, rpm, load)                     rpm 0..1, load 0..1 (how hard it is working)
##   Sfx.stop2d(name)                                      stops a held 2D sound (lock_tone, locking, missile_warning)
##   Sfx.stop_all()                                        silence everything (before quitting: see stop_all)
## Unknown names are ignored (one warning each).
##
## How it works:
## - The recipes are in scripts/audio/ (sounds_weapons, sounds_world, sounds_ui, sounds_engines), built from the blocks
##   in synth.gd. At start-up every sound is built on background threads (WorkerThreadPool), so the game never waits;
##   a sound asked for before its turn is built on the spot. Each gun has 3-4 variants and every play gets a slightly
##   random pitch, so repeated shots differ.
## - 3D: a pool of VOICES_3D players. A sound farther away than its max distance isn't started at all; when every voice
##   is busy the quietest/oldest one is taken over (or the new sound is skipped if it would be the quietest).
##   Sounds more than DELAY_FROM metres from the camera start distance/343 s late (the speed of sound), so a far tank's
##   flash comes before its bang. Big bangs far away play a distant "far_boom"/"far_gun" instead (no crack, rolling).
##   Each sound class has its own loudness (unit_size), range (max_distance, rifles ~700 m, cannons ~2.5 km,
##   bombs 4 km) and air absorption (attenuation filter: far sounds lose their highs).
## - Buses made here: "SFX" (all world sounds, a light open-field reverb) and "UI"; a compressor and a hard limiter on
##   Master keep 30 guns at once from clipping.

const S := preload("res://scripts/audio/synth.gd")
const WEAPONS := preload("res://scripts/audio/sounds_weapons.gd")
const WORLD := preload("res://scripts/audio/sounds_world.gd")
const UI_SOUNDS := preload("res://scripts/audio/sounds_ui.gd")
const ENGINES := preload("res://scripts/audio/sounds_engines.gd")
const ENGINE_VOICE := preload("res://scripts/audio/engine_voice.gd")

const VOICES_3D := 48
const VOICES_2D := 8
const SPEED_OF_SOUND := 343.0
const DELAY_FROM := 60.0          # metres: nearer sounds start at once
const MAX_DELAYED := 256          # sounds still travelling through the air
const FAR_FROM := 0.3             # big bangs switch to their far sound beyond this part of their range (and >= 500 m)
const QUIET_DB := -60.0           # don't start sounds quieter than this at the listener

# columns of SOUNDS
const LIB := 0      # 0 weapons, 1 world, 2 ui (2D, "UI" bus)
const VARS := 1     # variants
const RATE := 2     # sample rate
const DB := 3       # volume (dB) up to unit_size metres away
const MAXD := 4     # max distance (m): not heard beyond
const UNIT := 5     # unit size (m): the sound is at full volume up to here, then 6 dB quieter per doubling
const CUT := 6      # attenuation filter cutoff (Hz): far away, everything above it is cut
const FAR := 7      # sound used when far away ("" = none)
const GAP := 8      # min seconds between two of these from (nearly) the same place

const SOUNDS := {
	# guns
	"rifle": [0, 4, 32000, -4.0, 700.0, 8.0, 3500.0, "", 0.0],
	"smg": [0, 4, 32000, -5.0, 500.0, 6.0, 3500.0, "", 0.0],
	"mg": [0, 4, 22050, -3.0, 900.0, 10.0, 3000.0, "", 0.0],
	"hmg": [0, 3, 22050, -2.0, 1300.0, 16.0, 2500.0, "", 0.0],
	"sniper": [0, 3, 32000, -1.0, 1200.0, 18.0, 3000.0, "", 0.0],
	"minigun": [0, 4, 22050, -4.0, 1000.0, 10.0, 3000.0, "", 0.018],
	"chaingun": [0, 3, 22050, -2.0, 1300.0, 18.0, 2500.0, "", 0.0],
	"rotary": [0, 3, 22050, -1.0, 2500.0, 30.0, 2500.0, "", 0.085],
	"brrt": [0, 3, 22050, 0.0, 3500.0, 45.0, 2000.0, "", 0.085],
	"autocannon": [0, 3, 22050, -1.0, 1800.0, 25.0, 2500.0, "far_gun", 0.0],
	"cannon": [0, 3, 22050, 0.0, 2500.0, 40.0, 2000.0, "far_gun", 0.0],
	"cannon_big": [0, 3, 22050, 0.0, 3000.0, 50.0, 2000.0, "far_gun", 0.0],
	"flak": [0, 3, 22050, -1.0, 2000.0, 28.0, 2500.0, "far_gun", 0.0],
	"rocket": [0, 3, 22050, -2.0, 1200.0, 15.0, 3000.0, "", 0.0],
	"missile": [0, 3, 22050, -1.0, 2000.0, 25.0, 3000.0, "", 0.0],
	"gl": [0, 3, 22050, -4.0, 500.0, 8.0, 3000.0, "", 0.0],
	"bomb_drop": [0, 2, 22050, -3.0, 1500.0, 25.0, 4000.0, "", 0.0],
	# explosions
	"explosion_small": [1, 3, 22050, -1.0, 1500.0, 25.0, 2500.0, "far_boom", 0.0],
	"explosion": [1, 3, 22050, 0.0, 2500.0, 40.0, 2000.0, "far_boom", 0.0],
	"explosion_big": [1, 3, 22050, 0.0, 3500.0, 60.0, 2000.0, "far_boom", 0.0],
	"flak_burst": [1, 3, 22050, -1.0, 2500.0, 35.0, 2500.0, "far_boom", 0.0],
	"bomb": [1, 3, 22050, 0.0, 4000.0, 80.0, 1800.0, "far_boom", 0.0],
	"vehicle_explode": [1, 3, 22050, 0.0, 3000.0, 55.0, 2000.0, "far_boom", 0.0],
	"far_boom": [1, 3, 22050, 0.0, 4000.0, 80.0, 1500.0, "", 0.0],
	"far_gun": [1, 3, 22050, 0.0, 3000.0, 50.0, 1500.0, "", 0.0],
	# impacts
	"impact_dirt": [1, 4, 22050, -6.0, 200.0, 4.0, 4000.0, "", 0.0],
	"impact_metal": [1, 4, 32000, -6.0, 250.0, 4.0, 4000.0, "", 0.0],
	"armor_hit": [1, 3, 22050, -1.0, 800.0, 15.0, 3000.0, "", 0.0],
	"penetrate": [1, 3, 22050, -1.0, 900.0, 15.0, 3000.0, "", 0.0],
	"impact_water": [1, 3, 22050, -6.0, 200.0, 4.0, 4000.0, "", 0.0],
	"ricochet": [1, 3, 32000, -6.0, 300.0, 5.0, 4000.0, "", 0.0],
	"crack": [1, 4, 44100, -4.0, 80.0, 3.0, 5000.0, "", 0.0],
	"debris": [1, 3, 22050, -5.0, 400.0, 8.0, 3000.0, "", 0.0],
	"tree_fall": [1, 2, 22050, -3.0, 500.0, 10.0, 3000.0, "", 0.0],
	# vehicles and people
	"reload_tank": [1, 2, 22050, -6.0, 60.0, 3.0, 5000.0, "", 0.0],
	"reload": [1, 2, 22050, -8.0, 40.0, 2.0, 5000.0, "", 0.0],
	"torch": [1, 3, 22050, -8.0, 50.0, 2.0, 5000.0, "", 0.0],
	"jet_flyby": [1, 2, 22050, 0.0, 3000.0, 60.0, 2500.0, "", 0.0],
	"gear": [1, 2, 22050, -6.0, 150.0, 5.0, 4000.0, "", 0.0],
	"splash_big": [1, 3, 22050, -2.0, 800.0, 15.0, 3000.0, "", 0.0],
	"footstep": [1, 6, 22050, -12.0, 40.0, 2.0, 5000.0, "", 0.0],
	# 2D
	"lock_tone": [2, 1, 22050, -6.0, 100.0, 5.0, 5000.0, "", 0.0],
	"locking": [2, 1, 22050, -6.0, 100.0, 5.0, 5000.0, "", 0.0],
	"missile_warning": [2, 1, 22050, -3.0, 100.0, 5.0, 5000.0, "", 0.0],
	"hit_marker": [2, 1, 44100, -8.0, 100.0, 5.0, 5000.0, "", 0.0],
	"kill": [2, 1, 22050, -5.0, 100.0, 5.0, 5000.0, "", 0.0],
	"capture": [2, 1, 22050, -4.0, 100.0, 5.0, 5000.0, "", 0.0],
	"flag_lost": [2, 1, 22050, -4.0, 100.0, 5.0, 5000.0, "", 0.0],
	"ui_click": [2, 1, 44100, -10.0, 100.0, 5.0, 5000.0, "", 0.0],
	"ui_buy": [2, 1, 22050, -6.0, 100.0, 5.0, 5000.0, "", 0.0],
	"deploy": [2, 1, 22050, -5.0, 100.0, 5.0, 5000.0, "", 0.0],
	"victory": [2, 1, 22050, -3.0, 100.0, 5.0, 5000.0, "", 0.0],
	"defeat": [2, 1, 22050, -3.0, 100.0, 5.0, 5000.0, "", 0.0],
}

## Held 2D sounds: loops that keep going while the game keeps asking. Every call keeps it going for one more full
## cycle (lock_tone 0.5 s, locking 0.6 s, missile_warning 0.4 s), so calling every frame or on a timer up to one
## cycle apart both give an unbroken sound; it stops at most one cycle after the last call (or at once: stop2d).
const HOLD := {"lock_tone": true, "locking": true, "missile_warning": true}
const NO_DELAY := {"crack": true}   # the bullet's own shock wave: it is already here

## Timing, for the test scene: microseconds.
var startup_usec := 0       # main-thread time spent in _ready
var prewarm_usec := 0       # wall time from _ready until every sound was built
var synth_usec := 0         # CPU time spent building sounds (all threads added up)
var stats := {"played": 0, "far_skipped": 0, "quiet_skipped": 0, "stolen": 0, "busy_skipped": 0, "delayed": 0,
	"queue_full": 0, "too_soon": 0, "built_on_demand": 0}

var _cache := {}                      # key -> Array of AudioStreamWAV (key = sound name, or "eng:<kind>")
var _mutex := Mutex.new()
var _task := -1
var _jobs: Array = []                 # background jobs: [key, variant or layer]
var _parts := {}                      # key -> Array being filled by the jobs
var _left := {}                       # key -> jobs still to finish
var _t_ready := 0

var _v3: Array[AudioStreamPlayer3D] = []
var _v3_start := PackedFloat64Array()
var _v3_end := PackedFloat64Array()
var _v3_level := PackedFloat32Array()
var _v2: Array[AudioStreamPlayer] = []
var _v2_end := PackedFloat64Array()
var _holds := {}                      # name -> AudioStreamPlayer
var _hold_until := {}                 # name -> real time
var _delayed: Array = []              # [due (game clock), name, pos, volume_db, pitch]
var _clock := 0.0                     # game time (stops while paused)
var _recent := {}                     # name -> Array of [time, pos] (repeat guard)
var _last_variant := {}
var _warned := {}
var _engines: Array[WeakRef] = []     # engine sounds made by engine(), for stop_all()


func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	_t_ready = t0
	process_mode = Node.PROCESS_MODE_ALWAYS
	S.init_noise()
	_setup_buses()
	_make_voices()
	_plan_jobs()
	# high priority: low-priority tasks may only use a third of the threads
	_task = WorkerThreadPool.add_group_task(_prewarm_one, _jobs.size(), -1, true, "Sfx: build sounds")
	startup_usec = Time.get_ticks_usec() - t0


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop_all()


# ------------------------------------------------------------------ the API

## A one-shot sound at a place in the world.
func play3d(sound: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var d := _def(sound)
	if d.is_empty() or not pos.is_finite():
		return
	var lp: Variant = _listener()
	var dist := 0.0 if lp == null else pos.distance_to(lp)
	if dist > float(d[MAXD]):
		stats["far_skipped"] += 1
		return
	if dist > DELAY_FROM and not NO_DELAY.has(sound):
		if _delayed.size() >= MAX_DELAYED:
			stats["queue_full"] += 1
			return
		stats["delayed"] += 1
		_delayed.append([_clock + dist / SPEED_OF_SOUND, sound, pos, volume_db, pitch])
		return
	_start3d(sound, d, pos, volume_db, pitch, dist)


## A one-shot sound with no place: menus, cockpit warnings, your own hits. World sounds (guns...) work too.
## lock_tone, locking and missile_warning loop while you keep calling (every frame, or a timer up to one cycle).
func play2d(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var d := _def(sound)
	if d.is_empty():
		return
	volume_db = 0.0 if is_nan(volume_db) else volume_db
	pitch = 1.0 if is_nan(pitch) or pitch <= 0.0 else clampf(pitch, 0.25, 4.0)
	if HOLD.has(sound):
		_hold(sound, d, volume_db, pitch)
		return
	var streams := _streams(sound)
	if streams.is_empty():
		return
	var now := _now()
	var vi := 0
	var oldest := INF
	for i in VOICES_2D:
		if now >= _v2_end[i]:
			vi = i
			break
		if _v2_end[i] < oldest:
			oldest = _v2_end[i]
			vi = i
	var w: AudioStreamWAV = streams[_variant(sound, streams.size())]
	var p := _v2[vi]
	var ui := int(d[LIB]) == 2
	p.bus = &"UI" if ui else &"SFX"
	p.stream = w
	p.volume_db = float(d[DB]) + volume_db
	p.pitch_scale = pitch * (randf_range(0.985, 1.015) if ui else randf_range(0.96, 1.04))
	p.play()
	_v2_end[vi] = now + w.get_length() / p.pitch_scale + 0.05
	stats["played"] += 1


## Stops a held 2D sound at once (lock_tone, locking, missile_warning).
func stop2d(sound: String) -> void:
	if _holds.has(sound):
		(_holds[sound] as AudioStreamPlayer).stop()
		_hold_until.erase(sound)


## Stops every sound now: all voices, held 2D sounds, sounds still travelling, and every engine made by engine().
## Godot reports sounds still playing at the moment the game quits as "leaked" objects, so call this about 0.1 s
## before get_tree().quit() (closing the window calls it by itself).
func stop_all() -> void:
	for p in _v3:
		p.stop()
	for i in VOICES_3D:
		_v3_end[i] = 0.0
	for p in _v2:
		p.stop()
	for i in VOICES_2D:
		_v2_end[i] = 0.0
	for k: String in _holds:
		(_holds[k] as AudioStreamPlayer).stop()
	_hold_until.clear()
	_delayed.clear()
	for w in _engines:
		var e := w.get_ref() as AudioStreamPlayer3D
		if e:
			e.stop()


## A looping engine sound for a vehicle: "tank", "wheeled", "jeep", "heli", "jet" or "turret".
## Not in the tree yet: add it as a child of the vehicle, call play(), then Sfx.set_engine() as it drives.
func engine(kind: String) -> AudioStreamPlayer3D:
	var p := ENGINE_VOICE.new()
	p.name = "EngineSound_" + kind.validate_node_name()
	p.bus = &"SFX"
	if not ENGINES.KINDS.has(kind):
		_warn_once("engine:" + kind, "Sfx.engine(): unknown engine kind \"%s\" (silent)" % kind)
		return p
	var k: Dictionary = ENGINES.KINDS[kind]
	p.setup(kind, _streams("eng:" + kind), k["layers"])
	for i in range(_engines.size() - 1, -1, -1):
		if _engines[i].get_ref() == null:
			_engines.remove_at(i)
	_engines.append(weakref(p))
	p.unit_size = k["unit"]
	p.max_distance = k["max"]
	p.attenuation_filter_cutoff_hz = k["cut"]
	p.attenuation_filter_db = -30.0
	p.volume_db = k["db"]
	p.max_db = 0.0
	return p


## rpm 0..1 (idle .. full revs; shifts pitch and blends idle/high layers), load 0..1 (throttle/strain: louder, grittier).
## For "turret", rpm = how fast it is turning (0 = silent). Call as often as you like.
## `player` is the AudioStreamPlayer3D from engine(). It is left untyped on purpose: a typed parameter makes Godot
## stop with an error when the player was already freed (a destroyed vehicle); here that is simply ignored.
func set_engine(player, rpm: float, load_amount: float) -> void:
	if not is_instance_valid(player) or not (player is AudioStreamPlayer3D):
		return
	var p := player as AudioStreamPlayer3D
	if p.get_script() != ENGINE_VOICE:
		return
	p.call("set_rpm_load", rpm, load_amount)


## All one-shot names (for tests and menus).
func names() -> Array:
	return SOUNDS.keys()


func engine_kinds() -> Array:
	return ENGINES.KINDS.keys()


## True when every sound has been built.
func is_ready() -> bool:
	return _task < 0


## The raw samples of one variant, exactly as played (for the test scene's analysis).
func raw(sound: String, variant: int = 0) -> PackedFloat32Array:
	var d: Array = SOUNDS[sound]
	var rng := _rng(sound, variant)
	match int(d[LIB]):
		0:
			return WEAPONS.make(sound, variant, d[RATE], rng)
		1:
			return WORLD.make(sound, variant, d[RATE], rng)
	return UI_SOUNDS.make(sound, variant, d[RATE], rng)


## The raw loops of one engine kind (for the test scene's analysis).
func raw_engine(kind: String) -> Array:
	var out: Array = []
	for layer: Array in ENGINES.KINDS[kind]["layers"]:
		out.append(ENGINES.make_layer(kind, layer[0], _rng("eng:" + kind + "/" + str(layer[0]), 0)))
	return out


# ------------------------------------------------------------------ 3D voices

func _start3d(sound: String, d: Array, pos: Vector3, volume_db: float, pitch: float, dist: float) -> void:
	volume_db = 0.0 if is_nan(volume_db) else volume_db
	pitch = 1.0 if is_nan(pitch) or pitch <= 0.0 else clampf(pitch, 0.25, 4.0)
	var maxd: float = d[MAXD]
	var unit: float = d[UNIT]
	var vol := float(d[DB]) + volume_db
	# how loud it will be here: 6 dB per doubling of distance beyond unit_size, fading to nothing at max distance
	var level := vol + linear_to_db(unit / maxf(dist, unit)) + linear_to_db(maxf(1.0 - dist / maxd, 0.001))
	if level < QUIET_DB:
		stats["quiet_skipped"] += 1
		return
	var now := _now()
	var gap: float = d[GAP]
	if not _repeat_ok(sound, pos, now, maxf(gap, 0.008), 30.0 if gap > 0.05 else 2.0):
		stats["too_soon"] += 1
		return
	var key := sound
	var far: String = d[FAR]
	if far != "" and dist >= maxf(500.0, maxd * FAR_FROM):
		key = far
	var streams := _streams(key)
	if streams.is_empty():
		return
	var vi := _pick3d(level, now)
	if vi < 0:
		stats["busy_skipped"] += 1
		return
	if now < _v3_end[vi]:
		stats["stolen"] += 1
	var w: AudioStreamWAV = streams[_variant(key, streams.size())]
	var p := _v3[vi]
	p.stream = w
	p.global_position = pos
	p.unit_size = unit
	p.max_distance = maxd
	p.volume_db = vol
	p.max_db = clampf(vol, -24.0, 0.0)
	p.attenuation_filter_cutoff_hz = d[CUT]
	p.pitch_scale = pitch * randf_range(0.96, 1.04)
	p.play()
	_v3_start[vi] = now
	_v3_end[vi] = now + w.get_length() / p.pitch_scale + 0.05
	_v3_level[vi] = level
	stats["played"] += 1


## A free voice, or the one that matters least now (quiet, and old so it has mostly faded); -1 when the new
## sound would be the least important of all.
func _pick3d(level: float, now: float) -> int:
	var best := -1
	var best_score := INF
	for i in VOICES_3D:
		if now >= _v3_end[i]:
			return i
		var score := _v3_level[i] - (now - _v3_start[i]) * 20.0
		if score < best_score:
			best_score = score
			best = i
	if level < best_score:
		return -1
	return best


## False when the same sound already started from about the same place within `gap` seconds (a caller firing a
## rotary cannon every frame, or the same hit reported twice).
func _repeat_ok(sound: String, pos: Vector3, now: float, gap: float, radius: float) -> bool:
	var list: Array = _recent.get(sound, [])
	var r2 := radius * radius
	var i := list.size() - 1
	while i >= 0:
		var e: Array = list[i]
		if now - float(e[0]) > 0.25:
			list.remove_at(i)
		elif now - float(e[0]) < gap and pos.distance_squared_to(e[1]) < r2:
			return false
		i -= 1
	list.append([now, pos])
	_recent[sound] = list
	return true


func _listener() -> Variant:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null or not cam.is_inside_tree():
		return null
	return cam.global_position


# ------------------------------------------------------------------ held 2D sounds

func _hold(sound: String, d: Array, volume_db: float, pitch: float) -> void:
	var now := _now()
	var p: AudioStreamPlayer = _holds.get(sound)
	if p == null:
		p = AudioStreamPlayer.new()
		p.name = "Hold_" + sound
		p.bus = &"UI"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_holds[sound] = p
	p.volume_db = float(d[DB]) + volume_db
	p.pitch_scale = pitch
	var streams := _streams(sound)
	if streams.is_empty():
		return
	if not p.playing:
		p.stream = streams[0]
		p.play()
		stats["played"] += 1
	var cycle: float = (streams[0] as AudioStreamWAV).get_length() - 2.0 * S.PAD / float(d[RATE])
	_hold_until[sound] = maxf(float(_hold_until.get(sound, 0.0)), now + cycle / pitch)


# ------------------------------------------------------------------ every frame

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_group_task_completed(_task):
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		prewarm_usec = Time.get_ticks_usec() - _t_ready
	var now := _now()
	for sound: String in _hold_until.keys():
		if now > float(_hold_until[sound]):
			(_holds[sound] as AudioStreamPlayer).stop()
			_hold_until.erase(sound)
	if get_tree().paused:
		return
	_clock += delta
	if _delayed.is_empty():
		return
	var lp: Variant = _listener()
	var i := 0
	while i < _delayed.size():
		var e: Array = _delayed[i]
		if float(e[0]) > _clock:
			i += 1
			continue
		_delayed[i] = _delayed[_delayed.size() - 1]
		_delayed.pop_back()
		var d: Array = SOUNDS[e[1]]
		var pos: Vector3 = e[2]
		var dist := 0.0 if lp == null else pos.distance_to(lp)
		if dist > float(d[MAXD]):
			stats["far_skipped"] += 1
			continue
		_start3d(e[1], d, pos, e[3], e[4], dist)


# ------------------------------------------------------------------ building and caching sounds

func _def(sound: String) -> Array:
	var d: Array = SOUNDS.get(sound, [])
	if d.is_empty():
		_warn_once(sound, "Sfx: unknown sound \"%s\" (ignored)" % sound)
	return d


## The variants of a sound (or the layers of "eng:<kind>"), built now if the background threads haven't yet.
func _streams(key: String) -> Array:
	_mutex.lock()
	var c: Array = _cache.get(key, [])
	_mutex.unlock()
	if c.is_empty():
		stats["built_on_demand"] += 1
		c = _build(key)
	return c


## One background job: one variant of a sound (or one engine layer). The last job of a key publishes it.
func _prewarm_one(i: int) -> void:
	var job: Array = _jobs[i]
	var key: String = job[0]
	var part: int = job[1]
	var t0 := Time.get_ticks_usec()
	var w := _build_part(key, part)
	var dt := Time.get_ticks_usec() - t0
	_mutex.lock()
	synth_usec += dt
	if not _cache.has(key):
		var parts: Array = _parts[key]
		parts[part] = w
		_left[key] = int(_left[key]) - 1
		if int(_left[key]) == 0:
			_cache[key] = parts
	_mutex.unlock()


## Builds every variant (or engine layer) of one key now, on this thread, and caches it.
func _build(key: String) -> Array:
	var t0 := Time.get_ticks_usec()
	var out: Array = []
	for i in _count(key):
		out.append(_build_part(key, i))
	var dt := Time.get_ticks_usec() - t0
	_mutex.lock()
	synth_usec += dt
	if not _cache.has(key):
		_cache[key] = out
	out = _cache[key]
	_mutex.unlock()
	return out


## One variant of a sound, or one layer of "eng:<kind>", as a 16-bit AudioStreamWAV. Safe on any thread: it only
## reads constants and makes new objects.
func _build_part(key: String, i: int) -> AudioStreamWAV:
	if key.begins_with("eng:"):
		var kind := key.substr(4)
		var layer: Array = ENGINES.KINDS[kind]["layers"][i]
		var rng := _rng(key + "/" + str(layer[0]), 0)
		return S.to_wav(ENGINES.make_layer(kind, layer[0], rng), ENGINES.RATE, true)
	var d: Array = SOUNDS[key]
	return S.to_wav(raw(key, i), d[RATE], HOLD.has(key))


func _count(key: String) -> int:
	if key.begins_with("eng:"):
		return (ENGINES.KINDS[key.substr(4)]["layers"] as Array).size()
	return int((SOUNDS[key] as Array)[VARS])


## Every variant of every sound as its own job, the biggest first, so no thread is left with a long one at the end.
func _plan_jobs() -> void:
	var keys: Array[String] = []
	for kind: String in ENGINES.KINDS:
		keys.append("eng:" + kind)
	for k: String in SOUNDS:
		keys.append(k)
	keys.sort_custom(func(a: String, b: String) -> bool:
		return _cost(a) > _cost(b))
	for k in keys:
		var n := _count(k)
		var parts: Array = []
		parts.resize(n)
		_parts[k] = parts
		_left[k] = n
		for i in n:
			_jobs.append([k, i])


## A rough cost per variant (samples to build), for ordering the jobs.
func _cost(k: String) -> float:
	if k.begins_with("eng:"):
		return 4.0 * 1.5 * ENGINES.RATE
	var d: Array = SOUNDS[k]
	return float(d[RATE]) * (2.5 if int(d[LIB]) == 1 else 1.0)


func _rng(key: String, variant: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) * 7919 + variant * 104729 + 1
	return rng


## Picks a variant, never the same one twice in a row.
func _variant(key: String, count: int) -> int:
	if count <= 1:
		return 0
	var last: int = _last_variant.get(key, -1)
	var v := randi() % (count - 1)
	if v >= last and last >= 0:
		v += 1
	_last_variant[key] = v
	return v


func _warn_once(key: String, msg: String) -> void:
	if not _warned.has(key):
		_warned[key] = true
		push_warning(msg)


func _now() -> float:
	return Time.get_ticks_usec() * 0.000001


# ------------------------------------------------------------------ set-up

func _make_voices() -> void:
	var holder := Node3D.new()
	holder.name = "Voices3D"
	holder.process_mode = Node.PROCESS_MODE_PAUSABLE     # world sounds pause with the game
	add_child(holder)
	_v3_start.resize(VOICES_3D)
	_v3_end.resize(VOICES_3D)
	_v3_level.resize(VOICES_3D)
	for i in VOICES_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.attenuation_filter_db = -30.0
		p.panning_strength = 1.0
		holder.add_child(p)
		_v3.append(p)
		_v3_start[i] = 0.0
		_v3_end[i] = 0.0
		_v3_level[i] = -100.0
	_v2_end.resize(VOICES_2D)
	for i in VOICES_2D:
		var p := AudioStreamPlayer.new()
		p.bus = &"UI"
		p.process_mode = Node.PROCESS_MODE_ALWAYS         # menu clicks work while paused
		add_child(p)
		_v2.append(p)
		_v2_end[i] = 0.0


func _setup_buses() -> void:
	var master := AudioServer.get_bus_index(&"Master")
	if not _has_effect(master, "AudioEffectHardLimiter"):
		var comp := AudioEffectCompressor.new()
		comp.threshold = -6.0
		comp.ratio = 2.0
		comp.attack_us = 2000.0
		comp.release_ms = 300.0
		comp.gain = 0.0
		AudioServer.add_bus_effect(master, comp)
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		lim.pre_gain_db = 0.0
		lim.release = 0.12
		AudioServer.add_bus_effect(master, lim)
	if AudioServer.get_bus_index(&"SFX") < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, "SFX")
		AudioServer.set_bus_send(i, &"Master")
		var rev := AudioEffectReverb.new()
		rev.predelay_msec = 70.0
		rev.predelay_feedback = 0.25
		rev.room_size = 0.75
		rev.damping = 0.6
		rev.spread = 1.0
		rev.hipass = 0.25
		rev.dry = 1.0
		rev.wet = 0.1
		AudioServer.add_bus_effect(i, rev)
	if AudioServer.get_bus_index(&"UI") < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, "UI")
		AudioServer.set_bus_send(i, &"Master")


func _has_effect(bus: int, cls: String) -> bool:
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i).is_class(cls):
			return true
	return false
