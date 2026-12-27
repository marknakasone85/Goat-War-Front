extends Node
## Controls, options and command-line flags (for testing).
## Flags go after "--" on the command line, e.g.  godot --path . -- --solo --map=dunes --vehicle=mbt

const SAVE_PATH := "user://settings.cfg"

var mouse_sensitivity := 0.0025
var invert_y := false
var master_volume := 0.85
var music_volume := 0.6
var quality := 1          # 0 low, 1 high, 2 ultra
var fov := 70.0
var fullscreen := false    # fill the whole screen (Settings page, or F11 on a PC)
var fps_limit := 0         # frames a second at most: 0 = the screen's own speed, 60, or 30 (cooler, a longer battery)
var show_help := true     # the controls bar and tips (H hides them)
var difficulty := "normal"   # the last easy / normal / hard picked in the menu
var blood := true          # red hits on soldiers and goats (off: grey dust, like part 1)
var radio_english := true # the radio speaks real English with the computer's own voices (when it has some)
var args := {}


func _ready() -> void:
	_parse_args()
	_setup_inputs()
	# Macs start on High (2.1.7; it was Ultra, about 25 frames a second in a battle on an M3 Air). A laptop with no graphics
	# card of its own starts on Low. A setting that was saved before stays as it is.
	if not apple_gpu() and RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		quality = 0
	_load()
	if has_arg("quality"):
		quality = clampi(int(arg("quality")), 0, 2)
	apply_audio()
	apply_video()
	if has_arg("video-test"):
		_video_test()
	if has_arg("list-graphics") and ResourceLoader.exists("res://scripts/dev/shader_list.gd"):
		add_child(load("res://scripts/dev/shader_list.gd").new())          # dev: write down everything that is drawn
	if has_arg("exit-after"):
		get_tree().create_timer(float(arg("exit-after")), true, false, true).timeout.connect(quit_game)


## The window and the frame limit. Test copies (anything started with flags) keep the window they were given.
func apply_video() -> void:
	if DisplayServer.get_name() == "headless" or (not args.is_empty() and not has_arg("video-test")):
		return
	var hz := DisplayServer.screen_get_refresh_rate()
	# a limit at the screen's own speed or above only makes the picture uneven: the screen already holds it there
	Engine.max_fps = 0 if fps_limit <= 0 or (hz > 0.0 and float(fps_limit) >= hz - 1.0) else fps_limit
	if fullscreen != is_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)


## How the 3D picture is drawn for the graphics setting (battle.gd, and get_ready.gd: it has to be the same there).
func apply_render_scale(vp: Viewport) -> void:
	var retina := DisplayServer.screen_get_scale() >= 1.5 or DisplayServer.window_get_size().y >= 1500
	var scale := 1.0
	match quality:
		2: scale = 0.8 if retina else 1.0
		1: scale = 0.7 if retina else 0.85
		_: scale = 0.6 if retina else 0.7
	if has_arg("render-scale"):
		scale = clampf(float(arg("render-scale")), 0.3, 1.0)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	vp.fsr_sharpness = 0.25
	# 2.0.12: sharper ground far away (16x on High / Ultra), textures picked for the screen's size and not the smaller
	# picture it's drawn at, and Low drops the costly edge smoothing (weak laptops; FXAA stays)
	vp.anisotropic_filtering_level = Viewport.ANISOTROPY_16X if quality >= 1 else Viewport.ANISOTROPY_4X
	vp.texture_mipmap_bias = clampf(log(scale) / log(2.0), -0.5, 0.0)
	# (2.1.7: High keeps only SMAA. Both together cost 3.5 ms more on an M3 Air and look nearly the same)
	vp.msaa_3d = Viewport.MSAA_2X if quality >= 2 else Viewport.MSAA_DISABLED
	# 2.0.13: SMAA on High / Ultra: it cleans up edges (gun barrels, the horizon) without blurring the whole picture
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if quality >= 1 and not has_arg("fxaa") else Viewport.SCREEN_SPACE_AA_FXAA


## --video-test: full screen on and off, then the frame limits (nothing is saved). VIDEOTEST lines; needs a window.
func _video_test() -> void:
	await get_tree().create_timer(3.0).timeout
	for on in [true, false]:
		fullscreen = on
		apply_video()
		await get_tree().create_timer(3.0).timeout
		print("VIDEOTEST full screen asked=%s is=%s %s" % [on, is_fullscreen(), "OK" if is_fullscreen() == on else "FAILED"])
	for f in [30, 60, 0]:
		fps_limit = f
		apply_video()
		await get_tree().create_timer(2.5).timeout
		var fps := Engine.get_frames_per_second()
		print("VIDEOTEST limit=%d max_fps=%d frames=%d %s" % [f, Engine.max_fps, int(fps), "OK" if f == 0 or fps <= f + 2 else "FAILED"])
	quit_game()


## The window as it is now (on a Mac the green button changes it too).
func is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	save()
	apply_video()


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F11:
		set_fullscreen(not is_fullscreen())


## Quit cleanly: sounds stopped first (sounds still playing at quit show up as leak warnings).
func quit_game() -> void:
	var sfx = get_node_or_null("/root/Sfx")
	if sfx and sfx.has_method("stop_all"):
		sfx.stop_all()
	await get_tree().create_timer(0.12, true, false, true).timeout
	get_tree().quit()


static func apple_gpu() -> bool:
	return "apple" in RenderingServer.get_video_adapter_name().to_lower()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = a
		if not s.begins_with("--"):
			continue
		s = s.substr(2)
		var eq := s.find("=")
		if eq >= 0:
			args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			args[s] = "1"


func has_arg(n: String) -> bool:
	return args.has(n)


func arg(n: String, fallback: String = "") -> String:
	return str(args.get(n, fallback))


# ---------------------------------------------------------------- controls
## Every action, its keys and buttons. Mouse buttons: 1 left, 2 right, 3 middle. Joy buttons use Godot's numbers.
const BINDINGS := {
	"forward": {"keys": [KEY_W, KEY_UP]},
	"back": {"keys": [KEY_S, KEY_DOWN]},
	"left": {"keys": [KEY_A, KEY_LEFT]},
	"right": {"keys": [KEY_D, KEY_RIGHT]},
	"nose_up": {"keys": [KEY_UP]},                                    # a jet's nose (everywhere else the arrows are W A S D)
	"nose_down": {"keys": [KEY_DOWN]},
	"up": {"keys": [KEY_SPACE], "joy": [JOY_BUTTON_A]},              # jump, helicopter up
	"down": {"keys": [KEY_SHIFT, KEY_CTRL]},                          # helicopter down (Shift is sprint on foot)
	"sprint": {"keys": [KEY_SHIFT], "joy": [JOY_BUTTON_LEFT_STICK]},
	"fire": {"mouse": [MOUSE_BUTTON_LEFT]},
	"zoom": {"mouse": [MOUSE_BUTTON_RIGHT], "keys": [KEY_Q], "joy": [JOY_BUTTON_LEFT_SHOULDER]},   # optics on / off (a press, not a hold: trackpads)
	"zoom_step": {"keys": [KEY_Z], "joy": [JOY_BUTTON_DPAD_UP]},          # the sight's magnification x3 / x6 / x10
	"weapon_next": {"mouse": [MOUSE_BUTTON_WHEEL_DOWN], "joy": [JOY_BUTTON_RIGHT_SHOULDER]},
	"weapon_prev": {"mouse": [MOUSE_BUTTON_WHEEL_UP]},
	"weapon1": {"keys": [KEY_1]},
	"weapon2": {"keys": [KEY_2]},
	"weapon3": {"keys": [KEY_3]},
	"weapon4": {"keys": [KEY_4]},
	"boom": {"keys": [KEY_B], "joy": [JOY_BUTTON_DPAD_DOWN]},          # last stand (hold) / set off your satchel charge
	"flares": {"keys": [KEY_F, KEY_X], "joy": [JOY_BUTTON_B]},
	"use": {"keys": [KEY_E], "joy": [JOY_BUTTON_Y]},
	"reload": {"keys": [KEY_R], "joy": [JOY_BUTTON_X]},
	"freelook": {"keys": [KEY_C, KEY_ALT]},
	"scoreboard": {"keys": [KEY_TAB], "joy": [JOY_BUTTON_BACK]},
	"map": {"keys": [KEY_M]},
	"menu": {"keys": [KEY_ESCAPE], "joy": [JOY_BUTTON_START]},
	"deploy": {"keys": [KEY_ENTER, KEY_KP_ENTER]},
	"help": {"keys": [KEY_H]},
	"unstuck": {"keys": [KEY_U]},
	"airdrop": {"keys": [KEY_G], "joy": [JOY_BUTTON_DPAD_LEFT]},      # call an ammo airdrop
}


func _setup_inputs() -> void:
	for action in BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		var b: Dictionary = BINDINGS[action]
		for k in b.get("keys", []):
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
		for m in b.get("mouse", []):
			var e := InputEventMouseButton.new()
			e.button_index = m
			InputMap.action_add_event(action, e)
		for j in b.get("joy", []):
			var e := InputEventJoypadButton.new()
			e.button_index = j
			InputMap.action_add_event(action, e)
	# controller sticks and triggers
	_axis("forward", JOY_AXIS_LEFT_Y, -1.0)
	_axis("back", JOY_AXIS_LEFT_Y, 1.0)
	_axis("left", JOY_AXIS_LEFT_X, -1.0)
	_axis("right", JOY_AXIS_LEFT_X, 1.0)
	_axis("fire", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis("zoom", JOY_AXIS_TRIGGER_LEFT, 1.0)
	# (the left trigger switches the optics on and off like Q)


func _axis(action: String, axis: int, dir: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = dir
	InputMap.action_add_event(action, e)


# ---------------------------------------------------------------- save / load
func _load() -> void:
	var c := ConfigFile.new()
	if c.load(SAVE_PATH) != OK:
		return
	mouse_sensitivity = float(c.get_value("controls", "mouse_sensitivity", mouse_sensitivity))
	invert_y = bool(c.get_value("controls", "invert_y", invert_y))
	master_volume = float(c.get_value("audio", "master", master_volume))
	music_volume = float(c.get_value("audio", "music", music_volume))
	quality = clampi(int(c.get_value("video", "quality", quality)), 0, 2)
	fov = float(c.get_value("video", "fov", fov))
	fullscreen = bool(c.get_value("video", "fullscreen", fullscreen))
	fps_limit = int(c.get_value("video", "fps_limit", fps_limit))
	if not fps_limit in [0, 30, 60]:
		fps_limit = 0
	show_help = bool(c.get_value("controls", "show_help", show_help))
	radio_english = bool(c.get_value("audio", "radio_english", radio_english))
	blood = bool(c.get_value("video", "blood", blood))
	difficulty = str(c.get_value("game", "difficulty", difficulty))
	if not difficulty in ["easy", "normal", "hard"]:
		difficulty = "normal"


func save() -> void:
	var c := ConfigFile.new()
	c.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	c.set_value("controls", "invert_y", invert_y)
	c.set_value("audio", "master", master_volume)
	c.set_value("audio", "music", music_volume)
	c.set_value("video", "quality", quality)
	c.set_value("video", "fov", fov)
	c.set_value("video", "fullscreen", fullscreen)
	c.set_value("video", "fps_limit", fps_limit)
	c.set_value("controls", "show_help", show_help)
	c.set_value("audio", "radio_english", radio_english)
	c.set_value("video", "blood", blood)
	c.set_value("game", "difficulty", difficulty)
	c.save(SAVE_PATH)


func apply_audio() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))
