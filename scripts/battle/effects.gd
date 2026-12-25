extends Node3D
## Every visual effect of the battle, made in code (no image files, nothing downloaded): explosions, impacts,
## smoke, fire, sparks, splashes, missile trails, muzzle flashes, track and tyre marks, dust and mud spray,
## engine exhaust and damage smoke, boat wakes, rotor wash, burning wrecks, flares and the tracer material.
##
##   const Effects := preload("res://scripts/battle/effects.gd")
##   var fx := Effects.new(); fx.name = "Effects"; add_child(fx)
##   fx.explosion(pos, normal, 3.0)          fx.impact(pos, normal, "mud", 0.5)
##
## Positions, normals and directions are in world space. size: 1.0 = a 40 mm grenade, 3.0 = a tank shell, 6.0 = a bomb.
## Surfaces: dirt, mud, grass, sand, snow, rock, concrete, metal, wood, water, soldier.
##
## How it stays fast: six long-lived GPUParticles3D pools (smoke, trail smoke, fire, sparks, flying bits, debris)
## are fed one particle at a time with emit_particle(). Their particle shaders (shaders/fx_*_process.gdshader)
## move, grow, cool and fade each particle from the settings packed into its emitted transform, so there are
## no per-effect nodes at all. Lights (12 + 6 for wrecks), decals (ring buffers) and vehicle emitters are pooled,
## small things far from the camera are skipped, and continuous emitters slow down when a pool is nearly full.

const Gen := preload("res://scripts/battle/effects_gen.gd")

const FLAGS := 31   # GPUParticles3D.EMIT_FLAG_POSITION | ROTATION_SCALE | VELOCITY | COLOR | CUSTOM

# The particle pools: index, how many particles each can hold, and the longest life a particle may have.
enum { PUFF, TRAIL, FIRE, SPARK, DROP, DEBRIS }
const POOL_SIZE := [8192, 8192, 2048, 3072, 4096, 1024]
const POOL_LIFE := [30.0, 12.0, 4.0, 4.0, 6.0, 9.0]
const POOL_PRIORITY := [1, 1, 3, 4, 2, 0]   # transparent draw order: after the world's water and glass

const MAX_LIGHTS := 12          # short flashes; the oldest is reused
const MAX_WRECK_LIGHTS := 6     # flickering fire light for the wrecks nearest the camera
const MAX_MARKS := 1500         # track and tyre marks (ring buffer)
const MAX_SCORCH := 64          # blast scorches and craters
const MAX_HOLES := 192          # small impact marks
const MAX_WRECKS := 16
const MAX_STREAMERS := 64       # burning debris and flares (moved here, they leave fire and smoke)
const MARK_LIFE := Vector2(150.0, 120.0)    # seconds at full strength, then seconds to fade away
const SCORCH_LIFE := Vector2(240.0, 120.0)
const HOLE_LIFE := Vector2(90.0, 60.0)
const MARK_VIEW := 220.0        # marks further than this from the camera are not laid (nobody would see them)
const DECAL_CULL := 0xFFFFF & ~0b110   # decals skip render layers 2 (vehicles) and 3 (soldiers)

## One wind for all smoke and dust (m/s). Smoke drifts and leans with it.
var wind := Vector3(2.5, 0.0, 1.2):
	set(v):
		wind = v
		_apply_wind()

## The map's biome (temperate, desert, jungle, snow, mountains, island): sets the dust of ground explosions
## and the colour of track marks. Impacts use their own surface.
var biome := "temperate":
	set(v):
		biome = v
		_apply_biome()

var _built := false
var _em: Array[GPUParticles3D] = []
var _pmat: Array[ShaderMaterial] = []
var _now := 0.0
var _q := 1.0                     # quality share (Settings.quality)
var _cam_pos := Vector3.ZERO
var _cam_fwd := Vector3.FORWARD
var _has_cam := false
var full_detail := false       # --cine screenshots: every effect at full detail, wherever the camera is
var _pal := {}                    # surface -> {dust, bits, chunk} linear colours
var _ground_surface := "dirt"

# rough count of live particles per pool: expiries in 0.25 s buckets (128 buckets = 32 s)
var _buckets := PackedInt32Array()
var _live := PackedInt32Array()
var _bucket_at := 0

var _lights: Array[OmniLight3D] = []
var _lt := PackedFloat32Array()
var _ld := PackedFloat32Array()
var _le := PackedFloat32Array()
var _wlights: Array[OmniLight3D] = []
var _wlight_of: Array = []        # which wreck each wreck light follows (or null)
var _wlight_timer := 0.0

var _marks: Array[Decal] = []
var _mark_born := PackedFloat32Array()
var _mark_alpha := PackedFloat32Array()
var _mark_kind := PackedByteArray()
var _mark_next := 0
var _mark_scan := 0
var _scorches: Array[Decal] = []
var _scorch_born := PackedFloat32Array()
var _scorch_next := 0
var _holes: Array[Decal] = []
var _hole_born := PackedFloat32Array()
var _hole_next := 0
var _decal_scan := 0

var _vem: Array = []              # VehicleEmitter nodes (spray, exhaust, wake)
var _trails: Array = []           # Trail nodes
var _wrecks: Array = []           # Wreck
var _streamers: Array = []        # Streamer
var _flare_seqs: Array = []       # FlareSeq
var _later: Array = []            # [time, Callable]
var _flashes: Array = []          # [MeshInstance3D, hide time]
var _space: PhysicsDirectSpaceState3D

static var _tracer_mat: ShaderMaterial

# sRGB colours (made linear once in _ready; read them as _c.C_NAME)
const COLORS := {
	"C_SMOKE_DARK": Color(0.16, 0.145, 0.13, 0.9),
	"C_SMOKE_GREY": Color(0.36, 0.35, 0.34, 0.75),
	"C_SMOKE_BLACK": Color(0.07, 0.068, 0.065, 0.9),
	"C_FLAK": Color(0.08, 0.075, 0.07, 0.95),
	"C_TRAIL": Color(0.86, 0.86, 0.85, 0.75),
	"C_TRAIL_GREY": Color(0.62, 0.61, 0.6, 0.55),
	"C_WATER": Color(0.86, 0.9, 0.94, 0.85),
	"C_SPRAY": Color(0.92, 0.94, 0.97, 0.6),
	"C_FOAM": Color(0.93, 0.95, 0.97, 0.6),
	"C_EXHAUST": Color(0.3, 0.3, 0.32, 0.18),
	"C_GUNSMOKE": Color(0.7, 0.66, 0.6, 0.6),
	"C_SPARK": Color(1.0, 0.62, 0.22),
	"C_EMBER": Color(1.0, 0.42, 0.1),
	"C_METAL": Color(0.2, 0.2, 0.19),
}
# light colours (sRGB, as lights expect)
const L_FLASH := Color(1.0, 0.78, 0.52)
const L_SPARK := Color(1.0, 0.8, 0.55)
const L_FIRE := Color(1.0, 0.62, 0.3)
const SURFACES := {
	"dirt": [Color(0.5, 0.42, 0.33, 0.7), Color(0.27, 0.2, 0.14, 1.0), Color(0.3, 0.23, 0.16)],
	"mud": [Color(0.38, 0.32, 0.25, 0.45), Color(0.13, 0.095, 0.06, 1.0), Color(0.15, 0.11, 0.07)],
	"grass": [Color(0.5, 0.47, 0.37, 0.55), Color(0.24, 0.31, 0.12, 1.0), Color(0.3, 0.24, 0.16)],
	"sand": [Color(0.84, 0.73, 0.55, 0.75), Color(0.74, 0.62, 0.44, 1.0), Color(0.7, 0.58, 0.4)],
	"snow": [Color(0.95, 0.97, 1.0, 0.85), Color(0.93, 0.95, 0.99, 1.0), Color(0.9, 0.93, 0.97)],
	"rock": [Color(0.62, 0.6, 0.57, 0.65), Color(0.45, 0.44, 0.42, 1.0), Color(0.42, 0.41, 0.39)],
	"concrete": [Color(0.76, 0.75, 0.72, 0.75), Color(0.62, 0.62, 0.6, 1.0), Color(0.58, 0.58, 0.56)],
	"metal": [Color(0.42, 0.42, 0.42, 0.5), Color(0.3, 0.3, 0.3, 1.0), Color(0.22, 0.23, 0.22)],
	"wood": [Color(0.62, 0.52, 0.38, 0.55), Color(0.55, 0.42, 0.26, 1.0), Color(0.62, 0.47, 0.29)],
	"water": [Color(0.9, 0.93, 0.96, 0.6), Color(0.86, 0.9, 0.94, 0.85), Color(0.86, 0.9, 0.94)],
	"soldier": [Color(0.56, 0.53, 0.47, 0.5), Color(0.4, 0.38, 0.33, 1.0), Color(0.4, 0.38, 0.33)],
	"blood": [Color(0.55, 0.04, 0.04, 0.55), Color(0.62, 0.02, 0.02, 1.0), Color(0.45, 0.02, 0.02)],
}
const BIOMES := {"temperate": "dirt", "desert": "sand", "jungle": "mud", "snow": "snow", "mountains": "rock", "island": "sand"}
# track/tyre marks: the colour of the mark texture, and the colour a mark should have on each ground (sRGB)
const MARK_BASE := Color(0.36, 0.28, 0.2)
const MARK_COLORS := {
	"dirt": Color(0.3, 0.24, 0.18), "grass": Color(0.27, 0.23, 0.16), "mud": Color(0.25, 0.19, 0.14),
	"sand": Color(0.6, 0.5, 0.36), "snow": Color(0.62, 0.66, 0.72), "rock": Color(0.36, 0.34, 0.31),
	"concrete": Color(0.42, 0.41, 0.39)}
var _c := {}   # linear versions of the C_ colours


# ================================================================ setup
func _ready() -> void:
	_ensure()


func _ensure() -> void:
	if _built:
		return
	_built = true
	process_priority = 100   # after the game has moved projectiles and vehicles this frame
	var settings := get_node_or_null("/root/Settings")
	if settings and "quality" in settings:
		_q = [0.55, 0.8, 1.0][clampi(int(settings.get("quality")), 0, 2)]
	for k in COLORS:
		_c[k] = _lin(COLORS[k])
	for s in SURFACES:
		var a: Array = SURFACES[s]
		_pal[s] = [_lin(a[0]), _lin(a[1]), _lin(a[2])]
	_buckets.resize(POOL_SIZE.size() * 128)
	_live.resize(POOL_SIZE.size())
	_build_pools()
	_build_lights()
	_apply_wind()
	_apply_biome()


static func _lin(c: Color) -> Color:
	var l := c.srgb_to_linear()
	l.a = c.a
	return l


func _build_pools() -> void:
	var proc := [
		preload("res://shaders/fx_puff_process.gdshader"), preload("res://shaders/fx_puff_process.gdshader"),
		preload("res://shaders/fx_fire_process.gdshader"), preload("res://shaders/fx_ballistic_process.gdshader"),
		preload("res://shaders/fx_ballistic_process.gdshader"), preload("res://shaders/fx_debris_process.gdshader")]
	var puff_mat := ShaderMaterial.new()
	puff_mat.shader = preload("res://shaders/fx_puff.gdshader")
	puff_mat.set_shader_parameter("puff_tex", Gen.tex("smoke"))
	var trail_mat := puff_mat.duplicate() as ShaderMaterial
	trail_mat.set_shader_parameter("near_start", 1.2)
	trail_mat.set_shader_parameter("near_end", 3.0)
	# fewer puffs on Low and High (_q), each denser, so nobody sees through smoke better on a lower setting (trails have
	# the same puffs on every setting)
	puff_mat.set_shader_parameter("dense", 1.0 / _q)
	puff_mat.set_shader_parameter("grow", sqrt(1.0 + 0.47 * (1.0 - _q)))
	var fire_mat := ShaderMaterial.new()
	fire_mat.shader = preload("res://shaders/fx_fire.gdshader")
	fire_mat.set_shader_parameter("fire_tex", Gen.tex("fire"))
	var spark_mat := ShaderMaterial.new()
	spark_mat.shader = preload("res://shaders/fx_spark.gdshader")
	var drop_mat := ShaderMaterial.new()
	drop_mat.shader = preload("res://shaders/fx_drop.gdshader")
	var debris_mat := StandardMaterial3D.new()
	debris_mat.vertex_color_use_as_albedo = true
	debris_mat.roughness = 0.85
	var draw := [puff_mat, trail_mat, fire_mat, spark_mat, drop_mat, debris_mat]
	var names := ["Smoke", "TrailSmoke", "Fire", "Sparks", "Bits", "Debris"]
	for i in POOL_SIZE.size():
		var p := GPUParticles3D.new()
		p.name = names[i]
		p.top_level = true
		p.amount = POOL_SIZE[i]
		p.lifetime = POOL_LIFE[i]
		p.emitting = false
		p.local_coords = false
		p.fixed_fps = 0
		p.interpolate = false
		p.visibility_aabb = AABB(Vector3(-8000, -2000, -8000), Vector3(16000, 8000, 16000))
		p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH if i <= FIRE else GPUParticles3D.DRAW_ORDER_INDEX
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ShaderMaterial.new()
		pm.shader = proc[i]
		p.process_material = pm
		_pmat.append(pm)
		p.draw_pass_1 = Gen.mesh("rock") if i == DEBRIS else (Gen.mesh("octagon") if i <= FIRE else Gen.mesh("quad"))
		var m: Material = draw[i]
		m.render_priority = POOL_PRIORITY[i]
		p.material_override = m
		add_child(p)
		_em.append(p)
		# The very first emission after a pool is made can be lost: spend it on an invisible particle.
		p.emit_particle(Transform3D(Basis(Vector3(0.0, 0.0, 0.01), Vector3.ZERO, Vector3.ZERO), Vector3.ZERO), Vector3.ZERO, Color(0, 0, 0, 0), Color(0, 0, 0, 0), FLAGS)


func _build_lights() -> void:
	for i in MAX_LIGHTS + MAX_WRECK_LIGHTS:
		var l := OmniLight3D.new()
		l.top_level = true
		l.visible = false
		l.shadow_enabled = false
		l.light_specular = 0.4
		l.distance_fade_enabled = true
		l.distance_fade_begin = 220.0
		l.distance_fade_length = 80.0
		add_child(l)
		if i < MAX_LIGHTS:
			_lights.append(l)
		else:
			l.name = "WreckLight%d" % (i - MAX_LIGHTS)
			_wlights.append(l)
			_wlight_of.append(null)
	_lt.resize(MAX_LIGHTS)
	_ld.resize(MAX_LIGHTS)
	_le.resize(MAX_LIGHTS)
	for i in MAX_LIGHTS:
		_lt[i] = 1.0
		_ld[i] = 1.0


func _apply_wind() -> void:
	for i in [PUFF, TRAIL, FIRE]:
		if i < _pmat.size():
			_pmat[i].set_shader_parameter("wind", wind)


func _apply_biome() -> void:
	_ground_surface = BIOMES.get(biome, "dirt")


# ================================================================ explosions
## kind: "he" (ground burst), "air" (flak, missiles in the air), "vehicle" (a vehicle blowing up; leaves a burning
## wreck), "water", "bomb". surface (optional) sets the dust colour of a ground burst; default: the biome's ground.
func explosion(pos: Vector3, normal: Vector3, size: float, kind: String = "he", surface: String = "") -> void:
	_ensure()
	var s := clampf(size, 0.1, 20.0)
	var n := _safe_normal(normal)
	var q := _dist_lod(pos, 1400.0) * _q
	match kind:
		"air":
			_exp_air(pos, s, q)
		"vehicle":
			_exp_vehicle(pos, n, s, q, surface)
		"water":
			_exp_water(pos, s, q)
		"bomb":
			_exp_ground(pos, n, maxf(s, 4.0), q, surface, true)
		_:
			_exp_ground(pos, n, s, q, surface, false)


func _exp_ground(p: Vector3, n: Vector3, s: float, q: float, surface: String, bomb: bool) -> void:
	var pal: Array = _pal.get(surface if surface != "" else _ground_surface, _pal["dirt"])
	var k := sqrt(s)
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var fy := p.y - 0.2 * k
	# white-hot flash and light
	_fire(p + n * 0.8 * k, Vector3.ZERO, 2.2 * k, 3.8 * k, 0.07, 0.0, 0.0, 30.0, 1.0, 0.0)
	_light(p + n * 2.5 * k, L_FLASH, 5.0 + 3.0 * s, 9.0 + 4.5 * s + 5.0 * k, 0.28 + 0.06 * s)      # (2.0.12: a wider, slightly longer glow on the ground around a blast)
	# fireball: hot puffs thrown out and up, quickly turning to smoke
	for i in _n(8.0 + 3.0 * s, q):
		var d := _cone(n, t1, t2, 1.2)
		_fire(p + d * 0.5 * k, d * randf_range(2.0, 8.0) * k, 1.0 * k, randf_range(1.9, 2.9) * k,
			randf_range(0.18, 0.4) * (0.85 + 0.06 * s), 2.0, 5.0, randf_range(4.0, 6.5), randf_range(0.75, 0.92), 0.7)
	# the dark cloud: starts glowing, rolls outwards, then drifts
	for i in _n(9.0 + 4.0 * s, q):
		var d := _cone(n, t1, t2, 1.15)
		_puff(p + d * 0.6 * k, d * randf_range(2.0, 7.5) * k, _jit(_c.C_SMOKE_DARK, 0.3), 1.0 * k,
			randf_range(2.8, 4.2) * k, randf_range(5.0, 9.0), 0.9, 2.4, 2.5, 10.0)
	# dirt plume: dust thrown up along the normal, stopping at different heights
	for i in _n(10.0 + 5.0 * s, q):
		var d := _cone(n, t1, t2, 0.38)
		var up := randf()
		_puff(p + d * 0.3 * k, d * lerpf(2.0, 13.0, up * up) * k, _jit(pal[0], 0.15), 0.8 * k,
			randf_range(2.2, 3.6) * k, randf_range(4.0, 7.0), 0.25, 2.2, 0.0, 7.0)
	# clods and grit flying in a cone
	for i in _n(18.0 + 14.0 * s, q):
		var d := _cone(n, t1, t2, 0.75)
		_drop(p + d * 0.2 * k, d * randf_range(2.5, 9.0) * k, _jit(pal[1], 0.3), randf_range(1.8, 3.2),
			randf_range(0.04, 0.12) * k, 1.0, 0.25, 0.012, fy)
	# dirt jets: clods arcing out of the crater, each leaving a trail of dust (the spiky dirt fountain)
	for i in _n(4.0 + 1.5 * s, q):
		var d := _cone(n, t1, t2, 0.55)
		_streamer(p + d * 0.3 * k, d * randf_range(6.0, 12.0) * pow(k, 0.75), randf_range(1.2, 2.2), 2, fy, pal[0].darkened(0.3), 0.55 * k)
	# debris chunks that bounce
	for i in _n(3.0 + 3.0 * s, q):
		var d := _cone(n, t1, t2, 0.85)
		var cs := randf_range(0.08, 0.2) * k
		_chunk(p + d * 0.3, d * randf_range(3.0, 9.0) * k, _jit(pal[2], 0.25), Vector3(cs, cs * randf_range(0.6, 1.0), cs),
			randf_range(3.0, 5.0), fy, 0.3)
	# dust skirt rolling out along the ground
	var nr := _n(14.0 + 4.0 * s, q)
	for i in nr:
		var a := TAU * (i + randf() * 0.7) / maxf(nr, 1.0)
		var d := t1 * cos(a) + t2 * sin(a)
		var c: Color = _jit(pal[0], 0.12)
		c.a *= 0.8
		_puff(p + d * 0.9 * k + n * 0.5 * k, d * randf_range(5.0, 12.0) * k + n * 0.5, c,
			1.0 * k, randf_range(2.8, 4.2) * k, randf_range(3.5, 6.0), 0.25, 2.2, 0.0, 5.0)
	# lingering smoke drifting with the wind
	for i in _n(2.0 + 0.6 * s, q):
		_puff(p + n * randf_range(1.0, 3.0) * k + (t1 * randf_range(-1, 1) + t2 * randf_range(-1, 1)) * k, n * 1.2,
			_jit(_c.C_SMOKE_GREY, 0.2), 1.5 * k, randf_range(4.5, 6.5) * k, randf_range(11.0, 16.0), 0.9, 1.0, 0.0, 3.0, 0.2)
	# sparks and embers
	for i in _n(6.0 + 3.0 * s, q):
		var d := _cone(n, t1, t2, 1.3)
		_spark(p + d * 0.3 * k, d * randf_range(6.0, 18.0) * k, randf_range(0.4, 1.1), 0.03 * k, randf_range(5.0, 9.0),
			_c.C_EMBER, 1.0, 0.8, 0.03, 0.05, fy, 0.3)
	if bomb:
		# a tall, dense column of dust and smoke (fast puffs rise highest), a cap spreading at the top,
		# a fast shock ring of dust along the ground and a bigger, longer fireball
		for i in _n(56.0, q):
			var d := _cone(n, t1, t2, 0.16)
			var col: Color = _c.C_SMOKE_DARK.lerp(pal[0], randf() * 0.7)
			col.a = 0.95
			_puff(p + d * 2.0, d * randf_range(6.0, 50.0), _jit(col, 0.2), 6.0, randf_range(13.0, 19.0),
				randf_range(14.0, 22.0), 0.9, 0.65, 1.5, 9.0, 0.15)
		for i in _n(18.0, q):
			var d := _cone(n, t1, t2, 0.55)
			var col: Color = _c.C_SMOKE_DARK.lerp(pal[0], 0.4)
			col.a = 0.95
			_puff(p + d * 3.0, d * randf_range(36.0, 52.0), _jit(col, 0.2), 6.0, randf_range(16.0, 22.0),
				randf_range(15.0, 22.0), 1.0, 0.7, 0.0, 8.0, 0.15)
		for i in _n(28.0, q):
			var a := TAU * (i + randf() * 0.5) / 28.0
			var d := t1 * cos(a) + t2 * sin(a)
			_puff(p + d * 3.0 + n * 1.0, d * randf_range(22.0, 38.0) + n * 1.5, _jit(pal[0], 0.15), 3.5,
				randf_range(8.0, 11.0), randf_range(6.0, 9.0), 0.3, 1.3, 0.0, 6.0)
		for i in _n(12.0, q):
			var d := _cone(n, t1, t2, 0.6)
			_fire(p + d * 2.0, d * randf_range(6.0, 20.0), 3.5, randf_range(7.0, 9.0), randf_range(0.45, 0.8), 6.0, 3.0,
				randf_range(3.5, 5.0), randf_range(0.75, 0.9), 0.75)
	scorch(p, n, s)


func _exp_air(p: Vector3, s: float, q: float) -> void:
	var k := sqrt(s)
	_fire(p, Vector3.ZERO, 2.2 * k, 3.8 * k, 0.09, 0.0, 0.0, 35.0, 1.0, 0.0)
	_light(p, L_FLASH, 4.0 + 2.5 * s, 8.0 + 6.0 * k, 0.2)
	for i in _n(4.0 + 2.0 * s, q):
		var d := _sphere()
		_fire(p + d * 0.3 * k, d * randf_range(2.0, 6.0) * k, 0.7 * k, randf_range(1.5, 2.2) * k,
			randf_range(0.16, 0.32), 0.5, 5.0, randf_range(5.0, 8.0), 1.0, 0.6)
	# the black flak puff: dense, expands fast into one ragged ball, then hangs and thins
	for i in _n(9.0 + 3.0 * s, q):
		var d := _sphere()
		_puff(p + d * 0.6 * k, d * randf_range(1.5, 5.0) * k, _jit(_c.C_FLAK, 0.2), 1.2 * k, randf_range(3.4, 4.6) * k,
			randf_range(7.0, 10.0), 0.15, 2.8, 2.5, 12.0)
	# fragments
	for i in _n(16.0 + 6.0 * s, q):
		_spark(p, _sphere() * randf_range(25.0, 60.0), randf_range(0.2, 0.5), 0.025, randf_range(6.0, 10.0), _c.C_SPARK,
			0.6, 1.2, 0.02, 0.1)


func _exp_vehicle(p: Vector3, n: Vector3, s: float, q: float, surface: String) -> void:
	var pal: Array = _pal.get(surface if surface != "" else _ground_surface, _pal["dirt"])
	var k := sqrt(s)
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var c := p + n * 1.2 * k
	# the game may pass the middle of the vehicle: find the ground for dust and bouncing debris
	var hit := _ray_down(p + n * 0.5, 12.0)
	var fy: float = (hit.position as Vector3).y if not hit.is_empty() else p.y - 1.0
	var gp := Vector3(p.x, fy, p.z)
	_fire(c, Vector3.ZERO, 3.5 * k, 6.5 * k, 0.12, 0.0, 0.0, 35.0, 1.0, 0.0)
	_light(c + n * 2.0, L_FLASH, 9.0 + 3.0 * s, 12.0 + 9.0 * k, 0.7)
	# big rolling fireball rising into a mushroom
	for i in _n(14.0 + 4.0 * s, q):
		var d := _cone(n, t1, t2, 1.0)
		_fire(c + d * 0.6 * k, d * randf_range(3.0, 11.0) * k, 1.2 * k, randf_range(2.6, 3.8) * k,
			randf_range(0.5, 1.2), 4.5, 2.6, randf_range(3.5, 5.5), randf_range(0.72, 0.92), 0.75)
	for i in _n(14.0 + 4.0 * s, q):
		var d := _cone(n, t1, t2, 1.0)
		_puff(c + d * 0.6 * k, d * randf_range(3.0, 10.0) * k, _jit(_c.C_SMOKE_BLACK, 0.25), 1.2 * k,
			randf_range(3.5, 5.0) * k, randf_range(8.0, 12.0), 2.8, 1.8, 4.5, 8.0, 0.4)
	# sparks shower
	for i in _n(30.0 + 10.0 * s, q):
		var d := _cone(n, t1, t2, 1.2)
		_spark(c, d * randf_range(8.0, 32.0), randf_range(0.8, 2.0), 0.03, randf_range(6.0, 11.0), _c.C_SPARK,
			1.0, 0.5, 0.025, 0.06, fy, 0.35)
	# metal debris that bounces, and burning chunks trailing fire and smoke
	for i in _n(10.0 + 3.0 * s, q):
		var d := _cone(n, t1, t2, 1.0)
		var cs := randf_range(0.1, 0.3) * k
		_chunk(c, d * randf_range(8.0, 22.0), _jit(_c.C_METAL, 0.3), Vector3(cs, cs * randf_range(0.3, 0.8), cs * randf_range(0.8, 1.6)),
			randf_range(5.0, 8.0), fy, 0.25, 9.0)
	for i in _n(4.0 + s, q):
		var d := _cone(n, t1, t2, 0.9)
		_streamer(c, d * randf_range(12.0, 24.0) * minf(k, 1.6), randf_range(1.5, 3.0), 0, fy)
	# ground dust pushed out by the blast
	for i in _n(10.0, q):
		var a := TAU * (i + randf()) / 10.0
		var d := t1 * cos(a) + t2 * sin(a)
		_puff(gp + d * 2.0 * k + n * 0.6, d * randf_range(6.0, 12.0) * k, _jit(pal[0], 0.12), 1.2 * k, randf_range(3.0, 4.5) * k,
			randf_range(3.5, 5.5), 0.25, 2.0, 0.0, 5.0)
	# secondary pops of ammunition and fuel
	for i in randi_range(3, 5):
		var off := t1 * randf_range(-1.5, 1.5) * k + t2 * randf_range(-1.5, 1.5) * k + n * randf_range(0.5, 2.0) * k
		_later.append([_now + randf_range(0.25, 1.9), _secondary.bind(c + off, s * 0.4)])
	scorch(gp, n, s * 0.8)
	wreck_fire(p + n * 0.5, clampf(s * 0.6, 1.2, 5.0), 60.0)


func _secondary(p: Vector3, s: float) -> void:
	var k := sqrt(s)
	var q := _dist_lod(p, 1000.0) * _q
	_fire(p, Vector3.ZERO, 1.6 * k, 2.6 * k, 0.08, 0.0, 0.0, 25.0, 1.0, 0.0)
	_light(p, L_FLASH, 3.0 + 2.0 * s, 6.0 + 5.0 * k, 0.15)
	for i in _n(4.0, q):
		var d := _sphere()
		d.y = absf(d.y)
		_fire(p + d * 0.3, d * randf_range(2.0, 6.0) * k, 0.6 * k, randf_range(1.3, 2.0) * k, randf_range(0.2, 0.4), 2.0, 4.0, 6.0, 1.0, 0.6)
	for i in _n(14.0, q):
		var d := _sphere()
		d.y = absf(d.y) + 0.2
		_spark(p, d.normalized() * randf_range(8.0, 25.0), randf_range(0.4, 1.0), 0.025, 8.0, _c.C_SPARK, 1.0, 0.6, 0.025, 0.05, p.y - 2.0, 0.3)
	for i in _n(3.0, q):
		var d := _sphere()
		d.y = absf(d.y)
		_puff(p + d * 0.3, d * randf_range(1.0, 4.0), _jit(_c.C_SMOKE_BLACK, 0.2), 0.6 * k, 2.4 * k, randf_range(4.0, 6.0), 2.0, 2.0, 3.0, 8.0)


func _exp_water(p: Vector3, s: float, q: float) -> void:
	var k := sqrt(s)
	var up := Vector3.UP
	var t1 := Vector3.RIGHT
	var t2 := Vector3.BACK
	var fy := p.y - 0.05
	_fire(p + up * 0.4 * k, Vector3.ZERO, 1.2 * k, 2.2 * k, 0.07, 0.0, 0.0, 18.0, 1.0, 0.0)
	_light(p + up * 1.5, L_FLASH, 2.0 + 1.5 * s, 6.0 + 5.0 * k, 0.14)
	# the white column of water
	for i in _n(55.0 + 25.0 * s, q):
		var d := _cone(up, t1, t2, 0.2)
		var sp := sqrt(randf())
		_drop(p + (t1 * randf_range(-1, 1) + t2 * randf_range(-1, 1)) * 0.5 * k, d * sp * randf_range(14.0, 28.0) * k,
			_jit(_c.C_WATER, 0.06), 4.5, randf_range(0.1, 0.28) * k, 1.0, 0.3, 0.02, fy)
	for i in _n(14.0 + 5.0 * s, q):
		var d := _cone(up, t1, t2, 0.16)
		_puff(p + d * 0.5, d * randf_range(5.0, 26.0) * k, _jit(_c.C_SPRAY, 0.05), 0.8 * k, randf_range(2.4, 3.6) * k,
			randf_range(3.5, 5.5), -2.2, 1.3, 0.0, 4.0, 0.3, false, 0.6)
	# spray rolling out over the water, and foam left lying on it
	for i in 12:
		var a := TAU * (i + randf() * 0.6) / 12.0
		var d := t1 * cos(a) + t2 * sin(a)
		_puff(p + d * 1.5 * k + up * 0.6 * k, d * randf_range(4.0, 9.0) * k, _jit(_c.C_SPRAY, 0.05), 1.4 * k,
			randf_range(3.2, 4.4) * k, randf_range(3.0, 4.5), 0.1, 1.8, 0.0, 5.0)
	for i in 10:
		var a := TAU * (i + randf() * 0.6) / 10.0
		var d := t1 * cos(a) + t2 * sin(a)
		_puff(p + d * 1.2 * k + up * 0.08, d * randf_range(1.5, 3.5) * k, _jit(_c.C_FOAM, 0.04), 2.0 * k,
			randf_range(4.5, 6.0) * k, randf_range(8.0, 11.0), 0.0, 1.2, 0.0, 3.0, 0.1, true, 0.25)


# ================================================================ impacts
## A round or shell hitting something. surface: dirt, mud, grass, sand, snow, rock, concrete, metal, wood, water,
## soldier. Size >= 1 leaves a small mark (not on water or soldiers).
func impact(pos: Vector3, normal: Vector3, surface: String, size: float) -> void:
	_ensure()
	var s := clampf(size, 0.05, 10.0)
	if not _worth(pos, s):
		return
	var n := _safe_normal(normal)
	var q := _dist_lod(pos, 600.0) * _q
	var k := sqrt(s)
	match surface:
		"metal":
			_imp_metal(pos, n, s, k, q)
		"water":
			_imp_water(pos, s, k, q)
		"soldier":
			_imp_soldier(pos, n, k, q)
		"wood":
			_imp_wood(pos, n, s, k, q)
		"rock", "concrete":
			_imp_hard(pos, n, s, k, q, surface)
		_:
			_imp_soft(pos, n, s, k, q, surface if _pal.has(surface) else "dirt")
	if s >= 1.0 and surface != "water" and surface != "soldier":
		_hole(pos, n, s)


func _imp_soft(p: Vector3, n: Vector3, s: float, k: float, q: float, surface: String) -> void:
	var pal: Array = _pal[surface]
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var fy := p.y - 0.05
	var powdery := surface == "sand" or surface == "snow"
	var wet := surface == "mud"
	var nd := (1.0 + 1.6 * s) * (1.5 if powdery else (0.5 if wet else 1.0))
	for i in _n(nd, q):
		var d := _cone(n, t1, t2, 0.5)
		var big := randf_range(1.4, 2.2) if powdery else randf_range(0.9, 1.5)
		_puff(p + d * 0.1 * k, d * randf_range(1.0, 4.5) * k, _jit(pal[0], 0.1), 0.25 * k, big * k,
			randf_range(2.0, 3.5) if powdery else randf_range(1.2, 2.4), 0.15, 3.0, 0.0, 4.0)
	var nb := (5.0 + 7.0 * s) * (1.6 if powdery else (1.3 if wet else 1.0))
	for i in _n(nb, q):
		var d := _cone(n, t1, t2, 0.95 if wet else 0.6)
		var w := randf_range(0.04, 0.1) if wet else randf_range(0.02, 0.055)
		_drop(p + d * 0.05, d * randf_range(2.0, 7.0) * k, _jit(pal[1], 0.25), randf_range(1.0, 1.6), w * k, 1.0, 0.3, 0.012, fy)
	if surface == "grass":
		for i in _n(3.0 + 3.0 * s, q):
			var d := _cone(n, t1, t2, 0.6)
			_drop(p, d * randf_range(2.0, 6.0) * k, _jit(_pal["grass"][1], 0.2), 1.4, randf_range(0.02, 0.04) * k, 0.6, 1.2, 0.02, fy)
	if s >= 1.0:
		for i in _n(1.0 + 2.0 * s, q):
			var d := _cone(n, t1, t2, 0.7)
			var cs := randf_range(0.05, 0.12) * k
			_chunk(p + d * 0.1, d * randf_range(4.0, 10.0) * k, _jit(pal[2], 0.2), Vector3(cs, cs * 0.8, cs), randf_range(2.0, 3.5), fy, 0.25)


func _imp_hard(p: Vector3, n: Vector3, s: float, k: float, q: float, surface: String) -> void:
	var pal: Array = _pal[surface]
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var fy := p.y - 0.1
	var concrete := surface == "concrete"
	_fire(p + n * 0.05, Vector3.ZERO, 0.12 * k, 0.3 * k, 0.04, 0.0, 0.0, 10.0, 1.0, 0.0)
	for i in _n((1.0 + 1.8 * s) * (1.4 if concrete else 1.0), q):
		var d := _cone(n, t1, t2, 0.55)
		_puff(p + d * 0.1 * k, d * randf_range(1.5, 5.0) * k, _jit(pal[0], 0.08), 0.25 * k,
			randf_range(1.1, 1.9) * k * (1.25 if concrete else 1.0), randf_range(1.5, 3.0), 0.1, 3.0, 0.0, 4.0)
	for i in _n(2.0 + 3.0 * s, q):
		var d := _cone(n, t1, t2, 0.9)
		var cs := randf_range(0.02, 0.06) * k
		_chunk(p + d * 0.05, d * randf_range(4.0, 12.0) * k, _jit(pal[2], 0.15), Vector3(cs, cs * 0.6, cs * 1.2),
			randf_range(1.5, 2.5), fy, 0.35, 14.0)
	for i in _n(4.0 + 4.0 * s, q):
		var d := _cone(n, t1, t2, 0.7)
		_drop(p, d * randf_range(3.0, 10.0) * k, _jit(pal[1], 0.2), 1.0, randf_range(0.015, 0.035) * k, 1.0, 0.4, 0.015, fy)
	var ns := (2.0 + 2.0 * s) * (0.5 if concrete else 1.0)
	for i in _n(ns, q):
		var d := _cone(n, t1, t2, 0.9)
		_spark(p, d * randf_range(6.0, 18.0), randf_range(0.1, 0.3), 0.012, randf_range(8.0, 12.0), _c.C_SPARK, 1.0, 1.5, 0.03, 0.03)


func _imp_metal(p: Vector3, n: Vector3, s: float, k: float, q: float) -> void:
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var fy := p.y - 1.5
	if s < 2.0:
		_fire(p + n * 0.05, Vector3.ZERO, 0.25 * k, 0.55 * k, 0.05, 0.0, 0.0, 22.0, 1.0, 0.0)
		for i in _n(6.0 + 10.0 * s, q):
			var d := _cone(n, t1, t2, 1.1)
			_spark(p + n * 0.02, d * randf_range(6.0, 22.0) * k, randf_range(0.15, 0.55), randf_range(0.012, 0.02),
				randf_range(10.0, 16.0), _c.C_SPARK, 1.0, 1.5, 0.03, 0.02, fy, 0.35)
		_puff(p + n * 0.1, n * 1.5, _jit(_pal["metal"][0], 0.1), 0.2 * k, randf_range(0.8, 1.2) * k, randf_range(0.8, 1.4), 0.3, 2.5)
		if s >= 1.0:
			_light(p + n * 0.3, L_SPARK, 1.0 + s, 4.0 + 2.0 * k, 0.08)
		return
	# a shell bouncing off armour: a flash and a big shower of sparks
	_fire(p + n * 0.1, Vector3.ZERO, 1.0 * k, 2.0 * k, 0.08, 0.0, 0.0, 40.0, 1.0, 0.0)
	_light(p + n * 0.5, L_SPARK, 2.5 + s, 8.0 + 4.0 * k, 0.2)
	for i in _n(60.0 + 20.0 * s, q):
		var d := _cone(n, t1, t2, 1.05)
		_spark(p + n * 0.05, d * randf_range(10.0, 45.0), randf_range(0.35, 1.4), randf_range(0.02, 0.035),
			randf_range(12.0, 20.0), _c.C_SPARK, 1.0, 0.9, 0.03, 0.04, fy, 0.4)
	for i in _n(4.0, q):
		var d := _cone(n, t1, t2, 0.8)
		_fire(p + d * 0.3, d * randf_range(4.0, 10.0), 0.4 * k, 1.1 * k, randf_range(0.08, 0.16), 0.0, 6.0, 10.0, 1.0, 0.3)
	for i in _n(4.0, q):
		var d := _cone(n, t1, t2, 0.7)
		_puff(p + d * 0.3, d * randf_range(1.0, 4.0), _jit(_c.C_SMOKE_GREY, 0.2), 0.5 * k, randf_range(1.8, 2.4) * k,
			randf_range(2.0, 3.0), 0.4, 2.5, 2.0, 6.0)
	for i in _n(4.0, q):
		var d := _cone(n, t1, t2, 1.0)
		var cs := randf_range(0.03, 0.07)
		_chunk(p, d * randf_range(6.0, 14.0), _c.C_METAL, Vector3(cs, cs * 0.4, cs * 1.4), randf_range(1.5, 2.5), p.y - 2.0, 0.3, 16.0)


func _imp_wood(p: Vector3, n: Vector3, s: float, k: float, q: float) -> void:
	var pal: Array = _pal["wood"]
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var fy := p.y - 1.0
	for i in _n(4.0 + 6.0 * s, q):
		var d := _cone(n, t1, t2, 0.9)
		var ln := randf_range(0.06, 0.2) * k
		_chunk(p + d * 0.05, d * randf_range(3.0, 10.0) * k, _jit(pal[2], 0.2), Vector3(0.018 * k, 0.014 * k, ln),
			randf_range(1.5, 3.0), fy, 0.25, 15.0)
	for i in _n(1.0 + s, q):
		var d := _cone(n, t1, t2, 0.5)
		_puff(p + d * 0.1, d * randf_range(1.0, 3.0) * k, _jit(pal[0], 0.1), 0.2 * k, randf_range(0.8, 1.3) * k, randf_range(1.0, 2.0), 0.1, 3.0)
	for i in _n(4.0 + 4.0 * s, q):
		var d := _cone(n, t1, t2, 0.7)
		_drop(p, d * randf_range(3.0, 8.0) * k, _jit(pal[1], 0.2), 1.0, randf_range(0.015, 0.03) * k, 1.0, 0.5, 0.02, fy)


func _imp_water(p: Vector3, s: float, k: float, q: float) -> void:
	var up := Vector3.UP
	var t1 := Vector3.RIGHT
	var t2 := Vector3.BACK
	var fy := p.y - 0.02
	for i in _n(8.0 + 14.0 * s, q):
		var d := _cone(up, t1, t2, 0.28)
		var sp := sqrt(randf())
		_drop(p, d * sp * randf_range(3.0, 8.0) * k, _jit(_c.C_WATER, 0.05), 2.0, randf_range(0.03, 0.08) * k, 1.0, 0.3, 0.02, fy)
	for i in _n(1.0 + s, q):
		var d := _cone(up, t1, t2, 0.3)
		_puff(p + up * 0.2 * k, d * randf_range(1.0, 4.0) * k, _jit(_c.C_SPRAY, 0.05), 0.25 * k, randf_range(1.0, 1.6) * k,
			randf_range(1.0, 2.0), -0.6, 2.5)
	_puff(p + up * 0.04, Vector3.ZERO, _c.C_FOAM, 0.3 * k, randf_range(1.4, 1.9) * k, randf_range(2.0, 3.5), 0.0, 1.0, 0.0, 3.0, 0.2, true, 0.1)


func _imp_soldier(p: Vector3, n: Vector3, k: float, q: float) -> void:
	var red := bool(Settings.get("blood")) if Settings.get("blood") != null else false
	var pal: Array = _pal["blood" if red else "soldier"]
	if red:
		# (2.0.13, the owner: "showing blood is fine": more drops, and a short red mist)
		for i in _n(3.0, q):
			var dm := _cone(n, _tangents(n)[0], _tangents(n)[1], 0.8)
			_puff(p + dm * 0.08, dm * randf_range(0.8, 2.2), _jit(pal[0], 0.08), 0.2 * k, randf_range(0.6, 1.0) * k,
				randf_range(0.35, 0.6), 0.3, 4.0, 0.0, 4.0)
		for i in _n(11.0, q):          # drops: blood
			var d2 := _cone(n, _tangents(n)[0], _tangents(n)[1], 0.9)
			_drop(p, d2 * randf_range(1.5, 4.0) + Vector3.UP * 1.0, _jit(pal[1], 0.15), 0.9, 0.022, 1.0, 1.0, 0.02, p.y - 2.0)
	var tt := _tangents(n)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	for i in _n(2.0, q):
		var d := _cone(n, t1, t2, 0.6)
		_puff(p + d * 0.05, d * randf_range(1.0, 2.5), _jit(pal[0], 0.1), 0.15 * k, randf_range(0.5, 0.8) * k,
			randf_range(0.6, 1.1), 0.1, 3.5, 0.0, 4.0)
	for i in _n(4.0, q):
		var d := _cone(n, t1, t2, 0.7)
		_drop(p, d * randf_range(2.0, 5.0), _jit(pal[1], 0.2), 0.8, 0.015, 1.0, 1.0, 0.02, p.y - 2.0)


## A round glancing off armour: a burst of sparks and a bright streak flying off along the bounce.
func ricochet(pos: Vector3, normal: Vector3, dir: Vector3) -> void:
	_ensure()
	if not _worth(pos, 0.6):
		return
	var n := _safe_normal(normal)
	var d := dir.normalized() if dir.length_squared() > 1e-6 else -n
	var r := d - 2.0 * d.dot(n) * n
	if r.dot(n) < 0.08:
		r = (r + n * 0.2).normalized()
	var tt := _tangents(r)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	_fire(pos + n * 0.03, Vector3.ZERO, 0.2, 0.45, 0.045, 0.0, 0.0, 22.0, 1.0, 0.0)
	for i in randi_range(8, 14):
		var sd := _cone(r, t1, t2, 0.5)
		_spark(pos, sd * randf_range(8.0, 30.0), randf_range(0.12, 0.4), 0.012, randf_range(10.0, 15.0), _c.C_SPARK, 1.0, 1.2, 0.03, 0.02)
	var streak := (r + _sphere() * 0.05).normalized()
	_spark(pos, streak * randf_range(180.0, 320.0), 0.35, 0.04, 22.0, _c.C_SPARK, 0.25, 0.3, 0.022, 0.3)
	if pos.distance_squared_to(_cam_pos) < 90.0 * 90.0:
		_light(pos + n * 0.2, L_SPARK, 1.2, 4.0, 0.06)


# ================================================================ muzzle flashes
## A flash at the muzzle along its -Z, plus a very short light. Big guns (size >= 2) also blow out a smoke
## cloud, and a dust ring when the muzzle is within about 3 m of the ground.
func muzzle_flash(muzzle: Node3D, size: float) -> void:
	_ensure()
	if not is_instance_valid(muzzle) or not muzzle.is_inside_tree():
		return
	var s := clampf(size, 0.1, 10.0)
	var mp := muzzle.global_position
	var far := mp.distance_squared_to(_cam_pos) > 900.0 * 900.0
	var fl := _flash_node(muzzle)
	if fl:
		var big := 1.0 + 0.25 * clampf(s - 1.0, 0.0, 2.0)
		var star := 0.4 * pow(s, 1.15) * big * randf_range(0.85, 1.2)
		var ln := 0.95 * pow(s, 1.15) * big * randf_range(0.75, 1.3)
		var b := Basis(Vector3.BACK, randf() * TAU)
		b.x *= star
		b.y *= star
		b.z *= ln
		fl.transform = Transform3D(b, Vector3.ZERO)
		fl.set_instance_shader_parameter("energy", randf_range(5.0, 8.0))
		fl.set_instance_shader_parameter("seed", randf())
		fl.visible = true
		_flashes.append([fl, _now + 0.045])
	if far:
		return
	var last_light: float = muzzle.get_meta("fx_light_t", -1.0)
	if _now - last_light > 0.07 or _now < last_light:
		muzzle.set_meta("fx_light_t", _now)
		_light(mp, L_FLASH, 1.5 + 2.0 * s, 3.0 + 4.0 * s, 0.05 + 0.03 * minf(s, 3.0))
	if s < 1.0:
		return
	var gb := muzzle.global_basis.orthonormalized()
	var fwd := -gb.z
	var right := gb.x
	var k := sqrt(s)
	var q := _dist_lod(mp, 900.0) * _q
	if s < 2.0:
		_fire(mp + fwd * 0.4 * k, fwd * 6.0, 0.25 * k, 0.6 * k, 0.06, 0.0, 8.0, 5.0, 0.8, 0.3)
		for i in _n(1.0 + s, q):
			_puff(mp + fwd * 0.4, fwd * randf_range(3.0, 8.0) + _sphere(), _jit(_c.C_GUNSMOKE, 0.1), 0.3 * k, randf_range(1.0, 1.6) * k,
				randf_range(1.2, 2.2), 0.3, 3.5, 0.6, 5.0)
		return
	# big gun: a short fireball, a cloud blown forward, side jets from the muzzle brake
	for i in _n(3.0 + s, q):
		_fire(mp + fwd * randf_range(0.6, 2.2) * k + _sphere() * 0.3 * k, fwd * randf_range(8.0, 20.0) * k, 0.6 * k,
			randf_range(1.2, 1.8) * k, randf_range(0.07, 0.13), 0.0, 8.0, randf_range(4.0, 6.0), randf_range(0.7, 0.85), 0.5)
	for i in _n(9.0 + 2.0 * s, q):
		var d := (fwd + _sphere() * 0.25).normalized()
		_puff(mp + d * randf_range(0.5, 2.0), d * randf_range(10.0, 38.0), _jit(_c.C_GUNSMOKE, 0.12), 0.6 * k,
			randf_range(2.4, 3.6) * k, randf_range(3.0, 5.0), 0.4, 3.8, 1.5, 7.0, 0.3)
	for side: float in [-1.0, 1.0]:
		for i in _n(3.0, q):
			var d := (right * side + fwd * 0.25 + _sphere() * 0.2).normalized()
			_puff(mp + d * 0.4, d * randf_range(8.0, 18.0), _jit(_c.C_GUNSMOKE, 0.12), 0.4 * k, randf_range(1.6, 2.4) * k,
				randf_range(2.5, 4.0), 0.4, 4.0, 1.0, 7.0)
	var hit := _ray_down(mp, 3.2)
	if not hit.is_empty():
		var gp: Vector3 = hit.position
		var gn: Vector3 = _safe_normal(hit.normal)
		var tt := _tangents(gn)
		var t1: Vector3 = tt[0]
		var t2: Vector3 = tt[1]
		var nr := _n(12.0 + 2.0 * s, q)
		var pal: Array = _pal[_ground_surface]
		var fwd_flat := (fwd - gn * fwd.dot(gn)).normalized()
		for i in nr:
			var a := TAU * (i + randf() * 0.6) / maxf(nr, 1.0)
			var d := t1 * cos(a) + t2 * sin(a)
			var push := 1.0 + 0.8 * maxf(d.dot(fwd_flat), 0.0)
			_puff(gp + d * 1.0 + gn * 0.4 + fwd_flat * 1.5, d * randf_range(7.0, 13.0) * push, _jit(pal[0], 0.12), 1.0 * k,
				randf_range(2.6, 3.8) * k, randf_range(3.0, 4.5), 0.3, 2.2, 0.0, 5.0)


func _flash_node(muzzle: Node3D) -> MeshInstance3D:
	var fl = muzzle.get_meta("fx_flash") if muzzle.has_meta("fx_flash") else null
	if is_instance_valid(fl):
		return fl as MeshInstance3D
	var m := MeshInstance3D.new()
	m.name = "FxFlash"
	m.mesh = Gen.mesh("flash")
	m.material_override = _flash_material()
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	muzzle.add_child(m)
	muzzle.set_meta("fx_flash", m)
	return m


static var _flash_mat: ShaderMaterial


static func _flash_material() -> ShaderMaterial:
	if _flash_mat == null:
		_flash_mat = ShaderMaterial.new()
		_flash_mat.shader = preload("res://shaders/fx_flash.gdshader")
		_flash_mat.set_shader_parameter("flash_tex", Gen.tex("flash"))
		_flash_mat.render_priority = 4
	return _flash_mat


# ================================================================ projectile trails
## A smoke trail following a moving projectile node every frame. kind: "missile" (motor flame + thick white smoke
## lingering ~5 s), "atgm" (smaller flame, thinner trail), "rocket" (short grey trail), "bomb" (nothing).
## Returns a handle for detach_trail(). If the projectile is freed first, the trail ends by itself.
func attach_trail(node: Node3D, kind: String) -> Node:
	_ensure()
	var tr := Trail.new()
	tr.name = "FxTrail"
	tr.kind = kind
	tr.target = node
	if is_instance_valid(node) and node.is_inside_tree():
		tr.last = node.global_position
		tr.started = true
		if kind != "bomb":
			var fl := MeshInstance3D.new()
			fl.name = "FxMotor"
			fl.mesh = Gen.mesh("flash")
			fl.material_override = _flash_material()
			fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fl.visible = false
			node.add_child(fl)
			tr.flame = fl
	add_child(tr)
	_trails.append(tr)
	return tr


## Stop a trail: no more smoke; the smoke already made fades on its own.
func detach_trail(trail: Node) -> void:
	if trail == null or not is_instance_valid(trail):
		return
	var tr := trail as Trail
	if tr == null or tr.dead:
		return
	_end_trail(tr)


func _end_trail(tr: Trail) -> void:
	tr.dead = true
	if tr.flame and is_instance_valid(tr.flame):
		tr.flame.queue_free()
	tr.flame = null
	tr.queue_free()


func _update_trails(dt: float) -> void:
	var i := 0
	var load_k := clampf((1.0 - _load(TRAIL)) / 0.35, 0.25, 1.0)
	while i < _trails.size():
		var raw = _trails[i]
		if not is_instance_valid(raw) or (raw as Trail).dead:
			_trails.remove_at(i)
			continue
		var tr: Trail = raw
		if not is_instance_valid(tr.target) or not tr.target.is_inside_tree():
			_end_trail(tr)
			_trails.remove_at(i)
			continue
		i += 1
		var cur := tr.target.global_position
		if not tr.started:
			tr.started = true
			tr.last = cur
			continue
		tr.age += dt
		var seg := cur - tr.last
		var dist := seg.length()
		var dir := seg / dist if dist > 0.001 else (-tr.target.global_basis.z).normalized()
		if tr.flame and is_instance_valid(tr.flame) and dist > 0.001:
			var fb := Basis.looking_at(-dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
			var w := 0.55 if tr.kind == "missile" else (0.4 if tr.kind == "atgm" else 0.45)
			var ln := (1.8 if tr.kind == "missile" else 1.1) * randf_range(0.8, 1.2)
			fb.x *= w
			fb.y *= w
			fb.z *= ln
			tr.flame.global_basis = fb
			tr.flame.set_instance_shader_parameter("energy", randf_range(6.0, 9.0))
			tr.flame.set_instance_shader_parameter("seed", randf())
			tr.flame.visible = true
		if tr.kind == "bomb" or dist < 0.001:
			tr.last = cur
			continue
		var far := cur.distance_to(_cam_pos)
		if far > 3000.0:
			tr.last = cur
			continue
		var spacing := 1.25
		var s0 := 0.45
		var s1 := 4.2
		var life := 4.5
		var col: Color = _c.C_TRAIL
		var heat := 1.6
		var opacity := 0.75
		match tr.kind:
			"atgm":
				spacing = 0.85
				s0 = 0.3
				s1 = 2.2
				life = 3.0
				opacity = 0.6
				heat = 1.2
			"rocket":
				spacing = 0.75
				s0 = 0.35
				s1 = 1.7
				life = 1.7
				col = _c.C_TRAIL_GREY
				opacity = 0.55
				heat = 1.0
		# far away a coarser trail of bigger puffs looks the same
		spacing *= clampf(far / 250.0, 1.0, 4.0)
		var max_per_frame := 5
		var n := clampi(int(ceil(dist / spacing)), 1, max_per_frame)
		var gap := dist / n
		s0 = maxf(s0, gap * 2.0)
		s1 = maxf(s1, s0 * 1.6)
		life *= load_k
		for j in n:
			var p := tr.last + seg * ((j + randf()) / n)
			var c := col
			c.a = opacity * randf_range(0.85, 1.0)
			_puff(p, _sphere() * randf_range(0.3, 1.3) - dir * 1.5, c, s0, s1 * randf_range(0.85, 1.15), life * randf_range(0.8, 1.2),
				0.15, 1.6, heat, 2.5, 0.3, false, 1.0, TRAIL)
		tr.last = cur


# ================================================================ ground marks
## Track or tyre mark (kind "track" or "tire") pressed into the ground, laid about every metre per track or wheel.
## mud 0..1: darker, deeper-looking, wetter marks. surface (optional: dirt, grass, mud, sand, snow, rock, concrete)
## sets the colour; by default the biome's ground. Old marks fade slowly; the oldest are reused.
func track_mark(pos: Vector3, normal: Vector3, forward: Vector3, width: float, kind: String, mud: float, surface: String = "") -> void:
	_ensure()
	if _has_cam and pos.distance_squared_to(_cam_pos) > MARK_VIEW * MARK_VIEW:
		return
	var up := _safe_normal(normal)
	var f := forward - up * forward.dot(up)
	if f.length_squared() < 1e-6:
		return
	f = f.normalized()
	var x := up.cross(-f)
	var d: Decal
	var i := _mark_next
	if _marks.size() < MAX_MARKS:
		d = _new_decal()
		d.distance_fade_begin = 80.0
		d.distance_fade_length = 40.0
		_marks.append(d)
		_mark_born.append(0.0)
		_mark_alpha.append(0.0)
		_mark_kind.append(0)
		i = _marks.size() - 1
	else:
		d = _marks[i]
	_mark_next = (i + 1) % MAX_MARKS
	var wet := clampf(mud, 0.0, 1.0)
	var tire := kind == "tire"
	var look := (2 if tire else 0) + (2 if wet > 0.5 else 1)
	if _mark_kind[i] != look:
		# a recycled mark only gets new textures when it changes between track/tyre or dry/wet
		_mark_kind[i] = look
		var pre := "tire" if tire else "track"
		d.texture_albedo = Gen.tex(pre + "_albedo")
		d.texture_normal = Gen.tex(pre + "_normal")
		d.texture_orm = Gen.tex(pre + ("_orm_wet" if wet > 0.5 else "_orm_dry"))
	d.size = Vector3(maxf(width, 0.1) * 1.08, 0.8, 1.25)
	d.global_transform = Transform3D(Basis(x, up, -f), pos - up * 0.1)
	var sf := surface if MARK_COLORS.has(surface) else _ground_surface
	var target: Color = MARK_COLORS.get(sf, MARK_COLORS["dirt"])
	target = target.darkened(0.3 * wet)
	var c := Color(target.r / MARK_BASE.r, target.g / MARK_BASE.g, target.b / MARK_BASE.b)
	var a := lerpf(0.75, 1.0, wet)
	c.a = a
	d.modulate = c
	d.albedo_mix = 0.6 if sf == "snow" else lerpf(0.55, 0.9, wet)
	d.visible = true
	_mark_born[i] = _now
	_mark_alpha[i] = a


## A blast scorch with a shallow crater. size as explosion().
func scorch(pos: Vector3, normal: Vector3, size: float) -> void:
	_ensure()
	var up := _safe_normal(normal)
	var r := 0.6 + 0.85 * clampf(size, 0.2, 12.0)
	# explosion() already leaves a scorch: a second call for the same blast only makes it bigger
	for j in _scorches.size():
		var o := _scorches[j]
		if o.visible and _now - _scorch_born[j] < 0.5 and o.global_position.distance_squared_to(pos) < r * r:
			if r * 2.0 > o.size.x:
				o.size = Vector3(r * 2.0, maxf(2.0, r), r * 2.0)
			return
	var d: Decal
	var i := _scorch_next
	if _scorches.size() < MAX_SCORCH:
		d = _new_decal()
		d.texture_albedo = Gen.tex("scorch_albedo")
		d.texture_normal = Gen.tex("scorch_normal")
		d.distance_fade_begin = 150.0
		d.distance_fade_length = 60.0
		_scorches.append(d)
		_scorch_born.append(0.0)
		i = _scorches.size() - 1
	else:
		d = _scorches[i]
	_scorch_next = (i + 1) % MAX_SCORCH
	var tt := _tangents(up)
	var a := randf() * TAU
	var x: Vector3 = tt[0] * cos(a) + tt[1] * sin(a)
	d.size = Vector3(r * 2.0, maxf(2.0, r), r * 2.0)
	d.global_transform = Transform3D(Basis(x, up, x.cross(up)), pos)
	d.modulate = Color(1, 1, 1, 0.95)
	d.albedo_mix = 0.9
	d.visible = true
	_scorch_born[i] = _now


func _hole(pos: Vector3, up: Vector3, s: float) -> void:
	if _has_cam and pos.distance_squared_to(_cam_pos) > 160.0 * 160.0:
		return
	var r := 0.12 + 0.12 * s
	var d: Decal
	var i := _hole_next
	if _holes.size() < MAX_HOLES:
		d = _new_decal()
		d.texture_albedo = Gen.tex("hole_albedo")
		d.texture_normal = Gen.tex("hole_normal")
		d.distance_fade_begin = 50.0
		d.distance_fade_length = 25.0
		d.normal_fade = 0.0
		_holes.append(d)
		_hole_born.append(0.0)
		i = _holes.size() - 1
	else:
		d = _holes[i]
	_hole_next = (i + 1) % MAX_HOLES
	var tt := _tangents(up)
	var a := randf() * TAU
	var x: Vector3 = tt[0] * cos(a) + tt[1] * sin(a)
	d.size = Vector3(r * 2.0, maxf(0.5, r), r * 2.0)
	d.global_transform = Transform3D(Basis(x, up, x.cross(up)), pos)
	d.modulate = Color(1, 1, 1, 0.9)
	d.visible = true
	_hole_born[i] = _now


func _new_decal() -> Decal:
	var d := Decal.new()
	d.top_level = true
	d.upper_fade = 0.35
	d.lower_fade = 0.35
	d.normal_fade = 0.35
	d.distance_fade_enabled = true
	d.distance_fade_begin = 70.0
	d.distance_fade_length = 30.0
	d.cull_mask = DECAL_CULL
	d.visible = false
	add_child(d)
	return d


func _update_decals() -> void:
	# fade a slice of every ring each frame (fading is slow; no need to touch them all every frame)
	for j in 48:
		if _marks.is_empty():
			break
		_mark_scan = (_mark_scan + 1) % _marks.size()
		var d := _marks[_mark_scan]
		if d.visible:
			var f := _fade(_now - _mark_born[_mark_scan], MARK_LIFE)
			if f <= 0.0:
				d.visible = false
			elif f < 1.0:
				var c := d.modulate
				c.a = _mark_alpha[_mark_scan] * f
				d.modulate = c
	_decal_scan += 1
	if not _scorches.is_empty():
		var i := _decal_scan % _scorches.size()
		var d := _scorches[i]
		if d.visible:
			var f := _fade(_now - _scorch_born[i], SCORCH_LIFE)
			d.visible = f > 0.0
			d.modulate.a = 0.95 * f
	if not _holes.is_empty():
		for j in 4:
			var i := (_decal_scan * 4 + j) % _holes.size()
			var d := _holes[i]
			if d.visible:
				var f := _fade(_now - _hole_born[i], HOLE_LIFE)
				d.visible = f > 0.0
				d.modulate.a = 0.9 * f


static func _fade(age: float, life: Vector2) -> float:
	return 1.0 - clampf((age - life.x) / life.y, 0.0, 1.0)


# ================================================================ vehicle emitters
## Dust, mud clods, snow or water thrown up and back from a wheel or track of a moving vehicle. Add the returned
## node where the wheels/tracks touch the ground (set its position), then call set_spray() every frame.
func spray_emitter(parent: Node3D) -> Node:
	return _add_vemitter(parent, 0, "FxSpray")


## amount 0..1 (from speed and wheel slip); surface as impact().
func set_spray(em: Node, amount: float, surface: String) -> void:
	if not is_instance_valid(em):
		return
	var e := em as VehicleEmitter
	if e:
		e.amount = clampf(amount, 0.0, 1.0)
		e.surface = surface


## Engine exhaust and damage smoke. Place the returned node at the exhaust or engine deck.
func exhaust_emitter(parent: Node3D) -> Node:
	return _add_vemitter(parent, 1, "FxExhaust")


## throttle 0..1 (a jump gives a black puff); damage 0..1: >= 0.5 grey smoke, >= 0.75 thick black smoke and flames.
func set_exhaust(em: Node, throttle: float, damage: float) -> void:
	if not is_instance_valid(em):
		return
	var e := em as VehicleEmitter
	if e:
		e.throttle = clampf(throttle, 0.0, 1.0)
		e.damage = clampf(damage, 0.0, 1.0)


## Bow wave and foam trail for a vehicle moving through water. Place the returned node at the bow, at the waterline.
func wake_emitter(parent: Node3D) -> Node:
	return _add_vemitter(parent, 2, "FxWake")


func set_wake(em: Node, amount: float) -> void:
	if not is_instance_valid(em):
		return
	var e := em as VehicleEmitter
	if e:
		e.amount = clampf(amount, 0.0, 1.0)


func _add_vemitter(parent: Node3D, kind: int, nm: String) -> Node:
	_ensure()
	var e := VehicleEmitter.new()
	e.name = nm
	e.kind = kind
	if is_instance_valid(parent):
		parent.add_child(e)
	_vem.append(e)
	return e


func _update_vemitters(dt: float) -> void:
	var i := 0
	var budget_puff := clampf((1.0 - _load(PUFF)) / 0.3, 0.2, 1.0)
	while i < _vem.size():
		var raw = _vem[i]
		if not is_instance_valid(raw):
			_vem.remove_at(i)
			continue
		var e: VehicleEmitter = raw
		i += 1
		if not e.is_inside_tree():
			e.fresh = true
			continue
		var p := e.global_position
		if e.fresh:
			e.fresh = false
			e.last = p
			continue
		var seg := p - e.last
		e.vel = e.vel.lerp(seg / maxf(dt, 0.001), 0.3)
		var d2 := p.distance_squared_to(_cam_pos)
		match e.kind:
			0:
				if e.amount > 0.01 and d2 < 380.0 * 380.0:
					_spray(e, p, dt, _dist_lod(p, 380.0) * _q * budget_puff)
			1:
				if d2 < 1500.0 * 1500.0:
					_exhaust(e, p, seg, dt, _dist_lod(p, 1500.0) * _q * budget_puff)
			2:
				if e.amount > 0.01 and d2 < 500.0 * 500.0:
					_wake(e, p, dt, _dist_lod(p, 500.0) * _q * budget_puff)
		e.last = p
		e.last_throttle = e.throttle


func _spray(e: VehicleEmitter, p: Vector3, dt: float, q: float) -> void:
	var pal: Array = _pal.get(e.surface, _pal["dirt"])
	var a := e.amount
	var spd := e.vel.length()
	var back := -e.vel / spd if spd > 0.5 else e.global_basis.z.normalized()
	var side := back.cross(Vector3.UP).normalized()
	var dust_rate := 14.0
	var bit_rate := 10.0
	match e.surface:
		"sand":
			dust_rate = 22.0
			bit_rate = 16.0
		"snow":
			dust_rate = 18.0
			bit_rate = 16.0
		"mud":
			dust_rate = 3.0
			bit_rate = 34.0
		"grass":
			dust_rate = 7.0
			bit_rate = 8.0
		"water":
			dust_rate = 6.0
			bit_rate = 40.0
		"rock", "concrete":
			dust_rate = 6.0
			bit_rate = 3.0
		"metal", "wood", "soldier":
			return
	e.acc_a += dust_rate * a * q * dt
	e.acc_b += bit_rate * a * q * dt
	var big := 1.4 if e.surface == "sand" else 1.0
	while e.acc_a >= 1.0:
		e.acc_a -= 1.0
		var c: Color = _jit(pal[0], 0.1)
		c.a *= 0.35 + 0.4 * a
		var vel := back * randf_range(0.5, 2.5) * (0.4 + a) + Vector3.UP * randf_range(0.8, 2.5) * a + side * randf_range(-1.0, 1.0)
		_puff(p + side * randf_range(-0.35, 0.35) + Vector3.UP * 0.3, vel, c, 0.6, randf_range(2.6, 4.0) * big,
			randf_range(2.5, 4.0) * big, 0.35, 1.5, 0.0, 3.0)
	while e.acc_b >= 1.0:
		e.acc_b -= 1.0
		var vel := back * randf_range(2.0, 6.0) * (0.5 + a) + Vector3.UP * randf_range(2.0, 5.5) * a + side * randf_range(-1.2, 1.2)
		var w := randf_range(0.05, 0.12) if e.surface == "mud" else randf_range(0.03, 0.07)
		_drop(p + side * randf_range(-0.3, 0.3) + Vector3.UP * 0.15, vel, _jit(pal[1], 0.2), randf_range(0.9, 1.4), w, 1.0, 0.4, 0.015,
			p.y - 0.4)


func _exhaust(e: VehicleEmitter, p: Vector3, seg: Vector3, dt: float, q: float) -> void:
	var up := e.global_basis.y.normalized()
	var spd := e.vel.length()
	# thin exhaust: only worth it near the camera
	if p.distance_squared_to(_cam_pos) < 160.0 * 160.0:
		e.acc_a += (5.0 + 14.0 * e.throttle) * q * dt
		while e.acc_a >= 1.0:
			e.acc_a -= 1.0
			var c: Color = _c.C_EXHAUST
			c.a = 0.08 + 0.14 * e.throttle
			_puff(p - seg * randf(), up * randf_range(1.0, 2.0) + _sphere() * 0.4, c, 0.15, randf_range(0.7, 1.1), randf_range(0.9, 1.5),
				0.6, 3.0, 0.0, 3.0)
		if e.throttle - e.last_throttle > 0.2 or (e.throttle > 0.7 and e.last_throttle < 0.3):
			for j in 5:
				var c: Color = _c.C_SMOKE_BLACK
				c.a = 0.55
				_puff(p, up * randf_range(1.5, 3.5) + _sphere() * 0.8, c, 0.3, randf_range(1.4, 2.0), randf_range(1.6, 2.4), 0.8, 2.5, 0.0, 4.0)
	if e.damage < 0.5:
		return
	if e.damage >= 0.99 and e.throttle < 0.05 and spd < 1.0 and _wreck_near(p, 7.0):
		return    # a burning wreck: its wreck_fire already makes the fire and the smoke column
	# damage smoke: spread along the path so fast aircraft leave a continuous trail
	var heavy := e.damage >= 0.75
	var spacing := 2.5 if heavy else 3.0
	var rate := (9.0 if heavy else 5.0 + 6.0 * (e.damage - 0.5))
	var want := rate * q * dt
	if spd > 15.0:
		want = maxf(want, seg.length() / spacing * q)
	e.acc_b += want
	var nsm := mini(int(e.acc_b), 6)
	e.acc_b -= nsm
	if e.acc_b > 6.0:
		e.acc_b = 0.0
	for j in nsm:
		var pp := p - seg * randf()
		if heavy:
			_puff(pp, up * randf_range(1.5, 3.0) + _sphere() * 0.6, _jit(_c.C_SMOKE_BLACK, 0.2), 0.8, randf_range(4.0, 6.0),
				randf_range(6.0, 9.0), 2.8, 1.2, 1.2, 3.0)
		else:
			_puff(pp, up * randf_range(1.0, 2.5) + _sphere() * 0.5, _jit(_c.C_SMOKE_GREY, 0.15), 0.5, randf_range(3.0, 4.2),
				randf_range(4.0, 6.0), 2.0, 1.2, 0.0, 3.0)
	if heavy:
		e.acc_c += 22.0 * q * dt + (seg.length() / 1.5 * q if spd > 15.0 else 0.0)
		var nf := mini(int(e.acc_c), 8)
		e.acc_c -= nf
		for j in nf:
			_fire(p - seg * randf() + _sphere() * 0.3, up * randf_range(1.0, 3.0), 0.5, randf_range(0.9, 1.3), randf_range(0.35, 0.6),
				2.5, 3.0, randf_range(4.0, 6.0), 0.9, 0.6)


func _wake(e: VehicleEmitter, p: Vector3, dt: float, q: float) -> void:
	var a := e.amount
	var spd := e.vel.length()
	var fwd := e.vel / spd if spd > 0.3 else -e.global_basis.z.normalized()
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3.FORWARD
	var side := fwd.cross(Vector3.UP).normalized()
	e.acc_a += 40.0 * a * q * dt
	e.acc_b += (6.0 + 3.0 * spd) * a * q * dt
	e.acc_c += 5.0 * a * q * dt
	while e.acc_a >= 1.0:
		e.acc_a -= 1.0
		var sd := -1.0 if randf() < 0.5 else 1.0
		var vel := side * sd * randf_range(2.0, 4.5) * (0.5 + a) + Vector3.UP * randf_range(1.5, 3.5) * a + fwd * spd * 0.3
		_drop(p + side * sd * randf_range(0.2, 0.8), vel, _jit(_c.C_WATER, 0.05), 1.0, randf_range(0.06, 0.12), 1.0, 0.5, 0.02, p.y - 0.1)
	while e.acc_b >= 1.0:
		e.acc_b -= 1.0
		var sd := -1.0 if randf() < 0.5 else 1.0
		var c: Color = _jit(_c.C_FOAM, 0.04)
		c.a = 0.45
		_puff(Vector3(p.x, p.y + 0.06, p.z) + side * sd * randf_range(0.2, 1.0) - fwd * randf_range(0.0, 2.0),
			side * sd * randf_range(0.8, 2.0), c, 1.4, randf_range(4.0, 5.5), randf_range(7.0, 10.0), 0.0, 0.8,
			0.0, 2.5, 0.1, true, 0.1)
	while e.acc_c >= 1.0:
		e.acc_c -= 1.0
		var c: Color = _c.C_SPRAY
		c.a = 0.35 * a
		_puff(p + side * randf_range(-1.0, 1.0) + Vector3.UP * 0.4, Vector3.UP * randf_range(0.5, 1.5), c, 0.5, randf_range(1.8, 2.6),
			randf_range(1.2, 2.0), 0.2, 2.0, 0.0, 4.0)


# ================================================================ rotor wash, wrecks, flares
## Dust (or spray, snow) blown outward along the ground under a helicopter. Call every frame while it is low
## (below ~40 m), with strength 0..1 and pos = the ground point under it.
func rotor_wash(pos: Vector3, strength: float, surface: String) -> void:
	_ensure()
	var st := clampf(strength, 0.0, 1.0)
	if st <= 0.02 or pos.distance_squared_to(_cam_pos) > 450.0 * 450.0:
		return
	var dt := get_process_delta_time()
	var q := _dist_lod(pos, 450.0) * _q * clampf((1.0 - _load(PUFF)) / 0.3, 0.2, 1.0)
	var pal: Array = _pal.get(surface, _pal["dirt"])
	var water := surface == "water"
	var rate := 26.0 * st * q * (0.5 if surface == "grass" else 1.0)
	for i in _poisson(rate * dt):
		var a := randf() * TAU
		var d := Vector3(cos(a), 0.0, sin(a))
		var r := randf_range(2.0, 7.0) * (0.6 + 0.4 * st)
		var c: Color = _c.C_SPRAY if water else _jit(pal[0], 0.1)
		c.a *= 0.4 + 0.4 * st
		_puff(pos + d * r + Vector3.UP * 0.5, d * randf_range(7.0, 16.0) * st + Vector3.UP * 0.6, c, 1.0, randf_range(3.5, 5.5),
			randf_range(1.6, 2.8), 0.3, 1.4, 0.0, 4.0, 0.5, false, 0.5)
	if water:
		for i in _poisson(40.0 * st * q * dt):
			var a := randf() * TAU
			var d := Vector3(cos(a), 0.0, sin(a))
			_drop(pos + d * randf_range(2.0, 6.0), d * randf_range(5.0, 12.0) * st + Vector3.UP * randf_range(1.0, 3.0), _jit(_c.C_WATER, 0.05),
				1.2, randf_range(0.05, 0.1), 1.0, 0.6, 0.02, pos.y - 0.05)
		for i in _poisson(5.0 * st * q * dt):
			var a := randf() * TAU
			var d := Vector3(cos(a), 0.0, sin(a))
			_puff(pos + d * randf_range(2.0, 5.0) + Vector3.UP * 0.06, d * randf_range(3.0, 6.0) * st, _jit(_c.C_FOAM, 0.04), 1.5,
				randf_range(4.0, 6.0), randf_range(3.0, 5.0), 0.0, 1.0, 0.0, 3.0, 0.1, true, 0.1)
	elif surface == "grass" or surface == "dirt" or surface == "mud":
		for i in _poisson(10.0 * st * q * dt):
			var a := randf() * TAU
			var d := Vector3(cos(a), 0.0, sin(a))
			_drop(pos + d * randf_range(2.0, 6.0) + Vector3.UP * 0.1, d * randf_range(6.0, 12.0) * st + Vector3.UP * randf_range(0.5, 2.0),
				_jit(pal[1], 0.2), 1.0, randf_range(0.02, 0.05), 0.6, 1.0, 0.02, pos.y - 0.1)


## Fire and a tall column of black smoke rising and leaning with the wind, slowly dying out.
## size on the explosion scale: 2.5 = a burning tank. A second call at the same spot within a few seconds (e.g. the
## game's own call after explosion(..., "vehicle"), which starts one too) makes the fire bigger/longer instead.
func wreck_fire(pos: Vector3, size: float, seconds: float = 60.0) -> void:
	_ensure()
	var ws := clampf(size / 2.5, 0.2, 3.0)
	for o: Wreck in _wrecks:
		if o.t < 3.0 and o.p.distance_squared_to(pos) < 25.0:
			o.s = maxf(o.s, ws)
			o.d = maxf(o.d, o.t + maxf(seconds, 2.0))
			return
	if _wrecks.size() >= MAX_WRECKS:
		_wrecks.remove_at(0)
	var w := Wreck.new()
	w.p = pos
	w.s = ws
	w.d = maxf(seconds, 2.0)
	_wrecks.append(w)


func _wreck_near(p: Vector3, r: float) -> bool:
	for w: Wreck in _wrecks:
		if w.p.distance_squared_to(p) < r * r:
			return true
	return false


func _update_wrecks(dt: float) -> void:
	var i := 0
	var budget := clampf((1.0 - _load(PUFF)) / 0.3, 0.3, 1.0)
	while i < _wrecks.size():
		var w: Wreck = _wrecks[i]
		w.t += dt
		if w.t >= w.d:
			_wrecks.remove_at(i)
			continue
		i += 1
		var dist := w.p.distance_to(_cam_pos)
		var ramp := smoothstep(0.0, 0.8, w.t)
		var dying := 1.0 - smoothstep(0.5, 1.0, w.t / w.d)
		var inten := ramp * dying
		var s := w.s
		var far := clampf(dist / 400.0, 1.0, 3.0)    # far away: fewer, bigger particles
		var q := _q
		# flames
		if dist < 2000.0:
			w.af += 26.0 * s * inten * q * dt / far
			while w.af >= 1.0:
				w.af -= 1.0
				var off := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)) * 1.1 * s
				_fire(w.p + off + Vector3.UP * randf_range(0.2, 0.8) * s, Vector3.UP * randf_range(0.5, 2.0), 0.9 * s * sqrt(far),
					randf_range(1.6, 2.4) * s * sqrt(far), randf_range(0.5, 1.0), 3.2, 2.0, randf_range(4.0, 6.0) * (0.5 + 0.5 * inten),
					0.92, 0.65)
		# the smoke column
		w.asmoke += (3.2 + 1.6 * s) * (0.35 + 0.65 * inten) * q * minf(budget * 1.2, 1.0) * dt / sqrt(far)
		while w.asmoke >= 1.0:
			w.asmoke -= 1.0
			var col: Color = _c.C_SMOKE_BLACK.lerp(_c.C_SMOKE_GREY, (1.0 - dying) * 0.8)
			col.a = 0.85 * (0.5 + 0.5 * inten)
			var off := Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8)) * s
			_puff(w.p + off + Vector3.UP * (1.2 * s + randf_range(0.0, 1.0)), Vector3.UP * randf_range(1.5, 3.0) + _sphere() * 0.5,
				_jit(col, 0.15), 1.4 * s * sqrt(far), randf_range(7.0, 10.0) * s * sqrt(far), randf_range(14.0, 20.0) * budget,
				3.2 + 0.6 * s, 0.7, 1.4 * inten, 2.3, 0.15)
		# embers
		if dist < 250.0:
			w.ae += 5.0 * s * inten * dt
			while w.ae >= 1.0:
				w.ae -= 1.0
				_spark(w.p + Vector3(randf_range(-1, 1), randf_range(0.5, 1.5), randf_range(-1, 1)) * s,
					Vector3(randf_range(-1.5, 1.5), randf_range(3.0, 7.0), randf_range(-1.5, 1.5)) + wind * 0.5,
					randf_range(1.0, 2.5), 0.02, randf_range(4.0, 7.0), _c.C_EMBER, -0.05, 0.8, 0.02, 0.04)


func _update_wreck_lights(dt: float) -> void:
	_wlight_timer -= dt
	if _wlight_timer <= 0.0:
		_wlight_timer = 0.3
		var order := _wrecks.duplicate()
		order.sort_custom(func(a: Wreck, b: Wreck) -> bool:
			return a.p.distance_squared_to(_cam_pos) < b.p.distance_squared_to(_cam_pos))
		for i in MAX_WRECK_LIGHTS:
			var w: Wreck = order[i] if i < order.size() else null
			if w and w.p.distance_squared_to(_cam_pos) > 260.0 * 260.0:
				w = null
			_wlight_of[i] = w
	for i in MAX_WRECK_LIGHTS:
		var w: Wreck = _wlight_of[i]
		var l := _wlights[i]
		if w == null or w.t >= w.d:
			l.visible = false
			continue
		var inten := smoothstep(0.0, 0.8, w.t) * (1.0 - smoothstep(0.5, 1.0, w.t / w.d))
		var flick := 0.75 + 0.15 * sin(_now * 13.0 + i * 3.0) + 0.1 * sin(_now * 31.0 + i)
		l.global_position = w.p + Vector3.UP * (2.5 * w.s + 1.0)
		l.light_color = L_FIRE
		l.omni_range = 10.0 + 7.0 * w.s
		l.light_energy = 1.8 * w.s * inten * flick
		l.visible = inten > 0.02


## Decoy flares popping out of an aircraft: bright burning balls falling with smoke trails (8 flares in pairs).
func flares(node: Node3D) -> void:
	_ensure()
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	var f := FlareSeq.new()
	f.node = node
	f.last = node.global_position
	var lv = node.get("linear_velocity")
	var cv = node.get("velocity")
	if lv is Vector3:
		f.vel = lv
		f.measured = true
	elif cv is Vector3:
		f.vel = cv
		f.measured = true
	f.next = 0.0 if f.measured else 0.02
	_flare_seqs.append(f)


func _update_flares(dt: float) -> void:
	var i := 0
	while i < _flare_seqs.size():
		var f: FlareSeq = _flare_seqs[i]
		if not is_instance_valid(f.node) or not f.node.is_inside_tree() or f.left <= 0:
			_flare_seqs.remove_at(i)
			continue
		i += 1
		var p := f.node.global_position
		if dt > 0.0:
			var v := (p - f.last) / dt
			f.vel = v if not f.measured else f.vel.lerp(v, 0.5)
			f.measured = true
		f.last = p
		f.t += dt
		if f.t < f.next:
			continue
		f.next = f.t + 0.16
		var b := f.node.global_basis.orthonormalized()
		for sd: float in [-1.0, 1.0]:
			var ej := b.x * sd * randf_range(10.0, 16.0) - b.y * randf_range(6.0, 10.0) + b.z * randf_range(2.0, 6.0)
			_streamer(p + b.x * sd * 0.8 - b.y * 0.5, f.vel + ej, randf_range(3.0, 4.5), 1, -1e9)
			f.left -= 1
		if p.distance_squared_to(_cam_pos) < 800.0 * 800.0:
			_light(p - b.y * 2.0, Color(1.0, 0.85, 0.6), 4.0, 25.0, 0.4)


func _streamer(p: Vector3, v: Vector3, life: float, kind: int, floor_y: float, col: Color = Color.BLACK, sz: float = 1.0) -> void:
	if _streamers.size() >= MAX_STREAMERS:
		_streamers.remove_at(0)
	var s := Streamer.new()
	s.p = p
	s.v = v
	s.life = life
	s.kind = kind
	s.floor_y = floor_y
	s.col = col
	s.sz = sz
	_streamers.append(s)


func _update_streamers(dt: float) -> void:
	var i := 0
	while i < _streamers.size():
		var s: Streamer = _streamers[i]
		s.age += dt
		var old := s.p
		if s.kind == 1:
			# flare: slows quickly in the air, falls slowly, burns white-hot
			s.v.y -= 9.8 * 0.45 * dt
			s.v *= exp(-1.3 * dt)
		else:
			s.v.y -= 9.8 * dt
			s.v *= exp(-0.25 * dt)
		s.p += s.v * dt
		if s.age >= s.life or s.p.y < s.floor_y:
			_streamers.remove_at(i)
			continue
		i += 1
		var fade := 1.0 - smoothstep(0.6, 1.0, s.age / s.life)
		var seg := s.p - old
		if s.kind == 2:
			# dirt jet: the clod itself is a dark speck; the dust it sheds draws the jet
			s.acc += seg.length()
			var gap := 0.22 * s.sz + 0.15
			while s.acc > gap:
				s.acc -= gap
				var c := s.col
				c.a *= 0.5 * fade
				_puff(s.p - seg * randf(), s.v * 0.12 + _sphere() * 0.4, c, 0.7 * s.sz, randf_range(2.0, 3.0) * s.sz,
					randf_range(2.5, 4.0), 0.2, 2.0, 0.0, 6.0)
			continue
		if s.kind == 1:
			_fire(s.p, s.v * 0.5, 1.6, 1.2, 0.05, 0.0, 0.0, 22.0 * fade + 4.0, 1.0, 0.0)
			s.acc += seg.length()
			while s.acc > 0.9:
				s.acc -= 0.9
				var c: Color = _c.C_TRAIL
				c.a = 0.7 * fade
				_puff(s.p - seg * randf(), _sphere() * 0.4, c, 0.5, randf_range(2.5, 3.5), randf_range(3.0, 4.5), 0.2, 1.5, 1.0, 2.5,
					0.3, false, 1.0, TRAIL)
		else:
			var nfl := clampi(int(ceil(seg.length() / 0.4)), 1, 4)
			for j in nfl:
				_fire(s.p - seg * ((j + randf()) / nfl), s.v * 0.1, 0.5, 0.95, 0.3, 1.0, 2.0, 3.0 * fade, 0.78, 0.6)
			s.acc += seg.length()
			while s.acc > 0.35:
				s.acc -= 0.35
				var c: Color = _jit(_c.C_SMOKE_BLACK, 0.2)
				c.a = 0.55 * fade
				_puff(s.p - seg * randf(), _sphere() * 0.3, c, 0.6, randf_range(2.2, 3.4), randf_range(3.0, 5.0),
					1.0, 1.5, 1.2, 4.0, 0.4, false, 1.0, TRAIL)


# ================================================================ tracers
## Glowing material for bullet tracers (quads or boxes stretched along the bullet path: UV.x across, UV.y along).
## Additive and unshaded with a white-hot core; instance colour tints it (white = orange), alpha dims it.
func tracer_material() -> Material:
	if _tracer_mat == null:
		_tracer_mat = ShaderMaterial.new()
		_tracer_mat.shader = preload("res://shaders/fx_tracer.gdshader")
		_tracer_mat.render_priority = 4
	return _tracer_mat


# ================================================================ every frame
var _cpu_us := 0.0            # time this node spent in _process last frame (microseconds)
var _emits := 0                # particles emitted since the last stats() call


## The glowing cards (fire, sparks, flashes, tracers) dim with distance by the level's own haze.
var _haze_set := false

func _set_haze() -> void:
	_haze_set = true
	var e: Environment = get_viewport().find_world_3d().environment
	var h := e.fog_density if e and e.fog_enabled else 0.0
	for m in [_em[FIRE].material_override, _em[SPARK].material_override, _flash_material(), tracer_material()]:
		(m as ShaderMaterial).set_shader_parameter("haze", h)


func _process(dt: float) -> void:
	if not _haze_set and _built:
		_set_haze()
	var t0 := Time.get_ticks_usec()
	_now += dt
	var cam := get_viewport().get_camera_3d()
	_has_cam = cam != null and not full_detail
	if cam:
		_cam_pos = cam.global_position
		_cam_fwd = -cam.global_basis.z
	_update_budget()
	_update_lights(dt)
	_update_later()
	_update_flashes()
	_update_streamers(dt)
	_update_flares(dt)
	_update_trails(dt)
	_update_vemitters(dt)
	_update_wrecks(dt)
	_update_wreck_lights(dt)
	_update_dust(dt)
	_update_decals()
	_cpu_us = Time.get_ticks_usec() - t0


func _update_later() -> void:
	var i := 0
	while i < _later.size():
		var e: Array = _later[i]
		if _now >= e[0]:
			_later.remove_at(i)
			var cb: Callable = e[1]
			cb.call()
		else:
			i += 1


func _update_flashes() -> void:
	var i := 0
	while i < _flashes.size():
		var e: Array = _flashes[i]
		var fl = e[0]
		if not is_instance_valid(fl):
			_flashes.remove_at(i)
			continue
		if _now >= e[1]:
			(fl as MeshInstance3D).visible = false
			_flashes.remove_at(i)
			continue
		i += 1


## A short flash of light. col is sRGB (light colours are not made linear).
func _light(p: Vector3, col: Color, energy: float, rng: float, dur: float) -> void:
	if _has_cam and p.distance_squared_to(_cam_pos) > 700.0 * 700.0:
		return
	var best := 0
	var best_k := -1.0
	for i in MAX_LIGHTS:
		var k := _lt[i] / maxf(_ld[i], 0.001)
		if k >= 1.0:
			best = i
			break
		if k > best_k:
			best_k = k
			best = i
	var l := _lights[best]
	l.global_position = p
	l.light_color = col
	l.omni_range = rng
	l.light_energy = energy
	l.visible = true
	_lt[best] = 0.0
	_ld[best] = dur
	_le[best] = energy


func _update_lights(dt: float) -> void:
	for i in MAX_LIGHTS:
		if _lt[i] >= _ld[i]:
			continue
		_lt[i] += dt
		var k := _lt[i] / _ld[i]
		var l := _lights[i]
		if k >= 1.0:
			l.visible = false
		else:
			l.light_energy = _le[i] * (1.0 - k) * (1.0 - k)


func _update_budget() -> void:
	var cur := int(_now * 4.0)
	if cur - _bucket_at > 128:
		_bucket_at = cur - 128
	while _bucket_at < cur:
		_bucket_at += 1
		var b := _bucket_at & 127
		for e in POOL_SIZE.size():
			var j := e * 128 + b
			_live[e] -= _buckets[j]
			_buckets[j] = 0
		for e in POOL_SIZE.size():
			if _live[e] < 0:
				_live[e] = 0


func _count(e: int, life: float) -> void:
	_buckets[e * 128 + (int((_now + life) * 4.0) & 127)] += 1
	_live[e] += 1
	_emits += 1


func _load(e: int) -> float:
	return float(_live[e]) / float(POOL_SIZE[e])


## Live particles per pool (rough), lights in use and marks laid: for testing.
func stats() -> Dictionary:
	var lights := 0
	for l in _lights:
		if l.visible:
			lights += 1
	var e := _emits
	_emits = 0
	return {"smoke": _live[PUFF], "trail": _live[TRAIL], "fire": _live[FIRE], "sparks": _live[SPARK], "bits": _live[DROP],
		"debris": _live[DEBRIS], "lights": lights, "marks": _marks.size(), "wrecks": _wrecks.size(), "trails": _trails.size(),
		"emitters": _vem.size(), "cpu_ms": _cpu_us / 1000.0, "emitted": e}


# ================================================================ giant monsters (monster.gd)
## Fire breath: call every frame while it breathes. from = the mouth, dir = where the flame goes, reach in metres.
func monster_fire(from: Vector3, dir: Vector3, reach: float) -> void:
	_ensure()
	var dt := get_process_delta_time()
	var q := _dist_lod(from, 900.0) * _q * clampf((1.0 - _load(FIRE)) / 0.3, 0.25, 1.0)
	var d := dir.normalized()
	var tt := _tangents(d)
	var t1: Vector3 = tt[0]
	var t2: Vector3 = tt[1]
	var sp := reach * 1.15
	for i in _poisson(160.0 * q * dt):
		var c := _cone(d, t1, t2, 0.16)
		var v := c * randf_range(0.75, 1.0) * sp
		_fire(from + c * randf_range(0.0, 3.0), v, 1.4, randf_range(5.0, 8.5), randf_range(0.7, 1.05), 1.5, 0.9,
			randf_range(3.5, 6.0), randf_range(0.8, 1.0), 0.6, 1.2)
	for i in _poisson(26.0 * q * dt):
		var c := _cone(d, t1, t2, 0.22)
		_puff(from + c * reach * randf_range(0.5, 0.9), c * 6.0 + Vector3.UP * 4.0, _jit(_c.C_SMOKE_DARK, 0.25), 3.0,
			randf_range(7.0, 11.0), randf_range(4.0, 7.0), 2.5, 1.0, 1.5, 6.0)
	for i in _poisson(40.0 * q * dt):
		var c := _cone(d, t1, t2, 0.25)
		_spark(from + c * randf_range(2.0, 10.0), c * randf_range(0.5, 0.9) * sp + Vector3.UP * 3.0, randf_range(0.6, 1.4), 0.06,
			randf_range(5.0, 9.0), _c.C_EMBER, 0.6, 0.5, 0.03, 0.05)
	if randf() < dt * 6.0:
		_light(from + d * reach * 0.4, L_FIRE, 8.0, reach * 0.9, 0.25)


## A giant foot, fist, tail or body hitting the ground: a ring of dust rolling out to radius r, dirt thrown up.
func shockwave(pos: Vector3, r: float, surface: String) -> void:
	_ensure()
	if pos.distance_squared_to(_cam_pos) > 1500.0 * 1500.0:
		return
	var q := _dist_lod(pos, 1200.0) * _q
	var pal: Array = _pal.get(surface, _pal["dirt"])
	var n := _n(28.0 + r * 0.8, q)
	for i in n:
		var a := TAU * (i + randf() * 0.6) / maxf(float(n), 1.0)
		var d := Vector3(cos(a), 0.0, sin(a))
		var c: Color = _jit(pal[0], 0.12)
		_puff(pos + d * randf_range(2.0, 5.0) + Vector3.UP * 1.0, d * randf_range(0.8, 1.15) * r * 0.9 + Vector3.UP * 1.5, c,
			3.0, randf_range(6.0, 10.0), randf_range(4.0, 7.0), 0.3, 1.6, 0.0, 5.0)
	for i in _n(10.0 + r * 0.3, q):
		var d := Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)).normalized()
		_puff(pos + d * randf_range(0.0, r * 0.4) + Vector3.UP * 2.0, Vector3.UP * randf_range(4.0, 12.0) + d * 3.0,
			_jit(pal[0], 0.15), 3.0, randf_range(7.0, 12.0), randf_range(5.0, 8.0), 0.4, 1.8, 0.0, 6.0)
	for i in _n(30.0 + r, q):
		var d := Vector3(randf_range(-1, 1), randf_range(0.6, 1.6), randf_range(-1, 1)).normalized()
		_drop(pos + d * randf_range(1.0, r * 0.3), d * randf_range(6.0, 16.0), _jit(pal[1], 0.3), randf_range(1.6, 3.0),
			randf_range(0.1, 0.3), 1.0, 0.25, 0.012, pos.y - 0.3)
	for i in _n(6.0 + r * 0.2, q):
		var d := Vector3(randf_range(-1, 1), randf_range(0.8, 1.6), randf_range(-1, 1)).normalized()
		var cs := randf_range(0.2, 0.6)
		_chunk(pos + d * 2.0, d * randf_range(5.0, 12.0), _jit(pal[2], 0.25), Vector3(cs, cs * 0.8, cs), randf_range(3.0, 5.0), pos.y - 0.3, 0.3)
	scorch(pos + Vector3.UP * 0.2, Vector3.UP, clampf(r / 6.0, 2.0, 6.0))


## The Burrower swimming under the sand: a low rolling wake of dust and grit. strength 0..1, every frame.
func sand_trail(pos: Vector3, strength: float) -> void:
	_ensure()
	if pos.distance_squared_to(_cam_pos) > 1200.0 * 1200.0:
		return
	var dt := get_process_delta_time()
	var q := _dist_lod(pos, 1000.0) * _q * clampf((1.0 - _load(PUFF)) / 0.3, 0.2, 1.0)
	var pal: Array = _pal.get(_ground_surface, _pal["sand"])
	for i in _poisson(30.0 * strength * q * dt):
		var d := Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)).normalized()
		_puff(pos + d * randf_range(1.0, 6.0) + Vector3.UP * 0.6, d * randf_range(2.0, 6.0) + Vector3.UP * randf_range(1.0, 4.0),
			_jit(pal[0], 0.12), 2.0, randf_range(5.0, 8.0), randf_range(2.5, 4.5), 0.3, 1.6, 0.0, 5.0)
	for i in _poisson(40.0 * strength * q * dt):
		var d := Vector3(randf_range(-1, 1), randf_range(0.5, 1.2), randf_range(-1, 1)).normalized()
		_drop(pos + d * randf_range(0.5, 4.0), d * randf_range(3.0, 8.0), _jit(pal[1], 0.25), randf_range(0.8, 1.6),
			randf_range(0.05, 0.14), 1.0, 0.3, 0.012, pos.y - 0.2)


## The ground starting to shake where the worm will burst up: dust jumping in a ring of radius r. Call ~4x a second.
func shake_ring(pos: Vector3, r: float) -> void:
	_ensure()
	var q := _dist_lod(pos, 900.0) * _q
	var pal: Array = _pal.get(_ground_surface, _pal["sand"])
	var n := _n(14.0, q)
	for i in n:
		var a := TAU * (i + randf()) / maxf(float(n), 1.0)
		var d := Vector3(cos(a), 0.0, sin(a))
		_puff(pos + d * r * randf_range(0.85, 1.05) + Vector3.UP * 0.3, Vector3.UP * randf_range(1.5, 4.0), _jit(pal[0], 0.1),
			1.5, randf_range(3.0, 4.5), randf_range(1.5, 2.5), 0.2, 2.0, 0.0, 4.0)
	for i in _n(18.0, q):
		var d := Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1))
		_drop(pos + d * r + Vector3.UP * 0.1, Vector3.UP * randf_range(2.0, 5.0), _jit(pal[1], 0.2), randf_range(0.5, 0.9),
			randf_range(0.05, 0.12), 1.0, 0.2, 0.01, pos.y - 0.2)


## Duskwing's glowing dust: a shimmering cloud of radius r that lingers for `seconds` (sparkles until then).
func glow_dust(pos: Vector3, r: float, seconds: float) -> void:
	_ensure()
	var q := _dist_lod(pos, 1500.0) * _q
	for i in _n(40.0, q):
		var d := Vector3(randf_range(-1, 1), randf_range(0.0, 0.5), randf_range(-1, 1)).normalized()
		var c := Color(0.85, 0.72, 0.95, 0.35).lerp(Color(0.95, 0.85, 0.5, 0.35), randf())
		_puff(pos + d * randf_range(0.0, r * 0.8) + Vector3.UP * randf_range(1.0, 8.0), d * randf_range(0.5, 2.0), c, 6.0,
			randf_range(12.0, 18.0), minf(seconds + 2.0, 20.0), 0.05, 1.0, 0.6, 2.0, 0.2, false, 0.15)
	_dust.append([pos, r, seconds])


var _dust: Array = []


func _update_dust(dt: float) -> void:
	for i in range(_dust.size() - 1, -1, -1):
		var e: Array = _dust[i]
		e[2] = float(e[2]) - dt
		if float(e[2]) <= 0.0:
			_dust.remove_at(i)
			continue
		var p: Vector3 = e[0]
		var r: float = e[1]
		if p.distance_squared_to(_cam_pos) > 1500.0 * 1500.0:
			continue
		for k in _poisson(70.0 * _q * dt):
			var d := Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1))
			var col := Color(1.0, 0.85, 0.55) if randf() < 0.5 else Color(0.8, 0.6, 1.0)
			_spark(p + d * r * 0.8 + Vector3.UP * randf_range(0.5, 9.0), Vector3(randf_range(-0.5, 0.5), randf_range(0.2, 1.0), randf_range(-0.5, 0.5)),
				randf_range(1.0, 2.0), 0.08, randf_range(6.0, 10.0), col, -0.05, 0.5, 0.0, 0.08)


# ================================================================ particle helpers
func _puff(p: Vector3, v: Vector3, col: Color, s0: float, s1: float, life: float, rise: float, drag: float, heat: float = 0.0,
		growth: float = 3.0, spin: float = 0.3, lies_flat: bool = false, windf: float = 1.0, pool: int = PUFF) -> void:
	life = minf(life, POOL_LIFE[pool])
	var b := Basis(Vector3(s0, s1, life), Vector3(rise, drag, heat), Vector3(randf_range(-spin, spin), growth + (100.0 if lies_flat else 0.0), windf))
	_em[pool].emit_particle(Transform3D(b, p), v, col, Color(randf() * TAU, 0.0, randf(), 0.0), FLAGS)
	_count(pool, life)


func _fire(p: Vector3, v: Vector3, s0: float, s1: float, life: float, rise: float, drag: float, bright: float,
		temp: float = 1.0, occl: float = 0.5, spin: float = 0.8) -> void:
	life = minf(life, POOL_LIFE[FIRE])
	var b := Basis(Vector3(s0, s1, life), Vector3(rise, drag, bright), Vector3(randf_range(-spin, spin), temp, 0.3))
	_em[FIRE].emit_particle(Transform3D(b, p), v, Color(1, 1, 1, occl), Color(randf() * TAU, 0.0, randf(), 0.0), FLAGS)
	_count(FIRE, life)


func _spark(p: Vector3, v: Vector3, life: float, width: float, glow: float, col: Color, grav: float = 1.0, drag: float = 0.6,
		stretch: float = 0.035, min_len: float = 0.05, floor_y: float = -1e9, bounce: float = 0.0) -> void:
	life = minf(life, POOL_LIFE[SPARK])
	var b := Basis(Vector3(life, drag, grav), Vector3(width, stretch, min_len), Vector3(floor_y, bounce, glow))
	var c := col
	c.a = 1.0
	_em[SPARK].emit_particle(Transform3D(b, p), v, c, Color(0.0, 0.0, randf(), 0.0), FLAGS)
	_count(SPARK, life)


func _drop(p: Vector3, v: Vector3, col: Color, life: float, width: float, grav: float = 1.0, drag: float = 0.4,
		stretch: float = 0.02, floor_y: float = -1e9) -> void:
	life = minf(life, POOL_LIFE[DROP])
	var b := Basis(Vector3(life, drag, grav), Vector3(width, stretch, width), Vector3(floor_y, 0.0, 0.0))
	_em[DROP].emit_particle(Transform3D(b, p), v, col, Color(0.0, 0.0, randf(), 0.0), FLAGS)
	_count(DROP, life)


func _chunk(p: Vector3, v: Vector3, col: Color, sz: Vector3, life: float, floor_y: float, bounce: float = 0.3, spin: float = 8.0) -> void:
	life = minf(life, POOL_LIFE[DEBRIS])
	var b := Basis(Vector3(life, 0.1, 1.0), sz, Vector3(floor_y, bounce, randf_range(-spin, spin)))
	_em[DEBRIS].emit_particle(Transform3D(b, p), v, col, Color(0.0, 0.0, randf(), 0.0), FLAGS)
	_count(DEBRIS, life)


## How many particles for `x` wanted at full detail, scaled by `q` (distance and quality); rounds at random.
static func _n(x: float, q: float) -> int:
	var v := x * q
	return int(v) + (1 if randf() < v - floorf(v) else 0)


static func _poisson(x: float) -> int:
	return int(x) + (1 if randf() < x - floorf(x) else 0)


## 1 near the camera, down to 0.3 at `far` metres.
func _dist_lod(p: Vector3, far: float) -> float:
	if not _has_cam:
		return 1.0
	return clampf(1.15 - p.distance_to(_cam_pos) / far, 0.3, 1.0)


## Small hits far away or well behind the camera are not worth drawing.
func _worth(p: Vector3, s: float) -> bool:
	if not _has_cam:
		return true
	var rel := p - _cam_pos
	var d2 := rel.length_squared()
	var reach := 250.0 + 250.0 * s
	if d2 > reach * reach:
		return false
	if s < 2.0 and d2 > 30.0 * 30.0 and rel.dot(_cam_fwd) < -8.0:
		return false
	return true


func _ray_down(from: Vector3, dist: float) -> Dictionary:
	if _space == null:
		var w := get_world_3d()
		if w == null:
			return {}
		_space = w.direct_space_state
	var rq := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * dist, 1)
	return _space.intersect_ray(rq)


static func _safe_normal(n: Vector3) -> Vector3:
	return n.normalized() if n.length_squared() > 1e-6 else Vector3.UP


static func _tangents(n: Vector3) -> Array:
	var a := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var t1 := n.cross(a).normalized()
	return [t1, n.cross(t1)]


## A random direction within `angle` radians of n (t1, t2 = two directions across n).
static func _cone(n: Vector3, t1: Vector3, t2: Vector3, angle: float) -> Vector3:
	var z := lerpf(cos(angle), 1.0, randf())
	var r := sqrt(maxf(0.0, 1.0 - z * z))
	var phi := randf() * TAU
	return n * z + t1 * (r * cos(phi)) + t2 * (r * sin(phi))


static func _sphere() -> Vector3:
	var z := randf_range(-1.0, 1.0)
	var r := sqrt(1.0 - z * z)
	var phi := randf() * TAU
	return Vector3(r * cos(phi), z, r * sin(phi))


static func _jit(c: Color, amt: float) -> Color:
	var k := randf_range(1.0 - amt, 1.0 + amt)
	return Color(c.r * k, c.g * k, c.b * k, c.a)


# ================================================================ small classes
## The node spray_emitter(), exhaust_emitter() and wake_emitter() return. Lives under the vehicle; effects.gd
## reads its place every frame and emits into the shared pools.
class VehicleEmitter extends Node3D:
	var kind := 0              # 0 spray, 1 exhaust, 2 wake
	var amount := 0.0
	var surface := "dirt"
	var throttle := 0.0
	var damage := 0.0
	var last_throttle := 0.0
	var acc_a := 0.0
	var acc_b := 0.0
	var acc_c := 0.0
	var last := Vector3.ZERO
	var vel := Vector3.ZERO
	var fresh := true


## The handle attach_trail() returns.
class Trail extends Node:
	var target: Node3D
	var kind := "missile"
	var last := Vector3.ZERO
	var started := false
	var dead := false
	var age := 0.0
	var flame: MeshInstance3D


class Wreck:
	var p := Vector3.ZERO
	var s := 1.0
	var t := 0.0
	var d := 60.0
	var af := 0.0
	var asmoke := 0.0
	var ae := 0.0


class Streamer:
	var p := Vector3.ZERO
	var v := Vector3.ZERO
	var age := 0.0
	var life := 2.0
	var kind := 0              # 0 burning debris, 1 flare, 2 dirt jet
	var floor_y := -1e9
	var acc := 0.0
	var col := Color.BLACK
	var sz := 1.0


class FlareSeq:
	var node: Node3D
	var left := 8
	var next := 0.0
	var t := 0.0
	var last := Vector3.ZERO
	var vel := Vector3.ZERO
	var measured := false
