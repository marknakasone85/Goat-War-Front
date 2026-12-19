extends Node
## Controls, options and command-line flags (for testing).
## Flags go after "--" on the command line, e.g.  godot --path . -- --solo --map=dunes --vehicle=mbt

const SAVE_PATH := "user://settings.cfg"

var mouse_sensitivity := 0.0025
var invert_y := false
var master_volume := 0.85
var music_volume := 0.6
var quality := 2          # 0 low, 1 high, 2 ultra
var fov := 70.0
var show_help := true     # the controls bar and tips (H hides them)
var difficulty := "normal"   # the last easy / normal / hard picked in the menu
var blood := true          # red hits on soldiers and goats (off: grey dust, like part 1)
var radio_english := true # the radio speaks real English with the computer's own voices (when it has some)
var args := {}


func _ready() -> void:
	_parse_args()
	_setup_inputs()
	if not apple_gpu():
		# a laptop with no graphics card of its own starts on Low (it used to start on High, and crawl)
		quality = 0 if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU else 1
	_load()
	if has_arg("quality"):
		quality = clampi(int(arg("quality")), 0, 2)
	apply_audio()
	if has_arg("exit-after"):
		get_tree().create_timer(float(arg("exit-after")), true, false, true).timeout.connect(quit_game)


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
	c.set_value("controls", "show_help", show_help)
	c.set_value("audio", "radio_english", radio_english)
	c.set_value("video", "blood", blood)
	c.set_value("game", "difficulty", difficulty)
	c.save(SAVE_PATH)


func apply_audio() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))
