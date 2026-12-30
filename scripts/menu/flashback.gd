extends "res://scripts/menu/intro.gd"
## The flash back to the farm in the Grand Billy's last blow (2.3.0, the owner: "you just play that flash of the goats
## headbutting the kids, and then you see the soldier headbutting the Grand Billy, and then it's over"). It's the opening's own
## BONK! scene, played live in a small world of its own (a SubViewport); finale_show.gd shows its picture over the battle.
##   var fb = Flashback.make(parent)      # builds it, still and dark (in the challenge's white flash)
##   fb.play()                            # from the goats' charge; `fb.picture` is what it looks like
##   fb.stop()

const Stub := preload("res://scripts/battle/fx_stub.gd")

var view: SubViewport
var picture: ViewportTexture


static func make(parent: Node) -> Node:
	var v := SubViewport.new()
	v.own_world_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_ONCE          # one picture now: its first one takes a moment
	var sz := parent.get_viewport().get_visible_rect().size
	v.size = Vector2i(sz * minf(1.0, 1280.0 / maxf(1.0, sz.x)))
	v.size_2d_override = Vector2i(sz)
	v.size_2d_override_stretch = true
	Settings.apply_render_scale(v)
	parent.add_child(v)
	var fb = load("res://scripts/menu/flashback.gd").new()
	fb.view = v
	v.add_child(fb)
	fb.picture = v.get_texture()
	return fb


func _ready() -> void:
	shots = [["bonk", 2.8, "farm", "day", []]]
	places = ["farm"]
	lights = ["day"]
	# (the battle's level may have a sky of its own: the farm doesn't)
	var was: Dictionary = Look.sky_override
	Look.sky_override = {}
	_make_ui()
	for b: Control in _bars:
		b.visible = false
	_head.visible = false
	_black.visible = false
	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 3000
	add_child(cam)
	cam.current = true
	_make_world()
	_make_farm()
	Look.sky_override = was
	# an old memory: the colours have faded
	var env: Environment = _airs["day"]
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.45
	env.adjustment_brightness = 1.12
	env.adjustment_contrast = 1.05
	_go(0)
	_do_bonk(0.0)


func _make_fx() -> Node3D:
	return Stub.new()          # (the battle has the real one; a second would cost a lot)


func _exit_tree() -> void:
	pass


func _input(_e: InputEvent) -> void:
	pass


func play() -> void:
	_on = true
	_go(0)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func stop() -> void:
	_on = false
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(dt: float) -> void:
	if not _on:
		return
	dt = minf(dt, 0.05)
	_age += dt
	_t += dt
	_act += dt * _rate
	_do_bonk(dt)
	_update_pops(dt)


## The sounds are the battle's (this small world has no ears).
func _sfx(sound: String, db := 0.0, pitch := 1.0) -> void:
	Sfx.play2d(sound, db - 3.0, pitch)
