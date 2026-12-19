extends RefCounted
## How the world looks: sky, sun, fog and light, the ground's material and the water.
## Everything is made in code: noise textures from FastNoiseLite, shaders in res://shaders/.
## Reach it by preload (no class_name):  const Look := preload("res://scripts/battle/look.gd")
##
##   Look.make_environment(biome, quality) -> Environment      (quality 0 low, 1 high, 2 ultra)
##   Look.setup_sun(sun, biome, quality)                       (a DirectionalLight3D already in the tree or not)
##   Look.terrain_material(biome, splat, map_size, water_level) -> ShaderMaterial
##   Look.water_material(biome) -> ShaderMaterial              (for the flat water plane at water_level)
##   Look.water_plane_mesh() -> Mesh                           (2048 m across, centred on the origin)
##
## Generated textures, shaders and materials are cached in static vars, so a second call costs nothing.
## Biomes: temperate, desert, jungle, snow, mountains, island. Unknown names fall back to temperate.

const TERRAIN_SHADER := preload("res://shaders/terrain_ground.gdshader")
const WATER_SHADER := preload("res://shaders/water_surface.gdshader")
const SKY_SHADER := preload("res://shaders/sky_atmosphere.gdshader")

const TEX := 512    # size of every generated tiling texture
## Generated textures are also kept on disk (user://look_cache/), so only the very first launch pays for them.
## Bump CACHE_VERSION whenever a generator changes, or old pictures will be reused.
const CACHE_DIR := "user://look_cache/"
const CACHE_VERSION := 2

static var _noise_tex: ImageTexture
static var _normal_tex: ImageTexture
static var _wave_tex: ImageTexture
static var _cloud_tex: ImageTexture
static var _sky_mats := {}
static var _water_mats := {}
static var _water_mesh: Mesh
static var _chans := {}


# ---------------------------------------------------------------- the biomes
## Colours are sRGB (as a painter would pick them); the shaders turn them linear.
## sun: elevation and azimuth in degrees (azimuth 0 = the sun is in the south (+Z), 90 = west (-X)... the light
## shines along the node's -Z). fog: exponential density per metre. vol: volumetric fog density near the camera.
const BIOMES := {
	"temperate": {
		"sun_elev": 38.0, "sun_az": 215.0, "sun_color": Color(1.0, 0.93, 0.82), "sun_energy": 2.2,
		"zenith": Color(0.24, 0.45, 0.80), "horizon": Color(0.70, 0.80, 0.90), "haze_color": Color(0.80, 0.84, 0.88),
		"ground": Color(0.30, 0.33, 0.26), "haze": 0.45, "falloff": 4.0, "mie": 0.55, "sky_energy": 1.0,
		"clouds": 0.42, "cloud_soft": 0.3, "cloud_dark": Color(0.55, 0.60, 0.70), "overcast": 0.0, "cloud_scale": 1.0,
		"ambient": 1.0, "exposure": 1.0, "fog": 0.0003, "fog_height_density": 0.0, "aerial": 0.9, "fog_sky": 0.15,
		"vol": 0.0007, "vol_albedo": Color(0.85, 0.88, 0.92), "saturation": 1.06, "contrast": 1.04,
		"terrain": {
			"grass_lush": Color(0.34, 0.41, 0.19), "grass_dry": Color(0.54, 0.51, 0.31), "grass_dark": Color(0.21, 0.28, 0.12),
			"dirt_color": Color(0.43, 0.34, 0.25), "mud_color": Color(0.33, 0.25, 0.16), "road_color": Color(0.52, 0.44, 0.34),
			"sand_color": Color(0.66, 0.59, 0.46), "sand_color2": Color(0.58, 0.51, 0.40), "gravel_color": Color(0.54, 0.51, 0.47),
			"forest_color": Color(0.33, 0.27, 0.18), "leaf_color": Color(0.52, 0.36, 0.18), "rock_color": Color(0.45, 0.42, 0.39),
			"rock_color2": Color(0.30, 0.28, 0.25), "moss_color": Color(0.26, 0.32, 0.12), "snow_color": Color(0.92, 0.94, 0.97),
			"bed_color": Color(0.32, 0.27, 0.20),
			"base_sand": 0.0, "base_snow": 0.0, "snow_line": 9000.0, "rock_slope": 0.74, "dryness": 0.35,
			"dirt_patches": 0.22, "ripples": 0.0, "moss": 0.45, "strata": 0.25,
		},
		"water": {"deep_color": Color(0.10, 0.16, 0.13), "absorption": Vector3(0.55, 0.22, 0.20), "murk": 0.45,
			"murk_color": Color(0.38, 0.33, 0.21), "ripple": 0.32, "waves": 0.18, "foam": 0.35, "ice": 0.0},
	},
	"desert": {
		"sun_elev": 52.0, "sun_az": 200.0, "sun_color": Color(1.0, 0.92, 0.80), "sun_energy": 2.7,
		"zenith": Color(0.30, 0.50, 0.80), "horizon": Color(0.82, 0.80, 0.74), "haze_color": Color(0.88, 0.80, 0.68),
		"ground": Color(0.62, 0.50, 0.36), "haze": 0.75, "falloff": 3.0, "mie": 0.8, "sky_energy": 1.05,
		"clouds": 0.12, "cloud_soft": 0.3, "cloud_dark": Color(0.70, 0.68, 0.70), "overcast": 0.0, "cloud_scale": 0.7,
		"ambient": 0.95, "exposure": 0.92, "fog": 0.0005, "fog_height_density": 0.0, "aerial": 0.85, "fog_sky": 0.2,
		"vol": 0.0011, "vol_albedo": Color(0.92, 0.84, 0.72), "saturation": 1.05, "contrast": 1.05,
		"terrain": {
			"grass_lush": Color(0.50, 0.47, 0.28), "grass_dry": Color(0.62, 0.55, 0.36), "grass_dark": Color(0.38, 0.36, 0.22),
			"dirt_color": Color(0.62, 0.48, 0.34), "mud_color": Color(0.42, 0.32, 0.22), "road_color": Color(0.70, 0.58, 0.44),
			"sand_color": Color(0.84, 0.68, 0.48), "sand_color2": Color(0.76, 0.56, 0.38), "gravel_color": Color(0.60, 0.52, 0.44),
			"forest_color": Color(0.48, 0.40, 0.28), "leaf_color": Color(0.56, 0.46, 0.30), "rock_color": Color(0.66, 0.48, 0.34),
			"rock_color2": Color(0.48, 0.34, 0.25), "moss_color": Color(0.50, 0.45, 0.30), "snow_color": Color(0.92, 0.94, 0.97),
			"bed_color": Color(0.62, 0.52, 0.40),
			"base_sand": 1.0, "base_snow": 0.0, "snow_line": 9000.0, "rock_slope": 0.76, "dryness": 0.9,
			"dirt_patches": 0.1, "ripples": 1.0, "moss": 0.0, "strata": 0.75,
		},
		"water": {"deep_color": Color(0.06, 0.16, 0.15), "absorption": Vector3(0.45, 0.10, 0.10), "murk": 0.15,
			"murk_color": Color(0.45, 0.38, 0.25), "ripple": 0.3, "waves": 0.12, "foam": 0.6, "ice": 0.0},
	},
	"jungle": {
		"sun_elev": 58.0, "sun_az": 160.0, "sun_color": Color(1.0, 0.95, 0.86), "sun_energy": 2.3,
		"zenith": Color(0.30, 0.48, 0.74), "horizon": Color(0.74, 0.80, 0.82), "haze_color": Color(0.78, 0.82, 0.80),
		"ground": Color(0.22, 0.28, 0.18), "haze": 0.8, "falloff": 3.0, "mie": 0.7, "sky_energy": 1.0,
		"clouds": 0.55, "cloud_soft": 0.25, "cloud_dark": Color(0.55, 0.58, 0.62), "overcast": 0.0, "cloud_scale": 1.2,
		"ambient": 1.05, "exposure": 0.98, "fog": 0.0006, "fog_height_density": 0.0, "aerial": 0.9, "fog_sky": 0.25,
		"vol": 0.0021, "vol_albedo": Color(0.86, 0.90, 0.88), "saturation": 1.1, "contrast": 1.04,
		"terrain": {
			"grass_lush": Color(0.20, 0.36, 0.09), "grass_dry": Color(0.36, 0.42, 0.14), "grass_dark": Color(0.10, 0.22, 0.06),
			"dirt_color": Color(0.44, 0.31, 0.21), "mud_color": Color(0.30, 0.22, 0.14), "road_color": Color(0.55, 0.38, 0.26),
			"sand_color": Color(0.60, 0.52, 0.40), "sand_color2": Color(0.52, 0.44, 0.34), "gravel_color": Color(0.46, 0.42, 0.38),
			"forest_color": Color(0.30, 0.25, 0.16), "leaf_color": Color(0.46, 0.34, 0.18), "rock_color": Color(0.42, 0.42, 0.37),
			"rock_color2": Color(0.28, 0.28, 0.25), "moss_color": Color(0.18, 0.30, 0.08), "snow_color": Color(0.92, 0.94, 0.97),
			"bed_color": Color(0.26, 0.20, 0.13),
			"base_sand": 0.0, "base_snow": 0.0, "snow_line": 9000.0, "rock_slope": 0.70, "dryness": 0.1,
			"dirt_patches": 0.15, "ripples": 0.0, "moss": 0.9, "strata": 0.2,
		},
		"water": {"deep_color": Color(0.08, 0.09, 0.05), "absorption": Vector3(0.9, 0.55, 0.55), "murk": 0.9,
			"murk_color": Color(0.34, 0.27, 0.15), "ripple": 0.22, "waves": 0.1, "foam": 0.3, "ice": 0.0},
	},
	"snow": {
		"sun_elev": 22.0, "sun_az": 205.0, "sun_color": Color(1.0, 0.92, 0.84), "sun_energy": 1.9,
		"zenith": Color(0.36, 0.50, 0.72), "horizon": Color(0.80, 0.84, 0.90), "haze_color": Color(0.84, 0.87, 0.92),
		"ground": Color(0.70, 0.73, 0.78), "haze": 0.6, "falloff": 3.5, "mie": 0.6, "sky_energy": 1.0,
		"clouds": 0.55, "cloud_soft": 0.35, "cloud_dark": Color(0.66, 0.70, 0.78), "overcast": 0.45, "cloud_scale": 1.3,
		"ambient": 1.0, "exposure": 0.86, "fog": 0.00045, "fog_height_density": 0.0, "aerial": 0.9, "fog_sky": 0.25,
		"vol": 0.0013, "vol_albedo": Color(0.90, 0.92, 0.96), "saturation": 1.06, "contrast": 1.06,
		"terrain": {
			"grass_lush": Color(0.40, 0.40, 0.27), "grass_dry": Color(0.52, 0.48, 0.34), "grass_dark": Color(0.28, 0.30, 0.20),
			"dirt_color": Color(0.36, 0.31, 0.26), "mud_color": Color(0.30, 0.27, 0.24), "road_color": Color(0.50, 0.45, 0.40),
			"sand_color": Color(0.58, 0.55, 0.50), "sand_color2": Color(0.50, 0.48, 0.44), "gravel_color": Color(0.50, 0.50, 0.50),
			"forest_color": Color(0.26, 0.22, 0.17), "leaf_color": Color(0.36, 0.28, 0.20), "rock_color": Color(0.44, 0.44, 0.46),
			"rock_color2": Color(0.30, 0.30, 0.32), "moss_color": Color(0.32, 0.34, 0.24), "snow_color": Color(0.93, 0.95, 0.99),
			"bed_color": Color(0.30, 0.29, 0.27),
			"base_sand": 0.0, "base_snow": 1.0, "snow_line": 9000.0, "rock_slope": 0.70, "dryness": 0.6,
			"dirt_patches": 0.1, "ripples": 0.0, "moss": 0.1, "strata": 0.3,
		},
		"water": {"deep_color": Color(0.04, 0.08, 0.11), "absorption": Vector3(0.45, 0.16, 0.12), "murk": 0.1,
			"murk_color": Color(0.30, 0.32, 0.34), "ripple": 0.18, "waves": 0.08, "foam": 0.3, "ice": 1.0},
	},
	"mountains": {
		"sun_elev": 40.0, "sun_az": 230.0, "sun_color": Color(1.0, 0.95, 0.88), "sun_energy": 2.5,
		"zenith": Color(0.16, 0.36, 0.78), "horizon": Color(0.62, 0.76, 0.90), "haze_color": Color(0.74, 0.80, 0.88),
		"ground": Color(0.38, 0.40, 0.40), "haze": 0.3, "falloff": 5.0, "mie": 0.45, "sky_energy": 1.0,
		"clouds": 0.32, "cloud_soft": 0.18, "cloud_dark": Color(0.52, 0.58, 0.70), "overcast": 0.0, "cloud_scale": 0.9,
		"ambient": 0.95, "exposure": 0.95, "fog": 0.00026, "fog_height_density": 0.0, "aerial": 0.95, "fog_sky": 0.1,
		"vol": 0.0006, "vol_albedo": Color(0.86, 0.90, 0.96), "saturation": 1.1, "contrast": 1.06,
		"terrain": {
			"grass_lush": Color(0.34, 0.42, 0.16), "grass_dry": Color(0.56, 0.52, 0.30), "grass_dark": Color(0.22, 0.30, 0.12),
			"dirt_color": Color(0.42, 0.36, 0.29), "mud_color": Color(0.27, 0.22, 0.16), "road_color": Color(0.50, 0.46, 0.40),
			"sand_color": Color(0.60, 0.57, 0.50), "sand_color2": Color(0.54, 0.51, 0.45), "gravel_color": Color(0.55, 0.54, 0.52),
			"forest_color": Color(0.24, 0.20, 0.14), "leaf_color": Color(0.40, 0.30, 0.18), "rock_color": Color(0.47, 0.45, 0.42),
			"rock_color2": Color(0.31, 0.29, 0.27), "moss_color": Color(0.36, 0.40, 0.22), "snow_color": Color(0.93, 0.95, 0.99),
			"bed_color": Color(0.36, 0.34, 0.30),
			"base_sand": 0.0, "base_snow": 0.0, "snow_line": 170.0, "rock_slope": 0.78, "dryness": 0.5,
			"dirt_patches": 0.3, "ripples": 0.0, "moss": 0.3, "strata": 0.15,
		},
		"water": {"deep_color": Color(0.03, 0.12, 0.16), "absorption": Vector3(0.40, 0.10, 0.07), "murk": 0.05,
			"murk_color": Color(0.30, 0.34, 0.32), "ripple": 0.3, "waves": 0.12, "foam": 0.6, "ice": 0.0},
	},
	"island": {
		"sun_elev": 50.0, "sun_az": 190.0, "sun_color": Color(1.0, 0.96, 0.89), "sun_energy": 2.5,
		"zenith": Color(0.13, 0.36, 0.80), "horizon": Color(0.64, 0.80, 0.94), "haze_color": Color(0.78, 0.86, 0.94),
		"ground": Color(0.12, 0.25, 0.36), "haze": 0.35, "falloff": 4.5, "mie": 0.55, "sky_energy": 1.0,
		"clouds": 0.3, "cloud_soft": 0.16, "cloud_dark": Color(0.55, 0.62, 0.74), "overcast": 0.0, "cloud_scale": 1.4,
		"ambient": 1.0, "exposure": 0.95, "fog": 0.0003, "fog_height_density": 0.0, "aerial": 0.95, "fog_sky": 0.1,
		"vol": 0.0007, "vol_albedo": Color(0.86, 0.90, 0.96), "saturation": 1.12, "contrast": 1.04,
		"terrain": {
			"grass_lush": Color(0.30, 0.46, 0.13), "grass_dry": Color(0.54, 0.54, 0.26), "grass_dark": Color(0.16, 0.30, 0.08),
			"dirt_color": Color(0.50, 0.36, 0.25), "mud_color": Color(0.30, 0.22, 0.15), "road_color": Color(0.62, 0.52, 0.40),
			"sand_color": Color(0.90, 0.84, 0.70), "sand_color2": Color(0.84, 0.76, 0.62), "gravel_color": Color(0.62, 0.58, 0.52),
			"forest_color": Color(0.24, 0.20, 0.12), "leaf_color": Color(0.46, 0.36, 0.18), "rock_color": Color(0.36, 0.34, 0.33),
			"rock_color2": Color(0.24, 0.23, 0.23), "moss_color": Color(0.24, 0.34, 0.12), "snow_color": Color(0.92, 0.94, 0.97),
			"bed_color": Color(0.80, 0.74, 0.60),
			"base_sand": 0.0, "base_snow": 0.0, "snow_line": 9000.0, "rock_slope": 0.72, "dryness": 0.3,
			"dirt_patches": 0.15, "ripples": 0.4, "moss": 0.5, "strata": 0.1,
		},
		"water": {"deep_color": Color(0.02, 0.13, 0.26), "absorption": Vector3(0.42, 0.075, 0.05), "murk": 0.0,
			"murk_color": Color(0.30, 0.40, 0.38), "ripple": 0.4, "waves": 0.35, "foam": 1.6, "ice": 0.0},
	},
}


## A level's own time of day and weather on top of its biome (2.0.13): any of a biome's sky / sun / fog keys, e.g.
## {"sun_elev": 12.0, "sun_color": Color(...), "fog": 0.0009}. Set by the battle before it builds the world (and
## cleared when it leaves); the menu and the ending use the plain biome.
static var sky_override := {}

static func biome_data(biome: String) -> Dictionary:
	var b: Dictionary = BIOMES.get(biome, BIOMES["temperate"])
	if sky_override.is_empty():
		return b
	var out := b.duplicate()
	out.merge(sky_override, true)
	return out


# ---------------------------------------------------------------- environment, sky and sun
static func make_environment(biome: String, quality: int) -> Environment:
	var b := biome_data(biome)
	var q := clampi(quality, 0, 2)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = sky_material(biome)
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if q >= 1 else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = float(b["ambient"])
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = float(b["exposure"])
	env.adjustment_enabled = true
	env.adjustment_saturation = float(b["saturation"])
	env.adjustment_contrast = float(b["contrast"])

	# distance haze: the sky's own colour along the view (aerial perspective)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = b["haze_color"]
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.2
	env.fog_density = float(b["fog"])
	env.fog_aerial_perspective = float(b["aerial"])
	env.fog_sky_affect = float(b["fog_sky"])
	env.fog_height = -50.0
	env.fog_height_density = float(b["fog_height_density"])

	# bloom: explosions, muzzle flashes, tracers and the sun
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.5
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.2
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 16.0
	for i in range(7):
		env.set_glow_level(i, [0.0, 0.6, 0.8, 1.0, 0.7, 0.4, 0.0][i])

	env.ssao_enabled = q >= 1
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.8
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.98
	env.ssao_light_affect = 0.05
	env.ssao_ao_channel_affect = 0.3

	env.ssil_enabled = q >= 2
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.7
	env.ssil_sharpness = 0.98
	env.ssil_normal_rejection = 1.0

	env.ssr_enabled = q >= 2           # puddles and wet mud reflect tanks and trees (the water uses the sky)
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.4

	# light volumetric fog close to the camera: sun shafts through trees, smoke columns lit by the sun
	env.volumetric_fog_enabled = q >= 1
	env.volumetric_fog_density = float(b["vol"])
	env.volumetric_fog_albedo = b["vol_albedo"]
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 220.0 if q >= 2 else 128.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 1.0
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.9
	# a 48 x 48 x 48 fog grid (the engine default is 64): ~1.7 ms cheaper, temporal reprojection hides the difference
	if q >= 1:
		RenderingServer.environment_set_volumetric_fog_volume_size(48, 48)
	return env


static func sky_material(biome: String) -> ShaderMaterial:
	if _sky_mats.has(biome):
		return _sky_mats[biome]
	var b := biome_data(biome)
	var m := ShaderMaterial.new()
	m.shader = SKY_SHADER
	m.set_shader_parameter("zenith_color", b["zenith"])
	m.set_shader_parameter("horizon_color", b["horizon"])
	m.set_shader_parameter("haze_color", b["haze_color"])
	m.set_shader_parameter("ground_color", b["ground"])
	m.set_shader_parameter("haze", b["haze"])
	m.set_shader_parameter("horizon_falloff", b["falloff"])
	m.set_shader_parameter("mie", b["mie"])
	m.set_shader_parameter("sky_energy", b["sky_energy"])
	m.set_shader_parameter("cloud_tex", cloud_texture())
	m.set_shader_parameter("cloud_coverage", b["clouds"])
	m.set_shader_parameter("cloud_softness", b["cloud_soft"])
	m.set_shader_parameter("cloud_dark", b["cloud_dark"])
	m.set_shader_parameter("cloud_scale", b["cloud_scale"])
	m.set_shader_parameter("overcast", b["overcast"])
	m.set_shader_parameter("cloud_offset", Vector2(0.37, 0.61))
	_sky_mats[biome] = m
	return m


static func setup_sun(sun: DirectionalLight3D, biome: String, quality: int) -> void:
	var b := biome_data(biome)
	var q := clampi(quality, 0, 2)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q])
	sun.rotation = Vector3(-deg_to_rad(float(b["sun_elev"])), deg_to_rad(float(b["sun_az"])), 0.0)
	sun.light_color = b["sun_color"]
	sun.light_energy = float(b["sun_energy"])
	sun.light_indirect_energy = 1.0
	sun.light_volumetric_fog_energy = 1.0
	sun.light_specular = 1.0
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q >= 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = [320.0, 450.0, 500.0][q]
	# first split ~27 m (crisp tank and soldier shadows), then ~85 m, ~210 m, 500 m
	sun.directional_shadow_split_1 = 0.055 if q >= 1 else 0.12
	sun.directional_shadow_split_2 = 0.17
	sun.directional_shadow_split_3 = 0.42
	# A 4096 shadow atlas (2048 per cascade) instead of the project's 8192: ~5 ms a frame cheaper with the forests,
	# and the first cascade still gets ~75 shadow texels per metre. (Global setting: delete these lines to keep 8192.)
	RenderingServer.directional_shadow_atlas_set_size(4096 if q >= 1 else 2048, true)
	sun.directional_shadow_blend_splits = q >= 1
	sun.directional_shadow_fade_start = 0.85
	sun.directional_shadow_pancake_size = 20.0
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.0
	sun.shadow_opacity = 1.0
	sun.light_angular_distance = 0.0


# ---------------------------------------------------------------- the ground
static func terrain_material(biome: String, splat: Texture2D, map_size: float, water_level: float) -> ShaderMaterial:
	var b := biome_data(biome)
	var m := ShaderMaterial.new()
	m.shader = TERRAIN_SHADER
	m.set_shader_parameter("splat_map", splat)
	m.set_shader_parameter("noise_map", noise_texture())
	m.set_shader_parameter("normal_map", normal_texture())
	m.set_shader_parameter("map_size", map_size)
	m.set_shader_parameter("water_level", water_level)
	var t: Dictionary = b["terrain"]
	for k in t:
		m.set_shader_parameter(k, t[k])
	return m


# ---------------------------------------------------------------- water
static func water_material(biome: String) -> ShaderMaterial:
	if _water_mats.has(biome):
		return _water_mats[biome]
	var w: Dictionary = biome_data(biome)["water"]
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	m.set_shader_parameter("wave_tex", wave_texture())
	m.set_shader_parameter("noise_tex", noise_texture())
	m.set_shader_parameter("deep_color", w["deep_color"])
	m.set_shader_parameter("absorption", w["absorption"])
	m.set_shader_parameter("murk", w["murk"])
	m.set_shader_parameter("murk_color", w["murk_color"])
	m.set_shader_parameter("ripple_strength", w["ripple"])
	m.set_shader_parameter("wave_strength", w["waves"])
	m.set_shader_parameter("foam_amount", w["foam"])
	m.set_shader_parameter("ice", w["ice"])
	_water_mats[biome] = m
	return m


## A flat plane 2048 m across (the map), centred on the origin, facing up. Scale it for a sea to the horizon.
static func water_plane_mesh() -> Mesh:
	if _water_mesh:
		return _water_mesh
	var pm := PlaneMesh.new()
	pm.size = Vector2(2048.0, 2048.0)
	pm.subdivide_width = 31
	pm.subdivide_depth = 31
	_water_mesh = pm
	return pm


# ---------------------------------------------------------------- generated textures (shared, cached)
## RGBA tiling noise: R = fbm, G = fine fbm, B = cellular distance (stones), A = cellular edges (cracks).
static func noise_texture() -> ImageTexture:
	if _noise_tex:
		return _noise_tex
	_noise_tex = cached_texture("noise", func() -> Image: return _pack(_chan("fbm"), _chan("fine"), _chan("cells"), _chan("cracks")))
	return _noise_tex


## RGBA slopes (0.5 = flat): RG = the ground's fine bumps, BA = rock (lumps and thin cracks).
static func normal_texture() -> ImageTexture:
	if _normal_tex:
		return _normal_tex
	_normal_tex = cached_texture("normals", _make_normals)
	return _normal_tex


static func _make_normals() -> Image:
	var fine := _chan("fine")
	var cells := _chan("cells")
	var lumps := _chan("fbm")
	var cracks := _chan("cracks")
	var ground := PackedFloat32Array()
	ground.resize(TEX * TEX)
	var rock := PackedFloat32Array()
	rock.resize(TEX * TEX)
	for i in TEX * TEX:
		ground[i] = fine[i] * (0.7 / 255.0) + (255 - cells[i]) * (0.3 / 255.0)
		rock[i] = lumps[i] * (0.5 / 255.0) + fine[i] * (0.3 / 255.0) + minf(cracks[i] * (5.0 / 255.0), 1.0) * 0.12
	var gs := _slopes(ground, 5.0)
	var rs := _slopes(rock, 6.0)
	return _pack(gs[0], gs[1], rs[0], rs[1])


## RGBA slopes for water: RG = small ripples, BA = longer waves with sharper crests.
static func wave_texture() -> ImageTexture:
	if _wave_tex:
		return _wave_tex
	_wave_tex = cached_texture("waves", _make_waves)
	return _wave_tex


static func _make_waves() -> Image:
	var rip := _noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 40.0, 4, 71)
	var wav := _noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 90.0, 4, 73, FastNoiseLite.FRACTAL_RIDGED)
	var a := PackedFloat32Array()
	a.resize(TEX * TEX)
	var c := PackedFloat32Array()
	c.resize(TEX * TEX)
	for i in TEX * TEX:
		a[i] = rip[i] / 255.0
		c[i] = wav[i] / 255.0
	var s1 := _slopes(a, 4.0)
	var s2 := _slopes(c, 3.0)
	return _pack(s1[0], s1[1], s2[0], s2[1])


## RGBA cloud shapes: R = billowy fbm, G = fine detail, B = puffs (inverted cellular), A = unused.
static func cloud_texture() -> ImageTexture:
	if _cloud_tex:
		return _cloud_tex
	_cloud_tex = cached_texture("clouds", _make_clouds)
	return _cloud_tex


static func _make_clouds() -> Image:
	var r := _noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 110.0, 5, 83)
	var bc := _cell_bytes(1.0 / 40.0, FastNoiseLite.RETURN_DISTANCE, 97)
	var b := PackedByteArray()
	b.resize(TEX * TEX)
	for i in TEX * TEX:
		b[i] = 255 - bc[i]
	var a := PackedByteArray()
	a.resize(TEX * TEX)
	a.fill(255)
	return _pack(r, _chan("fine"), b, a)


## Shared noise channels (each made once).
static func _chan(name: String) -> PackedByteArray:
	if _chans.has(name):
		return _chans[name]
	var out: PackedByteArray
	match name:
		"fbm": out = _noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 96.0, 5, 11)
		"fine": out = _noise_bytes(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 22.0, 4, 23)
		"cells": out = _cell_bytes(1.0 / 24.0, FastNoiseLite.RETURN_DISTANCE, 37)
		"cracks": out = _cell_bytes(1.0 / 58.0, FastNoiseLite.RETURN_DISTANCE2_SUB, 41)
	_chans[name] = out
	return out


static func _noise_bytes(kind: int, freq: float, octaves: int, seed: int, fractal: int = FastNoiseLite.FRACTAL_FBM, warp: bool = false) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.noise_type = kind
	n.frequency = freq
	n.seed = seed
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	n.fractal_gain = 0.5
	if warp:
		n.domain_warp_enabled = true
		n.domain_warp_amplitude = 40.0
		n.domain_warp_frequency = freq * 0.8
	var img := n.get_seamless_image(TEX, TEX, false, false, 0.15, true)
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img.get_data()


static func _cell_bytes(freq: float, ret: int, seed: int, octaves: int = 1) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = freq
	n.seed = seed
	n.cellular_return_type = ret
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_jitter = 0.9
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves
	var img := n.get_seamless_image(TEX, TEX, false, false, 0.15, true)
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img.get_data()


## Slopes of a tiling height field (wraps at the edges), stored as bytes around 128.
static func _slopes(h: PackedFloat32Array, k: float) -> Array:
	var sx := PackedByteArray()
	var sz := PackedByteArray()
	sx.resize(TEX * TEX)
	sz.resize(TEX * TEX)
	var m := TEX - 1
	for y in TEX:
		var row := y * TEX
		var up := ((y - 1) & m) * TEX
		var dn := ((y + 1) & m) * TEX
		for x in TEX:
			var dx := h[row + ((x + 1) & m)] - h[row + ((x - 1) & m)]
			var dz := h[dn + x] - h[up + x]
			sx[row + x] = clampi(int(128.0 + dx * k * 127.0), 0, 255)
			sz[row + x] = clampi(int(128.0 + dz * k * 127.0), 0, 255)
	return [sx, sz]


static func _pack(r: PackedByteArray, g: PackedByteArray, b: PackedByteArray, a: PackedByteArray) -> Image:
	var out := PackedByteArray()
	out.resize(TEX * TEX * 4)
	for i in TEX * TEX:
		var j := i * 4
		out[j] = r[i]
		out[j + 1] = g[i]
		out[j + 2] = b[i]
		out[j + 3] = a[i]
	var img := Image.create_from_data(TEX, TEX, false, Image.FORMAT_RGBA8, out)
	img.generate_mipmaps()
	return img


## A texture made by `maker` (a Callable returning a mipmapped Image), cached in memory by the caller and on disk here.
static func cached_texture(key: String, maker: Callable) -> ImageTexture:
	var path := "%s%s_v%d.res" % [CACHE_DIR, key, CACHE_VERSION]
	if FileAccess.file_exists(path):
		var res = ResourceLoader.load(path, "Image", ResourceLoader.CACHE_MODE_IGNORE)
		if res is Image and not (res as Image).is_empty():
			return ImageTexture.create_from_image(res)
	var img: Image = maker.call()
	if not DirAccess.dir_exists_absolute(CACHE_DIR):
		DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	ResourceSaver.save(img, path, ResourceSaver.FLAG_COMPRESS)
	return ImageTexture.create_from_image(img)
