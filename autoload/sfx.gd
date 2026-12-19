extends Node
## Every sound in Jacob's War Front, made in code (no sound files, nothing downloaded).
##   Sfx.play3d(name, pos, volume_db = 0.0, pitch = 1.0)   a one-shot sound at a place in the world
##   Sfx.play2d(name, volume_db = 0.0, pitch = 1.0)        a one-shot sound with no place (menus, cockpit, your own hits)
##   Sfx.engine(kind) -> AudioStreamPlayer3D               a looping engine; add it to the vehicle, then play()
##   Sfx.set_engine(player, rpm, load)                     rpm 0..1, load 0..1 (how hard it is working)
##   Sfx.stop2d(name)                                      stops a held 2D sound (lock_tone, locking, missile_warning)
##   Sfx.loop3d(key, sound, pos, volume_db = 0.0, pitch = 1.0)   a looping sound at a place ("fire_breath",
##                                      "burrow_rumble"). `key` names this one voice (e.g. "fire_12"): the first call
##                                      starts it, every later call with the same key keeps it going and moves it to
##                                      `pos` (and sets volume and pitch). Call it every frame or at least every
##                                      0.25 s: 0.25 s after the last call it fades out over 0.3 s and frees itself
##                                      (a call during the fade brings it back). At most 16 at once; loops
##                                      farther than the sound's range are not started. No speed-of-sound delay.
##   Sfx.stop_loop(key)                 fade out one loop now (optional: they stop by themselves)
##   Sfx.stop_all()                                        silence everything (loops too; before quitting: see stop_all)
## Music (scripts/audio/music.gd, "Music" bus, volume from Settings.music_volume):
##   Sfx.music_play(kind)               "menu" or "battle"; another kind crossfades; music not built yet starts
##                                      (fading in) as soon as it is
##   Sfx.music_stop(fade = 1.5)         fade out and stop
##   Sfx.music_intensity(x)             0..1, a few times a second in battle: 0 = tense bed, 0.5 = + driving pulse,
##                                      1 = + war drums and brass (smoothed: rises in ~1 s, falls in ~4 s)
##   Sfx.music_sting(kind)              "victory", "defeat", "capture": a one-shot over the music (ducks it)
##   Sfx.set_music_volume(x)            0..1 (the Music bus)
## Radio voice (scripts/audio/radio_voice.gd, "UI" bus):
##   Sfx.radio(voice_id, text, urgency = 0.5) -> float   a soldier saying `text` over the radio (made-up words that
##                                      follow the text). Same voice_id = same voice (12 kinds, any int works).
##                                      Calls never overlap: they queue (3 waiting at most; the oldest calm one is
##                                      dropped). Returns seconds from now until this call ends (wait + length),
##                                      0 if it was dropped at once. Signals: radio_started, radio_finished,
##                                      radio_dropped. Sfx.radio_stop() clears it all.
## Giant monsters (scripts/audio/sounds_monster.gd, all "SFX" bus; the big ones have a "far_..." version used
## beyond ~900 m): roar_ape / roar_lizard / roar_worm / roar_moth / roar_golem (2.7-3.9 s), monster_hurt,
## monster_death (4.6 s), monster_step, monster_whoosh, monster_slam, rock_throw, rock_smash, wing_beat,
## monster_emerge, spit, dust_cloud, shake_warning (play2d or play3d), fire_breath and burrow_rumble (loops: loop3d only).
## Goats (same file): goat_bleat (4 kinds of goat), goat_baah (the battle cry), goat_hurt, goat_death, goat_horn
## (the Bleater's war horn), headbutt.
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
## - Buses made here: "SFX" (all world sounds, a light open-field reverb), "UI" and "Music" (a hall reverb); a
##   compressor and a hard limiter on Master keep 30 guns at once from clipping.
## - Music is built after the sound effects, by low-priority jobs (one per instrument part), so it never holds up the
##   game or the effects; the menu theme comes first. The battle music is four loops of exactly the same length in
##   one AudioStreamSynchronized (they start on the same sample and stay locked); intensity only moves their volumes.
## - A radio call is planned at once (so its length is known) and rendered by a worker task while it waits its turn.

const S := preload("res://scripts/audio/synth.gd")
const WEAPONS := preload("res://scripts/audio/sounds_weapons.gd")
const WORLD := preload("res://scripts/audio/sounds_world.gd")
const UI_SOUNDS := preload("res://scripts/audio/sounds_ui.gd")
const ENGINES := preload("res://scripts/audio/sounds_engines.gd")
const ENGINE_VOICE := preload("res://scripts/audio/engine_voice.gd")
const MUSIC := preload("res://scripts/audio/music.gd")
const RADIO := preload("res://scripts/audio/radio_voice.gd")
const MONSTER := preload("res://scripts/audio/sounds_monster.gd")

## Real goat recordings (public domain: sounds/goats/CREDITS.md). Where these load, they replace the goat sounds
## made in code; a missing file just leaves the made-in-code version.
const RECORDINGS_DIR := "res://sounds/goats/"
const RECORDINGS := {
	"goat_bleat": ["bleat_1.wav", "bleat_2.wav", "bleat_3.wav", "bleat_4.wav", "bleat_5.wav", "bleat_6.wav", "bleat_7.wav", "bleat_8.wav"],
	"goat_baah": ["baah_1.wav", "baah_2.wav", "baah_3.wav"],
	"goat_hurt": ["hurt_1.wav", "hurt_2.wav", "hurt_3.wav"],
	"goat_death": ["death_1.wav", "death_2.wav"],
}

const MUSIC_DB := -7.0            # the music players (the Music bus volume comes on top)
const MUSIC_FADE_IN := 2.0        # seconds: music that starts from silence
const STING_DB := -3.0            # stings, on the Music bus too
const STING_DUCK := {"victory": -12.0, "defeat": -12.0, "capture": -7.0}
const RADIO_DB := -2.0            # radio calls on the UI bus: clear over a battle
const RADIO_GAP := 0.35           # seconds of quiet between two calls
const RADIO_RENDER := 0.06        # about how long a call takes to render before it can start
const RADIO_WAITING := 3          # calls waiting at most
const RADIO_CALM := 0.7           # calls below this urgency are dropped first
const RADIO_DUCK_DB := -5.0       # the music while someone is talking

const VOICES_3D := 48
const VOICES_2D := 8
const SPEED_OF_SOUND := 343.0
const DELAY_FROM := 60.0          # metres: nearer sounds start at once
const MAX_DELAYED := 256          # sounds still travelling through the air
const FAR_FROM := 0.3             # big bangs switch to their far sound beyond this part of their range (and >= 500 m)
const QUIET_DB := -60.0           # don't start sounds quieter than this at the listener

# columns of SOUNDS
const LIB := 0      # 0 weapons, 1 world, 2 ui (2D, "UI" bus), 3 monsters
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
	# giant monsters (scripts/audio/sounds_monster.gd). Loud and deep: heard from far, with far versions.
	"roar_ape": [3, 1, 8000, 0.0, 3000.0, 60.0, 2200.0, "far_roar_ape", 0.0],
	"roar_lizard": [3, 1, 16000, 0.0, 3000.0, 60.0, 2400.0, "far_roar_lizard", 0.0],
	"roar_worm": [3, 1, 8000, 0.0, 3000.0, 60.0, 2000.0, "far_roar_worm", 0.0],
	"roar_moth": [3, 1, 16000, -1.0, 3000.0, 60.0, 3000.0, "far_roar_moth", 0.0],
	"roar_golem": [3, 1, 11025, 0.0, 3000.0, 60.0, 2200.0, "far_roar_golem", 0.0],
	"far_roar_ape": [3, 1, 4000, -4.0, 3500.0, 80.0, 1500.0, "", 0.0],
	"far_roar_lizard": [3, 1, 4000, -4.0, 3500.0, 80.0, 1500.0, "", 0.0],
	"far_roar_worm": [3, 1, 4000, -4.0, 3500.0, 80.0, 1500.0, "", 0.0],
	"far_roar_moth": [3, 1, 4000, -5.0, 3500.0, 80.0, 1500.0, "", 0.0],
	"far_roar_golem": [3, 1, 4000, -4.0, 3500.0, 80.0, 1500.0, "", 0.0],
	"monster_hurt": [3, 2, 11025, -4.0, 1200.0, 40.0, 2500.0, "", 0.0],
	"monster_death": [3, 1, 8000, 0.0, 3000.0, 60.0, 2000.0, "", 0.0],
	"monster_step": [3, 2, 11025, -2.0, 1500.0, 35.0, 1800.0, "far_monster_step", 0.0],
	"far_monster_step": [3, 1, 5000, -3.0, 2500.0, 50.0, 1200.0, "", 0.0],
	"monster_whoosh": [3, 1, 11025, -5.0, 400.0, 15.0, 3500.0, "", 0.0],
	"monster_slam": [3, 1, 11025, -1.0, 2000.0, 40.0, 1800.0, "far_monster_slam", 0.0],
	"far_monster_slam": [3, 1, 5000, -2.0, 3000.0, 60.0, 1200.0, "", 0.0],
	"rock_throw": [3, 1, 16000, -5.0, 500.0, 20.0, 3000.0, "", 0.0],
	"rock_smash": [3, 1, 11025, -2.0, 1500.0, 30.0, 2200.0, "far_rock_smash", 0.0],
	"far_rock_smash": [3, 1, 5000, -3.0, 2500.0, 50.0, 1200.0, "", 0.0],
	"fire_breath": [3, 1, 11025, -4.0, 1000.0, 25.0, 3000.0, "", 0.0],
	"wing_beat": [3, 1, 11025, -3.0, 700.0, 25.0, 2000.0, "", 0.0],
	"burrow_rumble": [3, 1, 8000, -3.0, 1200.0, 30.0, 1500.0, "", 0.0],
	"monster_emerge": [3, 1, 11025, -1.0, 2500.0, 50.0, 2000.0, "far_monster_emerge", 0.0],
	"far_monster_emerge": [3, 1, 5000, -2.0, 3500.0, 70.0, 1200.0, "", 0.0],
	"spit": [3, 1, 16000, -5.0, 400.0, 10.0, 4000.0, "", 0.0],
	"dust_cloud": [3, 1, 16000, -7.0, 400.0, 15.0, 5000.0, "", 0.0],
	"shake_warning": [3, 1, 8000, -2.0, 300.0, 20.0, 3000.0, "", 0.0],
	# the goats (Goat War Front)
	"goat_bleat": [3, 4, 22050, -7.0, 320.0, 6.0, 4500.0, "", 0.35],
	"goat_baah": [3, 3, 22050, -3.0, 480.0, 9.0, 4000.0, "", 0.5],
	"goat_hurt": [3, 3, 22050, -6.0, 260.0, 6.0, 4500.0, "", 0.15],
	"goat_death": [3, 2, 22050, -5.0, 320.0, 6.0, 4500.0, "", 0.15],
	"goat_horn": [3, 1, 22050, -1.0, 1000.0, 18.0, 3000.0, "", 2.0],
	"headbutt": [3, 2, 22050, -3.0, 220.0, 5.0, 5000.0, "", 0.08],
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
## Loops for loop3d (a one-shot play of these would never stop, so play2d/play3d refuse them).
const LOOP3D := {"fire_breath": true, "burrow_rumble": true}
const LOOPS_MAX := 16
const LOOP_ALIVE := 0.25          # s: a loop whose loop3d calls stopped this long ago starts to fade
const LOOP_FADE := 0.3            # s: fade out
const LOOP_FADE_IN := 0.06        # s
const NO_DELAY := {"crack": true}   # the bullet's own shock wave: it is already here

signal radio_started(voice_id: int, text: String, length: float)   ## a radio call starts playing now
signal radio_finished(voice_id: int, text: String)                 ## ... and has ended (squelch tail included)
signal radio_dropped(voice_id: int, text: String)                  ## a waiting call was dropped (queue full)

## Timing, for the test scene: microseconds.
var startup_usec := 0       # main-thread time spent in _ready
var prewarm_usec := 0       # wall time from _ready until every sound was built
var synth_usec := 0         # CPU time spent building sounds (all threads added up)
var music_menu_usec := 0    # wall time from _ready until the menu music was built
var music_usec := 0         # wall time from _ready until all the music was built
var music_synth_usec := 0   # CPU time spent building music (all threads)
var stats := {"played": 0, "far_skipped": 0, "quiet_skipped": 0, "stolen": 0, "busy_skipped": 0, "delayed": 0,
	"queue_full": 0, "too_soon": 0, "built_on_demand": 0, "radio_played": 0, "radio_dropped": 0, "stings": 0}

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
var _loops := {}                      # key -> {player, base_db, gain, until (game clock)}: loop3d voices
var _loop_holder: Node3D

# music
var _m_task := -1
var _m_jobs: Array = []               # [key, stem]
var _m_parts := {}                    # key -> Array of stems being filled
var _m_left := {}                     # key -> stems still to build
var _m_cache := {}                    # key -> AudioStreamWAV
var _m_slots: Array = []              # two players for crossfades: {player, kind, gain, target, rate}
var _m_kind := ""                     # the piece asked for ("" = none)
var _m_fade := 1.5                    # crossfade time for the next start
var _m_want := 0.0                    # intensity asked for
var _m_int := 0.0                     # intensity now (smoothed)
var _m_duck := 0.0                    # dB now (smoothed)
var _m_sting: AudioStreamPlayer
var _m_sting_until := 0.0
var _m_sting_duck := 0.0
var _m_volume := 0.6

# radio
var _r_player: AudioStreamPlayer
var _r_queue: Array = []              # radio_voice jobs waiting their turn (rendering in the background)
var _r_now: RefCounted = null         # the call playing
var _r_now_end := 0.0                 # game clock when it ends
var _r_free_at := 0.0                 # game clock when the next call may start
var _r_orphans: Array = []            # dropped calls whose render task still has to be waited for


func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	_t_ready = t0
	process_mode = Node.PROCESS_MODE_ALWAYS
	S.init_noise()
	_setup_buses()
	if Settings.has_arg("mute"):
		AudioServer.set_bus_mute(0, true)        # --mute: test copies stay quiet while someone's around
	_make_voices()
	_make_music_players()
	_load_recordings()
	_plan_jobs()
	# high priority: low-priority tasks may only use a third of the threads
	_task = WorkerThreadPool.add_group_task(_prewarm_one, _jobs.size(), -1, true, "Sfx: build sounds")
	# the music after them, low priority: it never holds up the game's own background work
	_plan_music()
	_m_task = WorkerThreadPool.add_group_task(_music_one, _m_jobs.size(), -1, false, "Sfx: build music")
	var st := get_node_or_null(^"/root/Settings")
	var mv: Variant = st.get("music_volume") if st else null
	set_music_volume(float(mv) if (mv is float or mv is int) else 0.6)
	startup_usec = Time.get_ticks_usec() - t0


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
	if _m_task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_m_task)
		_m_task = -1
	for job: RefCounted in _r_queue + _r_orphans:
		if int(job.get("task")) >= 0:
			WorkerThreadPool.wait_for_task_completion(int(job.get("task")))
			job.set("task", -1)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop_all()


# ------------------------------------------------------------------ the API

## A one-shot sound at a place in the world.
func play3d(sound: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var d := _def(sound)
	if d.is_empty() or not pos.is_finite():
		return
	if LOOP3D.has(sound):
		_warn_once("loop:" + sound, "Sfx.play3d(): \"%s\" is a loop: use Sfx.loop3d() (ignored)" % sound)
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
	if LOOP3D.has(sound):
		_warn_once("loop:" + sound, "Sfx.play2d(): \"%s\" is a loop: use Sfx.loop3d() (ignored)" % sound)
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


## A looping sound at a place (see the header): starts the voice `key` playing `sound`, or keeps the existing one
## alive and moves it to `pos`. Call it every frame (or at least every 0.25 s of game time) while it should be heard.
func loop3d(key: String, sound: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not pos.is_finite():
		return
	var d := _def(sound)
	if d.is_empty():
		return
	if not LOOP3D.has(sound):
		_warn_once("notloop:" + sound, "Sfx.loop3d(): \"%s\" is not a loop sound (ignored)" % sound)
		return
	volume_db = 0.0 if is_nan(volume_db) else volume_db
	pitch = 1.0 if is_nan(pitch) or pitch <= 0.0 else clampf(pitch, 0.25, 4.0)
	var e: Dictionary = _loops.get(key, {})
	if e.is_empty():
		var lp: Variant = _listener()
		var dist := 0.0 if lp == null else pos.distance_to(lp)
		if dist > float(d[MAXD]):
			stats["far_skipped"] += 1
			return
		if _loops.size() >= LOOPS_MAX:
			_warn_once("loops_max", "Sfx.loop3d(): more than %d loops at once (new ones ignored)" % LOOPS_MAX)
			return
		var streams := _streams(sound)
		if streams.is_empty():
			return
		var p := AudioStreamPlayer3D.new()
		p.name = "Loop_" + key.validate_node_name()
		p.bus = &"SFX"
		p.attenuation_filter_db = -30.0
		p.panning_strength = 1.0
		p.unit_size = float(d[UNIT])
		p.max_distance = float(d[MAXD])
		p.attenuation_filter_cutoff_hz = d[CUT]
		p.stream = streams[0]
		p.volume_db = -60.0
		_loop_holder.add_child(p)
		p.global_position = pos
		p.play()
		e = {"player": p, "base_db": 0.0, "gain": 0.0, "until": 0.0, "dying": false}
		_loops[key] = e
		stats["played"] += 1
	var pl: AudioStreamPlayer3D = e["player"]
	var vol := float(d[DB]) + volume_db
	pl.global_position = pos
	pl.pitch_scale = pitch
	pl.max_db = clampf(vol, -24.0, 0.0)
	e["base_db"] = vol
	e["until"] = _clock + LOOP_ALIVE
	e["dying"] = false


## Fades out one loop now.
func stop_loop(key: String) -> void:
	if _loops.has(key):
		(_loops[key] as Dictionary)["dying"] = true


## Fades in, holds and fades out the loop3d voices (game clock: they wait while the game is paused).
func _loops_tick(delta: float) -> void:
	for key: String in _loops.keys():
		var e: Dictionary = _loops[key]
		var p: AudioStreamPlayer3D = e["player"]
		if not is_instance_valid(p):
			_loops.erase(key)
			continue
		var dying: bool = e["dying"] or _clock > float(e["until"])
		var g: float = e["gain"]
		if dying:
			g -= delta / LOOP_FADE
			if g <= 0.0:
				p.stop()
				p.queue_free()
				_loops.erase(key)
				continue
		else:
			g = minf(1.0, g + delta / LOOP_FADE_IN)
		e["gain"] = g
		p.volume_db = float(e["base_db"]) + linear_to_db(maxf(g, 0.0001))


func _free_loops() -> void:
	for key: String in _loops.keys():
		var p: AudioStreamPlayer3D = (_loops[key] as Dictionary)["player"]
		if is_instance_valid(p):
			p.stop()
			p.queue_free()
	_loops.clear()


## Stops a held 2D sound at once (lock_tone, locking, missile_warning).
func stop2d(sound: String) -> void:
	if _holds.has(sound):
		(_holds[sound] as AudioStreamPlayer).stop()
		_hold_until.erase(sound)


## Stops every sound now: all voices, held 2D sounds, loop3d loops, sounds still travelling, every engine made by engine(), the
## music (music_play starts it again) and the radio (calls waiting are dropped).
## Godot reports sounds still playing at the moment the game quits as "leaked" objects, so call this about 0.1 s
## before get_tree().quit() (closing the window calls it by itself).
func stop_all() -> void:
	music_stop(0.0)
	radio_stop()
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
	_free_loops()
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


# ------------------------------------------------------------------ music

## Plays "menu" or "battle". Asking for the piece already playing does nothing; another piece crossfades (1.5 s).
## Music that hasn't been built yet (the first second or two after start) starts, fading in, as soon as it is.
func music_play(kind: String) -> void:
	if not MUSIC.PIECES.has(kind):
		_warn_once("music:" + kind, "Sfx.music_play(): unknown music \"%s\" (menu, battle)" % kind)
		return
	if kind == _m_kind:
		return
	_m_kind = kind
	_m_fade = 1.5
	for s: Dictionary in _m_slots:
		if s["kind"] == kind and (s["player"] as AudioStreamPlayer).playing:
			s["target"] = 1.0               # it was fading out: bring it back
			s["rate"] = 1.0 / _m_fade
		else:
			s["target"] = 0.0
			s["rate"] = 1.0 / _m_fade


## Fades the music out over `fade` seconds (0 = at once) and stops it.
func music_stop(fade: float = 1.5) -> void:
	_m_kind = ""
	for s: Dictionary in _m_slots:
		s["target"] = 0.0
		if is_nan(fade) or fade <= 0.0:
			s["gain"] = 0.0
			(s["player"] as AudioStreamPlayer).stop()
		else:
			s["rate"] = 1.0 / fade


## How much is going on, 0..1 (battle music): 0 = a tense bed (drone, far rumble, ticking), 0.5 = + a driving
## string ostinato and bass, 1 = + war drums and brass. Call a few times a second; it is smoothed here.
func music_intensity(x: float) -> void:
	if not is_nan(x):
		_m_want = clampf(x, 0.0, 1.0)


## A short piece over the music: "victory", "defeat" or "capture". The music dips under it and comes back.
## (They are in the music's key; use them instead of play2d("victory"/"defeat"/"capture") while music plays.)
func music_sting(kind: String) -> void:
	if not STING_DUCK.has(kind):
		_warn_once("sting:" + kind, "Sfx.music_sting(): unknown sting \"%s\" (victory, defeat, capture)" % kind)
		return
	var key := "sting/" + kind
	_mutex.lock()
	var w: AudioStreamWAV = _m_cache.get(key)
	_mutex.unlock()
	if w == null:
		stats["built_on_demand"] += 1
		w = S.to_wav(raw_music(key), MUSIC.RATE)
		_mutex.lock()
		_m_cache[key] = w
		_mutex.unlock()
	_m_sting.stream = w
	_m_sting.volume_db = STING_DB
	_m_sting.play()
	_m_sting_until = _now() + w.get_length()
	_m_sting_duck = float(STING_DUCK[kind])
	stats["stings"] += 1


## Music volume 0..1 (the "Music" bus; Settings.music_volume is read at start).
func set_music_volume(x: float) -> void:
	_m_volume = clampf(x, 0.0, 1.0) if not is_nan(x) else 0.6
	var bus := AudioServer.get_bus_index(&"Music")
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(_m_volume, 0.0001)))
		AudioServer.set_bus_mute(bus, _m_volume < 0.001)


## True when all the music (pieces and stings) has been built.
func music_is_ready() -> bool:
	return _m_task < 0


## What the music is doing (for tests and probes).
func music_state() -> Dictionary:
	var slots: Array = []
	for s: Dictionary in _m_slots:
		var p: AudioStreamPlayer = s["player"]
		var layers: Array = []
		var sync := p.stream as AudioStreamSynchronized
		if sync:
			for i in sync.stream_count:
				layers.append(snappedf(sync.get_sync_stream_volume(i), 0.1))
		slots.append({"kind": s["kind"], "playing": p.playing, "gain": snappedf(s["gain"], 0.01),
			"volume_db": snappedf(p.volume_db, 0.1), "layers_db": layers})
	return {"kind": _m_kind, "intensity": snappedf(_m_int, 0.01), "asked": _m_want, "duck_db": snappedf(_m_duck, 0.1),
		"sting": _m_sting.playing, "volume": _m_volume, "slots": slots}


## The finished samples of a music key (MUSIC.KEYS), built now on this thread (for the test scene).
func raw_music(key: String) -> PackedFloat32Array:
	var stems: Array = []
	for i in MUSIC.stem_count(key):
		stems.append(MUSIC.render_stem(key, i, _rng("mus:" + key, i)))
	return MUSIC.finish(key, stems)


# ------------------------------------------------------------------ radio

## A soldier saying `text` over the radio: a squelch, made-up words that follow the text (length, rhythm, "?" and
## "!"), the squelch tail. voice_id picks the voice (the same id always sounds the same); urgency 0..1 = faster,
## higher, more strained. Calls never overlap: they wait their turn (3 at most; when full, the oldest waiting call
## below urgency 0.7 is dropped, or this one if it is calm and all the others are urgent).
## Returns the seconds from now until this call has finished (waiting + its own length), 0 if dropped at once.
## radio_started / radio_finished tell exactly when it plays.
func radio(voice_id: int, text: String, urgency: float = 0.5) -> float:
	urgency = 0.5 if is_nan(urgency) else clampf(urgency, 0.0, 1.0)
	text = text.strip_edges().substr(0, 240)
	if text == "":
		return 0.0
	if _r_queue.size() >= RADIO_WAITING:
		var drop := -1
		for i in _r_queue.size():
			if float(_r_queue[i].get("urgency")) < RADIO_CALM:
				drop = i
				break
		if drop < 0:
			if urgency < RADIO_CALM:
				stats["radio_dropped"] += 1
				radio_dropped.emit(voice_id, text)
				return 0.0
			drop = 0
		_radio_drop(drop)
	var job: RefCounted = RADIO.new()
	job.call("plan", voice_id, text, urgency, randi())
	var wait := maxf(0.0, _r_free_at - _clock)          # the call playing, and the quiet after it
	if _r_now == null:
		wait = maxf(wait, RADIO_RENDER)                   # the first call starts once it is rendered
	for q: RefCounted in _r_queue:
		wait += float(q.get("length")) + RADIO_GAP
	_r_queue.append(job)
	_radio_render_ahead()
	return wait + float(job.get("length"))


## Stops the call playing and drops every call waiting (no signals).
func radio_stop() -> void:
	if _r_player:
		_r_player.stop()
	_r_now = null
	_r_free_at = _clock
	for job: RefCounted in _r_queue:
		if int(job.get("task")) >= 0:
			_r_orphans.append(job)
	_r_queue.clear()


## True while a call is playing or waiting.
func radio_busy() -> bool:
	return _r_now != null or not _r_queue.is_empty()


## The next two calls are rendered (or rendering) in the background; later ones wait, so calls dropped from a full
## queue usually cost nothing.
func _radio_render_ahead() -> void:
	for i in mini(2, _r_queue.size()):
		var job: RefCounted = _r_queue[i]
		if int(job.get("task")) < 0 and job.get("wav") == null:
			job.set("task", WorkerThreadPool.add_task(Callable(job, "render"), true, "Sfx: radio voice"))


func _radio_drop(i: int) -> void:
	var job: RefCounted = _r_queue[i]
	_r_queue.remove_at(i)
	if int(job.get("task")) >= 0:
		_r_orphans.append(job)
	stats["radio_dropped"] += 1
	radio_dropped.emit(int(job.get("voice")), str(job.get("text")))


## Every frame the game runs (the radio pauses with the game).
func _radio_tick() -> void:
	for i in range(_r_orphans.size() - 1, -1, -1):
		var o: RefCounted = _r_orphans[i]
		var id := int(o.get("task"))
		if id < 0 or WorkerThreadPool.is_task_completed(id):
			if id >= 0:
				WorkerThreadPool.wait_for_task_completion(id)
			_r_orphans.remove_at(i)
	if _r_now != null and _clock >= _r_now_end:
		var done := _r_now
		_r_now = null
		radio_finished.emit(int(done.get("voice")), str(done.get("text")))
	if _r_now != null or _clock < _r_free_at or _r_queue.is_empty():
		return
	_radio_render_ahead()
	var job: RefCounted = _r_queue[0]
	var id := int(job.get("task"))
	if id >= 0:
		if not WorkerThreadPool.is_task_completed(id):
			return                          # still rendering (a few ms): next frame
		WorkerThreadPool.wait_for_task_completion(id)
		job.set("task", -1)
	_r_queue.pop_front()
	_radio_render_ahead()
	var w: AudioStreamWAV = job.get("wav")
	if w == null:
		return
	_r_player.stream = w
	_r_player.volume_db = RADIO_DB
	_r_player.play()
	_r_now = job
	var length := float(job.get("length"))
	_r_now_end = _clock + length
	_r_free_at = _r_now_end + RADIO_GAP
	stats["radio_played"] += 1
	radio_started.emit(int(job.get("voice")), str(job.get("text")), length)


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
		3:
			return MONSTER.make(sound, variant, d[RATE], rng)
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
	if _m_task >= 0 and WorkerThreadPool.is_group_task_completed(_m_task):
		WorkerThreadPool.wait_for_group_task_completion(_m_task)
		_m_task = -1
		music_usec = Time.get_ticks_usec() - _t_ready
	var now := _now()
	for sound: String in _hold_until.keys():
		if now > float(_hold_until[sound]):
			(_holds[sound] as AudioStreamPlayer).stop()
			_hold_until.erase(sound)
	_music_tick(delta, now)          # music goes on in the pause menu
	if get_tree().paused:
		return
	_clock += delta
	_loops_tick(delta)
	_radio_tick()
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
	return S.to_wav(raw(key, i), d[RATE], HOLD.has(key) or LOOP3D.has(key))


func _count(key: String) -> int:
	if key.begins_with("eng:"):
		return (ENGINES.KINDS[key.substr(4)]["layers"] as Array).size()
	return int((SOUNDS[key] as Array)[VARS])


## Every variant of every sound as its own job, the biggest first, so no thread is left with a long one at the end.
func _load_recordings() -> void:
	for key: String in RECORDINGS:
		var got: Array = []
		for f: String in RECORDINGS[key]:
			var path := RECORDINGS_DIR + key + "/" + f
			if ResourceLoader.exists(path):
				var st = load(path)
				if st is AudioStreamWAV:
					got.append(st)
		if not got.is_empty():
			_cache[key] = got
		if OS.get_cmdline_user_args().has("--probe"):
			print("SFX %s: %d recordings, %.1f s in all" % [key, got.size(), got.reduce(func(t, st): return t + st.get_length(), 0.0)])


func _plan_jobs() -> void:
	var keys: Array[String] = []
	for kind: String in ENGINES.KINDS:
		keys.append("eng:" + kind)
	for k: String in SOUNDS:
		if not _cache.has(k):           # (recorded sounds are already loaded)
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
	return float(d[RATE]) * (2.5 if int(d[LIB]) == 1 or int(d[LIB]) == 3 else 1.0)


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


# ------------------------------------------------------------------ music: playing

## Every frame (paused too): start the piece asked for once it is built, fade the players, set the battle layers
## from the smoothed intensity, duck under stings and radio calls.
func _music_tick(delta: float, now: float) -> void:
	if _m_kind != "" and not _music_on(_m_kind) and _music_built(_m_kind):
		_music_start(_m_kind)
	# intensity: up in about a second, down in about four
	var tc := 1.0 if _m_want > _m_int else 4.0
	_m_int += (_m_want - _m_int) * (1.0 - exp(-delta / tc))
	var duck := 0.0
	if now < _m_sting_until:
		duck = _m_sting_duck
	if _r_now != null:
		duck = minf(duck, RADIO_DUCK_DB)
	_m_duck += (duck - _m_duck) * (1.0 - exp(-delta / (0.12 if duck < _m_duck else 0.5)))
	var mix := MUSIC.battle_mix(_m_int)
	for s: Dictionary in _m_slots:
		var p: AudioStreamPlayer = s["player"]
		if not p.playing:
			continue
		var g: float = s["gain"]
		var tg: float = s["target"]
		if g < tg:
			g = minf(tg, g + float(s["rate"]) * delta)
		elif g > tg:
			g = maxf(tg, g - float(s["rate"]) * delta)
		s["gain"] = g
		if g <= 0.0 and tg <= 0.0:
			p.stop()
			p.stream = null
			continue
		p.volume_db = MUSIC_DB + _m_duck + linear_to_db(maxf(g * g * (3.0 - 2.0 * g), 0.00001))
		var sync := p.stream as AudioStreamSynchronized
		if sync and s["kind"] == "battle":
			for i in mini(sync.stream_count, mix.size()):
				sync.set_sync_stream_volume(i, linear_to_db(maxf(mix[i], 0.0001)))


func _music_on(kind: String) -> bool:
	for s: Dictionary in _m_slots:
		if s["kind"] == kind and float(s["target"]) > 0.0 and (s["player"] as AudioStreamPlayer).playing:
			return true
	return false


func _music_built(kind: String) -> bool:
	_mutex.lock()
	var ok := true
	for key: String in MUSIC.PIECES[kind]:
		if not _m_cache.has(key):
			ok = false
	_mutex.unlock()
	return ok


## Starts a piece in the quieter player (the other one may still be fading out). All its layers are in one
## AudioStreamSynchronized, so they start on the same sample and stay together.
func _music_start(kind: String) -> void:
	var slot: Dictionary = _m_slots[0]
	for s: Dictionary in _m_slots:
		if not (s["player"] as AudioStreamPlayer).playing:
			slot = s
			break
		if float(s["gain"]) < float(slot["gain"]):
			slot = s
	var keys: Array = MUSIC.PIECES[kind]
	var sync := AudioStreamSynchronized.new()
	sync.stream_count = keys.size()
	var mix := MUSIC.battle_mix(_m_int)
	_mutex.lock()
	for i in keys.size():
		sync.set_sync_stream(i, _m_cache[keys[i]])
		sync.set_sync_stream_volume(i, linear_to_db(maxf(mix[i], 0.0001)) if kind == "battle" else 0.0)
	_mutex.unlock()
	var fading_in_from_silence := true
	for s: Dictionary in _m_slots:
		if s != slot and (s["player"] as AudioStreamPlayer).playing and float(s["gain"]) > 0.05:
			fading_in_from_silence = false
	var p: AudioStreamPlayer = slot["player"]
	p.stop()
	p.stream = sync
	p.volume_db = -80.0
	slot["kind"] = kind
	slot["gain"] = 0.0
	slot["target"] = 1.0
	slot["rate"] = 1.0 / (MUSIC_FADE_IN if fading_in_from_silence else _m_fade)
	p.play()


# ------------------------------------------------------------------ music: building

## One job per stem (instrument part) of every music key: the menu first, then the stings, then the battle layers
## (biggest first).
func _plan_music() -> void:
	var keys: Array = MUSIC.KEYS.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return MUSIC.cost(a) > MUSIC.cost(b))
	for k: String in keys:
		var n := MUSIC.stem_count(k)
		var parts: Array = []
		parts.resize(n)
		_m_parts[k] = parts
		_m_left[k] = n
		for i in n:
			_m_jobs.append([k, i])


## One background job: one stem. The last stem of a key adds them up and publishes the finished stream.
func _music_one(i: int) -> void:
	var job: Array = _m_jobs[i]
	var key: String = job[0]
	var stem: int = job[1]
	var t0 := Time.get_ticks_usec()
	var b := MUSIC.render_stem(key, stem, _rng("mus:" + key, stem))
	_mutex.lock()
	var parts: Array = _m_parts[key]
	parts[stem] = b
	_m_left[key] = int(_m_left[key]) - 1
	var last := int(_m_left[key]) == 0
	_mutex.unlock()
	var w: AudioStreamWAV = null
	if last:
		w = S.to_wav(MUSIC.finish(key, parts), MUSIC.RATE, MUSIC.is_loop(key))
	var dt := Time.get_ticks_usec() - t0
	_mutex.lock()
	music_synth_usec += dt
	if w != null:
		if not _m_cache.has(key):
			_m_cache[key] = w
		_m_parts[key] = []
		if key == "menu/main":
			music_menu_usec = Time.get_ticks_usec() - _t_ready
	_mutex.unlock()


# ------------------------------------------------------------------ set-up

func _make_voices() -> void:
	var holder := Node3D.new()
	holder.name = "Voices3D"
	holder.process_mode = Node.PROCESS_MODE_PAUSABLE     # world sounds pause with the game
	add_child(holder)
	_loop_holder = Node3D.new()
	_loop_holder.name = "Loops3D"
	_loop_holder.process_mode = Node.PROCESS_MODE_PAUSABLE    # loops pause with the game too
	add_child(_loop_holder)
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


func _make_music_players() -> void:
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.name = "Music%d" % i
		p.bus = &"Music"
		p.process_mode = Node.PROCESS_MODE_ALWAYS       # music goes on in the pause menu
		add_child(p)
		_m_slots.append({"player": p, "kind": "", "gain": 0.0, "target": 0.0, "rate": 1.0})
	_m_sting = AudioStreamPlayer.new()
	_m_sting.name = "MusicSting"
	_m_sting.bus = &"Music"
	_m_sting.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_m_sting)
	_r_player = AudioStreamPlayer.new()
	_r_player.name = "Radio"
	_r_player.bus = &"UI"
	_r_player.process_mode = Node.PROCESS_MODE_PAUSABLE  # the radio waits while the game is paused
	add_child(_r_player)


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
	if AudioServer.get_bus_index(&"Music") < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, "Music")
		AudioServer.set_bus_send(i, &"Master")
		var rev := AudioEffectReverb.new()       # a hall around the (mono) music: space and width
		rev.predelay_msec = 40.0
		rev.predelay_feedback = 0.2
		rev.room_size = 0.8
		rev.damping = 0.5
		rev.spread = 1.0
		rev.hipass = 0.2
		rev.dry = 1.0
		rev.wet = 0.22
		AudioServer.add_bus_effect(i, rev)


func _has_effect(bus: int, cls: String) -> bool:
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i).is_class(cls):
			return true
	return false
