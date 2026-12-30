extends Node3D
## One battle: Red against Blue, 16 seats a team. People pick their team (never the bigger one: see
## can_join), their soldier class and a vehicle; bots fill every empty seat. Five flags (A-E) across
## the map: holding more of them drains the other team's tickets, and every loss costs one. A team
## at 0 tickets loses (or the one with fewer when time runs out).
##
## The host (or a game on its own) runs everything real: physics, bots, damage. Wi-Fi friends get a
## snapshot 20 times a second and send their controls back (see the "Wi-Fi" section at the end).

const GD := preload("res://scripts/data/game_data.gd")
const Arms := preload("res://scripts/battle/arms.gd")
const TerrainScript := preload("res://scripts/battle/terrain.gd")
const BallisticsScript := preload("res://scripts/battle/ballistics.gd")
const VehicleScript := preload("res://scripts/battle/vehicle.gd")
const SoldierScript := preload("res://scripts/battle/soldier.gd")
const MonsterScript := preload("res://scripts/battle/monster.gd")
const BotScript := preload("res://scripts/battle/bot.gd")
const CamScript := preload("res://scripts/battle/cam.gd")
const HudScript := preload("res://scripts/battle/hud.gd")
const RadioScript := preload("res://scripts/battle/radio.gd")
const FxStub := preload("res://scripts/battle/fx_stub.gd")
const EFFECTS_PATH := "res://scripts/battle/effects.gd"
const LOOK_PATH := "res://scripts/battle/look.gd"
const PROPS_PATH := "res://scripts/battle/props.gd"
const CITY_PATH := "res://scripts/battle/city_buildings.gd"
const AnimalsScript := preload("res://scripts/battle/animals.gd")
const GoatWarScript := preload("res://scripts/battle/goat_war.gd")
const ResupplyScript := preload("res://scripts/battle/resupply.gd")
const BreakablesScript := preload("res://scripts/battle/breakables.gd")
const BOOM_SATCHEL := 0         # "boom" event kinds: what friends' computers draw (see _boom_fx)
const BOOM_LAST_STAND := 1
const BOOM_RAM := 2
const BOOM_WRECK := 3

## What bots drive in a quick battle (weights). Campaign factions have their own mix.
const DEFAULT_MIX := {"soldier": 6, "mbt": 2, "light_tank": 1, "ifv": 2, "apc": 1, "jeep": 1, "spaag": 1,
	"attack_heli": 1, "scout_heli": 1, "fighter": 1, "attack_jet": 1}
## Goat War: the Horned Horde's soldiers have goat names (shown on the killcam and the score list)
const GOAT_NAMES := ["Billy Bonk", "Nanny Gruff", "Sir Chews-a-Lot", "Butthead Bob", "Kid Rotten", "Old Smelly",
	"Pointy Pete", "Captain Cud", "Baa-ron Von Stink", "Tin Can Tim", "Gruff Junior", "Lady Bleatrice",
	"Major Mutton", "Sergeant Nibbles", "Count Goatula", "Hoof Hearted", "Crusty Kevin", "Beardy McBeard",
	"Ramsbottom the Rude", "Private Pellets"]
const BOT_NAMES := ["Viper", "Hammer", "Ghost", "Bulldog", "Falcon", "Rhino", "Cobra", "Grizzly", "Maverick", "Raptor",
	"Tusk", "Badger", "Comet", "Thunder", "Wolf", "Atlas", "Blaze", "Rook", "Sabre", "Bison", "Hawk", "Titan", "Scout",
	"Mantis", "Jackal", "Orca", "Panther", "Ranger", "Striker", "Vulcan", "Yeti", "Zulu"]
const DIFFICULTY_SKILL := {"easy": 0.3, "normal": 0.55, "hard": 0.8}

var cfg := {}
var map := {}
var terrain: Node3D
var fx: Node3D
var ballistics: Node3D
var cam_rig: Node3D
var hud: CanvasLayer
var radio: Node
var heat := 0.0                 # how much fighting is going on near you (drives the music)
var blast_from := Vector3.INF   # where the round that's exploding was fired from (for the killcam)
var cine: Node = null           # --cine (scripts/dev/cine.gd): a screenshot director; listens to cine_event
signal cine_event(kind: String, pos: Vector3, src: Vector3, who: Node, victim: Node)
var _music_t := 0.0
var units := {}                 # uid -> vehicle or soldier
var units_root: Node3D
var next_uid := 1
var tickets := [float(GD.TICKETS), float(GD.TICKETS)]
var flag_prog: Array = []       # -1 = fully Red .. +1 = fully Blue
var flag_owner: Array = []      # -1 nobody, 0 Red, 1 Blue
var flag_nodes: Array = []
var players := {}               # peer id -> see new_player()
var bots: Array = []            # {name, team, uid, respawn, skill}
var state := "playing"          # playing, ended
var winner := -1
var clock := 0.0
var time_limit := 1500.0
var me := 1
var host := true
var online := false
var campaign := -1              # faction index in a campaign battle (the faction is Red, people are Blue)
var together := false           # all people on Blue against the bots (campaign, or "Together vs the bots" on Wi-Fi)
var force := false              # Force on Force: no flags, a straight fight from the bases (the campaign always)
var goat_diff: Dictionary = {}    # Goat War: GD.GOAT_DIFF for this battle's easy / normal / hard
var monster_stage := -1         # Monster Campaign stage (GD.MONSTER_STAGES): everybody on Blue against giant monsters
var monsters: Array = []        # the monsters in this battle (monster.gd units, team 0)
var _monsters_dead_t := 0.0
var assault := false            # City Assault: everybody on Blue storms a town; Red's defenders don't come back
var town_hold := {}             # building id -> defenders still alive in it (0 = cleared)
var garrison: Array = []        # Red's defenders (uids): bots outside the `bots` list (no respawn)
var garrison_start := 0
var _breakout := false          # the last few defenders have left their posts and come out fighting
var _city = null                # city_buildings.gd (crumbling buildings), or null
var _town_state := {}           # building id -> {"broken": PackedInt32Array, "fall": int} (for friends who join late)
var _active_b := {}             # building id -> seconds of animation left to run
var _blds := {}                 # building id -> terrain.town_buildings entry
var animals: Node3D = null      # City Assault: the town's animals (scenery: they run from the fighting)
var lasers := {}                # team -> {"pos", "uid", "t"}: a laser designator's dot (lase(), laser_spot())
var _lase_net_t := 0.0
var satchels := {}              # charge id -> {"owner", "team", "on" (uid it sticks to, 0 = none), "node", "pos", "t", "mul"}
var _satchel_next := 1
var people_damage := 0.7        # share of damage people take (bots take it all)
var goats_team := -1            # Goat War Front: the team the Horned Horde plays (its soldiers are goats), -1 none
var goat_level := -1            # Goat War Front campaign level (GD.GOAT_LEVELS), -1 = not a goat war battle
var goat_war: Node = null       # goat_war.gd: the level's sectors, statues, hostages and evolution
var resupply: Node = null       # resupply.gd: ammo carriers and airdrops (G)
var breakables: Node = null     # breakables.gd: towers, houses, hangars and city landmarks that can be blown up
var team_names := ["RED", "BLUE"]
var camo_by_team := ["woodland", "woodland"]
var skill_by_team := [0.55, 0.55]
var mix_by_team := [DEFAULT_MIX, DEFAULT_MIX]
var my_choice := {"team": -1, "cls": "assault", "veh": "mbt", "spawn": -1}
var my_slot := 0
var coins_earned := 0
const GOAT_GARRISON_MAX := 45   # goats posted in a Goat War city's buildings (performance on family PCs)
const COINS_CAP := 6000         # most coins one battle can add to a profile (a Wi-Fi host can't flood it)
var _flag_t := 0.0
var _snap_t := 0.0
var _ctl_t := 0.0
var _remote_t := 0.0
var _remote_recv := 0


## A friend: 0 = playing, 1 = the host hasn't sent anything yet (still loading), 2 = the host went quiet (3 s).
func host_quiet() -> int:
	if host:
		return 0
	if _remote_recv == 0:
		return 1
	return 2 if Time.get_ticks_msec() - _remote_recv > 3000 else 0


var _last_seen := {}            # client: uid -> time last in a snapshot
var _rng := RandomNumberGenerator.new()
var _sun: DirectionalLight3D
var _abandon_t := 0.0
var net_time := 0.0             # always runs (the game clock stops at the end), for Wi-Fi interpolation
var _ammo_t := 0.0
var _end_t := 0.0


func _ready() -> void:
	_rng.randomize()
	if Settings.has_arg("slow-load"):
		OS.delay_msec(int(float(Settings.arg("slow-load")) * 1000.0))     # tests: a slow laptop, silent while it loads
	cfg = Net.battle_cfg.duplicate(true) if Net.get("battle_cfg") else {}
	if cfg.is_empty():
		cfg = {"mode": "quick", "map": Settings.arg("map", "valley"), "difficulty": Settings.arg("difficulty", "normal"), "fight": Settings.arg("fight", "flags")}
		if Settings.has_arg("goat-level"):
			cfg = {"mode": "goat", "level": int(Settings.arg("goat-level", "0"))}      # tests: a Goat War level now
	online = Net.is_online()
	host = not online or Net.is_host()
	me = multiplayer.get_unique_id() if online else 1
	campaign = int(cfg.get("faction", -1)) if str(cfg.get("mode", "")) == "campaign" else -1
	monster_stage = clampi(int(cfg.get("stage", 0)), 0, GD.MONSTER_STAGES.size() - 1) if str(cfg.get("mode", "")) == "monster" else -1
	goat_level = clampi(int(cfg.get("level", 0)), 0, GD.GOAT_LEVELS.size() - 1) if str(cfg.get("mode", "")) == "goat" else -1
	if goat_level >= 0 and not GD.goat_level(goat_level).get("ready", false):
		goat_level = 0
	practice = not online and cfg.get("practice", false) == true and str(cfg.get("mode", "")) == "quick"
	assault = campaign < 0 and monster_stage < 0 and goat_level < 0 and str(cfg.get("fight", "")) == "assault"
	together = campaign >= 0 or monster_stage >= 0 or assault or goat_level >= 0 or cfg.get("together", false) == true or practice
	force = campaign >= 0 or monster_stage >= 0 or assault or goat_level >= 0 or str(cfg.get("fight", "flags")) == "force" or practice
	if goat_level >= 0:
		goat_diff = GD.GOAT_DIFF.get(str(cfg.get("difficulty", "normal")), GD.GOAT_DIFF["normal"])
		people_damage = float(GD.goat_level(goat_level).get("people_damage", 0.55)) * float(goat_diff["dmg"])
	elif monster_stage >= 0:
		people_damage = float(GD.monster_stage(monster_stage)["people_damage"])
	elif campaign >= 0:
		people_damage = float(GD.CAMPAIGN_PEOPLE_DAMAGE[clampi(campaign, 0, GD.CAMPAIGN_PEOPLE_DAMAGE.size() - 1)])
	else:
		people_damage = float(GD.PEOPLE_DAMAGE.get(str(cfg.get("difficulty", "normal")), 0.7))
	if force:
		tickets = [float(GD.FORCE_TICKETS), float(GD.FORCE_TICKETS)]
		time_limit = 1200.0
	if together and campaign < 0:
		team_names = ["RED BOTS", "BLUE (US)"]
	if Settings.has_arg("goats") or str(cfg.get("mode", "")) == "goat":
		goats_team = 0           # the Horned Horde plays Red: its soldiers are goats
		team_names[0] = "HORNED HORDE"
	if goat_level >= 0:
		var lv: Dictionary = GD.goat_level(goat_level)
		map = GD.town_by_id(str(lv["map"])) if lv.get("town", false) else GD.map_by_id(str(lv.get("map", "valley")))
		var cg := _camo_for(str(map["biome"]))
		camo_by_team = ["goat", cg]          # the Horde's junkyard paint
		goats_team = 0
		tickets = [9999.0, roundf(float(lv.get("lives", 100)) * float(goat_diff["lives"]))]
		time_limit = float(lv.get("time", 1500.0))
		team_names = [str(lv.get("enemy_name", "HORNED HORDE")), "YOUR ARMY"]
		skill_by_team = [clampf(float(lv.get("skill", 0.4)) + float(goat_diff["skill"]), 0.1, 0.95), 0.6]
		mix_by_team = [lv.get("mix", DEFAULT_MIX), lv.get("our_mix", DEFAULT_MIX)]
	elif assault:
		map = GD.town_by_id(str(cfg.get("map", "dunetown")))
		var ct := _camo_for(str(map["biome"]))
		camo_by_team = [ct, ct]
		tickets = [1.0, float(GD.ASSAULT_LIVES)]
		time_limit = 1500.0
		team_names = ["TOWN DEFENDERS", "YOUR ARMY"]
		var sk2: float = DIFFICULTY_SKILL.get(str(cfg.get("difficulty", "normal")), 0.55)
		skill_by_team = [sk2, 0.6]
	elif monster_stage >= 0:
		var st: Dictionary = GD.monster_stage(monster_stage)
		tickets = [1.0, float(st["tickets"])]
		time_limit = 1500.0
		map = GD.map_by_id(str(st["map"]))
		var c0 := _camo_for(str(map["biome"]))
		camo_by_team = [c0, c0]
		team_names = ["MONSTER" if (st["monsters"] as Array).size() == 1 else "MONSTERS", "YOUR ARMY"]
		skill_by_team = [0.55, 0.6]
	elif campaign >= 0:
		var f: Dictionary = GD.faction(campaign)
		map = {"id": f["id"], "name": f["name"] + " home ground", "biome": f["biome"], "seed": f["seed"]}
		team_names = [str(f["name"]).to_upper(), "YOUR ARMY"]
		camo_by_team = [str(f["camo"]), _camo_for(str(f["biome"]))]
		skill_by_team = [float(f["skill"]), 0.55]
		mix_by_team = [f["mix"], DEFAULT_MIX]
	elif monster_stage < 0 and not assault:
		map = GD.map_by_id(str(cfg.get("map", "valley")))
		var c := _camo_for(str(map["biome"]))
		camo_by_team = [c, c]
		var sk: float = DIFFICULTY_SKILL.get(str(cfg.get("difficulty", "normal")), 0.55)
		skill_by_team = [sk, sk]
	Arms.ammo_mul = 1.5 if goat_level >= 0 else 1.0       # Goat War: bigger loads, so ammo runs out less
	_build_world()
	if assault:
		_init_town()
	if goat_level >= 0 and not terrain.town.is_empty():
		_init_town()           # a Goat War city: crumbling buildings
	breakables = BreakablesScript.new()
	breakables.name = "Breakables"
	add_child(breakables)
	breakables.setup(self)
	if goat_level >= 0:
		goat_war = GoatWarScript.new()
		add_child(goat_war)
		goat_war.setup(self, GD.goat_level(goat_level))
		hud.refresh_how_to_win()          # (the deploy screen was made before the Goat War was: see there)
	if Settings.has_arg("probe-ground"):
		var gp := Settings.arg("probe-ground").split(",")
		var gx := float(gp[0])
		var gz := float(gp[1])
		for dz in range(-12, 13, 4):
			var row := ""
			for dx in range(-12, 13, 4):
				row += "%6.1f" % terrain.height_at(gx + dx, gz + dz)
			print("GROUND z%+d %s" % [dz, row])
		var near := []
		for c in terrain.get_children():
			if c is Node3D and (c as Node3D).global_position.distance_to(Vector3(gx, (c as Node3D).global_position.y, gz)) < 40.0:
				near.append(str(c.name))
		print("GROUND nodes near: ", near)
	if host:
		players[me] = new_player(me, Profile.player_name())
		if online:
			for pid in Net.players:
				if int(pid) != me:
					players[int(pid)] = new_player(int(pid), Net.player_name(int(pid)))
		_balance_bots()
		for i in range(bots.size()):
			bots[i]["respawn"] = 0.3 + i * 0.12
		if monster_stage >= 0:
			_spawn_monsters()
		if assault:
			_spawn_garrison()
		if goat_war:
			goat_war.post_guards()
			if not terrain.town.is_empty():
				_spawn_garrison()      # goats at the windows and on the roofs
	else:
		_rpc_hello.rpc_id(1, Profile.player_name())
	if online:
		Net.player_left.connect(_on_player_left)
	hud.show_deploy()
	if Settings.has_arg("probe-deploy") and Settings.arg("probe-deploy").contains("x"):
		# --probe-deploy=WxH: the window at that size (in points), to check the deploy screen fits
		var wh := Settings.arg("probe-deploy").split("x")
		get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	if Settings.has_arg("autodeploy"):
		get_tree().create_timer(0.5 if host else 3.0).timeout.connect(func() -> void:     # a friend waits for the host to register it
			var v := Settings.arg("vehicle", "mbt")
			deploy_me({"team": int(Settings.arg("team", "1")), "cls": Settings.arg("class", "assault"), "veh": v, "spawn": -1}))
	if Settings.has_arg("slot") or Settings.has_arg("sight") or Settings.has_arg("esc-test"):
		# --slot=N / --sight (tests, with a window): pick that weapon / look through the gunner's sight 5 s in, so the
		# HUD draws those screens (drawing errors never show in a battle run without a window)
		get_tree().create_timer(5.0).timeout.connect(_hud_test)
	if Settings.has_arg("drop-test"):
		# --drop-test: empty your weapons and call an airdrop 3 s after deploying (prints when it lands)
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			var mu := my_unit()
			if mu:
				for st in mu.weapons:
					if Arms.full(st) > 0:
						st["reserve"] = 0
						st["mag"] = 0
			print("DROP request: '%s'" % resupply.request_drop(me)))
	if Settings.has_arg("shots"):
		_shot_series()
	if Settings.has_arg("cine") and host and ResourceLoader.exists("res://scripts/dev/cine.gd"):
		cine = load("res://scripts/dev/cine.gd").new()
		cine.name = "Cine"
		add_child(cine)
		cine.setup(self)
	if Settings.has_arg("screenshot"):
		get_tree().create_timer(float(Settings.arg("shot-delay", "8")), true).timeout.connect(func() -> void:
			get_viewport().get_texture().get_image().save_png(Settings.arg("screenshot"))
			if Settings.has_arg("quit-after-shot"):
				Settings.quit_game())


func _hud_test() -> void:
	if Settings.has_arg("esc-test") and hud:
		hud._esc_test()
	if Settings.has_arg("slot"):
		my_slot = int(Settings.arg("slot"))
	if Settings.has_arg("sight") and cam_rig:
		cam_rig.sight_on = true


## --shots=<dir> --shot-every=S --shot-count=N [--near-monster] [--quit-after-shot]: a series of screenshots
## (HUD included). --near-monster parks your unit about 140 m from the nearest monster, facing it, before each.
func _shot_series() -> void:
	var dir := Settings.arg("shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var every := float(Settings.arg("shot-every", "5"))
	var n := int(Settings.arg("shot-count", "4"))
	await get_tree().create_timer(float(Settings.arg("shot-delay", "6")), true).timeout
	for i in range(n):
		if Settings.has_arg("near-monster"):
			_park_near_monster()
			await get_tree().create_timer(0.6, true).timeout
		get_viewport().get_texture().get_image().save_png("%s/shot_%02d.png" % [dir, i])
		print("SHOT %s/shot_%02d.png" % [dir, i])
		if i < n - 1:
			await get_tree().create_timer(every, true).timeout
	if Settings.has_arg("quit-after-shot"):
		Settings.quit_game()


func _park_near_monster() -> void:
	var u := my_unit()
	var best = null
	for m in monsters:
		if is_instance_valid(m) and m.alive:
			best = m
			break
	if assault and u:
		var e := nearest_held(u.global_position)
		if not e.is_empty():
			best = e["node"]
	if goat_war and u and not goat_war.cur().is_empty():
		best = goat_war.cur()["statue"] if not Settings.has_arg("park-pen") else goat_war.cur()["pen"]
		if Settings.has_arg("park-barn"):
			best = goat_war.cur()["barn"]
	if u == null or best == null:
		return
	var mp: Vector3 = best.global_position
	var away: Vector3 = terrain.bases[1] - mp
	away.y = 0.0
	away = away.normalized() * float(Settings.arg("park-dist", "140"))
	# go round the monster until nothing (hills, trees) is between us and it
	var p := mp + away
	for k in range(12):
		var q: Vector3 = mp + away.rotated(Vector3.UP, k * TAU / 12.0)
		q.y = terrain.height_at(q.x, q.z) + 4.0
		_los_q.from = q
		_los_q.to = best.center() if best.has_method("center") else best.global_position + Vector3(0, 6, 0)
		_los_q.collision_mask = 1 | 8
		_los_q.exclude = []
		var hit := get_world_3d().direct_space_state.intersect_ray(_los_q)
		if hit.is_empty() or (hit["collider"] is Node and best.is_ancestor_of(hit["collider"])):
			p = q
			break
	p.y = terrain.height_at(p.x, p.z) + 1.0
	var look := mp - p
	look.y = 0.0
	var yaw := atan2(-look.x, -look.z)
	if u is RigidBody3D:
		(u as RigidBody3D).linear_velocity = Vector3.ZERO
		(u as RigidBody3D).angular_velocity = Vector3.ZERO
	u.global_transform = Transform3D(Basis(Vector3.UP, yaw), p)
	cam_rig.yaw = yaw + deg_to_rad(float(Settings.arg("park-yaw", "0")))
	cam_rig.pitch = float(Settings.arg("park-pitch", "0.18"))


static func _camo_for(biome: String) -> String:
	match biome:
		"desert": return "desert"
		"jungle": return "jungle"
		"snow": return "winter"
		"mountains": return "grey"
		"island": return "woodland"
	return "woodland"


## Sharp-enough 3D at a lower internal resolution on Retina screens and lower qualities (AMD FSR upscaling).
## Windows and Linux always report a screen scale of 1, so a big window (a 4K monitor) counts as high-res too.
func _apply_render_scale() -> void:
	Settings.apply_render_scale(get_viewport())


func _build_world() -> void:
	_apply_render_scale()
	var biome := str(map["biome"])
	var look = load(LOOK_PATH) if ResourceLoader.exists(LOOK_PATH) else null
	if look:
		look.sky_override = GD.goat_level(goat_level).get("sky", {}) if goat_level >= 0 and not Settings.has_arg("plain-sky") else {}
		if look.sky_override.get("snowfall", false):
			_make_snow()
	var env := WorldEnvironment.new()
	if look and look.has_method("make_environment"):
		env.environment = look.make_environment(biome, Settings.quality)
	else:
		var e := Environment.new()
		var sky := Sky.new()
		sky.sky_material = ProceduralSkyMaterial.new()
		e.sky = sky
		e.background_mode = Environment.BG_SKY
		e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		e.fog_enabled = true
		e.fog_density = 0.0004
		e.glow_enabled = true
		env.environment = e
	add_child(env)
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	if look and look.has_method("setup_sun"):
		add_child(_sun)
		look.setup_sun(_sun, biome, Settings.quality)
	else:
		_sun.rotation_degrees = Vector3(-50, 35, 0)
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = 500.0
		add_child(_sun)
	terrain = TerrainScript.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(map)
	var fx_script = load(EFFECTS_PATH) if ResourceLoader.exists(EFFECTS_PATH) and not Settings.has_arg("no-fx") else null
	if fx_script == null or not fx_script.can_instantiate():
		fx_script = FxStub
	fx = fx_script.new()
	fx.name = "Effects"
	if "biome" in fx:
		fx.biome = biome
	add_child(fx)
	units_root = Node3D.new()
	units_root.name = "Units"
	add_child(units_root)
	ballistics = BallisticsScript.new()
	ballistics.name = "Ballistics"
	add_child(ballistics)
	ballistics.setup(self)
	resupply = ResupplyScript.new()
	add_child(resupply)
	resupply.setup(self)
	var props = load(PROPS_PATH) if ResourceLoader.exists(PROPS_PATH) else null
	for i in range(terrain.flags.size()):
		flag_prog.append(0.0)
		flag_owner.append(-1)
		var fp: Vector3 = terrain.flags[i]
		if force:
			var n0 := Node3D.new()              # placeholder: no flags in Force on Force
			add_child(n0)
			flag_nodes.append(n0)
			continue
		var n: Node3D
		if props and props.has_method("flag_pole"):
			n = props.flag_pole(-1)
		else:
			n = Node3D.new()
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.08
			cm.bottom_radius = 0.1
			cm.height = 10.0
			mi.mesh = cm
			mi.position.y = 5.0
			n.add_child(mi)
		n.position = fp
		add_child(n)
		flag_nodes.append(n)
	cam_rig = CamScript.new()
	cam_rig.name = "CamRig"
	add_child(cam_rig)
	cam_rig.setup(self)
	hud = HudScript.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(self)
	radio = RadioScript.new()
	radio.name = "Radio"
	add_child(radio)
	radio.setup(self)
	if Sfx.has_method("music_play"):
		Sfx.music_play("battle")


# ---------------------------------------------------------------- people and bots
func new_player(pid: int, nm: String) -> Dictionary:
	return {"name": nm.substr(0, 16), "team": 1 if together else -1, "cls": "assault", "veh": "mbt", "upg": {},
		"uid": 0, "kills": 0, "deaths": 0, "score": 0, "dead_t": 0.0, "peer": pid,
		"ctl": {"move": Vector2.ZERO, "up": 0.0, "aim": Vector3.ZERO, "fire": false, "slot": 0, "sprint": false, "jump": false, "flares": false, "boom": false}}


## A bot's name: a goat name for the Horde in Goat War (Cairo's traitors keep human names half the time).
func bot_name(team: int, rng: RandomNumberGenerator) -> String:
	if goat_war and team == goats_team and not (goat_war.level.has("enemy_name") and rng.randf() < 0.5):
		return GOAT_NAMES[rng.randi() % GOAT_NAMES.size()]
	return BOT_NAMES[rng.randi() % BOT_NAMES.size()]


func humans_on(team: int, except_peer: int = 0) -> int:
	var n := 0
	for pid in players:
		if int(pid) != except_peer and int(players[pid]["team"]) == team:
			n += 1
	return n


## The owner's rule: you can't join a team that already has more people than the other one.
## (Equal teams: either. In "together" battles, and the campaign, everybody is on Blue against the bots.)
func can_join(team: int, peer: int) -> bool:
	if team != 0 and team != 1:
		return false
	if together:
		return team == 1
	return humans_on(team, peer) <= humans_on(1 - team, peer)


## Bots fill every seat nobody has taken: TEAM_SIZE per team.
func _balance_bots() -> void:
	for team in range(2):
		var want := maxi(0, GD.TEAM_SIZE - humans_on(team))
		if (monster_stage >= 0 or assault) and team == 0:
			want = 0          # the monsters (or the town's defenders) are Red's whole team
		if Settings.has_arg("no-bots") or practice:
			want = 0          # tests: only the units a test places (flight school: nobody but you)
		var have := []
		for b in bots:
			if int(b["team"]) == team and not b.get("retire", false):
				have.append(b)
		while have.size() < want:
			var nm: String = bot_name(team, _rng)
			var b := {"name": nm, "team": team, "uid": 0, "respawn": 1.0 + _rng.randf() * 2.0, "skill": float(skill_by_team[team]) + _rng.randf_range(-0.12, 0.12),
				"kills": 0, "deaths": 0, "score": 0, "retire": false}
			bots.append(b)
			have.append(b)
		while have.size() > want:
			var b: Dictionary = have.pop_back()
			b["retire"] = true
			if int(b["uid"]) == 0 or not units.has(int(b["uid"])):
				bots.erase(b)


## What a bot drives next: whatever its team has least of compared with the planned mix (vehicles outlive
## soldiers, so picking at random would slowly turn every team into tanks), with a little chance.
func _bot_vehicle(team: int) -> String:
	var mix: Dictionary = mix_by_team[team]
	var total := 0.0
	for k in mix:
		total += float(mix[k])
	var have := {}
	var n := 0
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and u.alive and int(u.team) == team and int(u.owner_peer) == 0:
			var k: String = str(u.kind) if u.is_vehicle else "soldier"
			have[k] = int(have.get(k, 0)) + 1
			n += 1
	var best := "soldier"
	var best_gap := -1e9
	for k in mix:
		if str(k) != "soldier" and not air_slot_free(team, str(k)):
			continue
		var want := float(mix[k]) / total * float(n + 1)
		var gap := want - float(have.get(k, 0)) + _rng.randf_range(0.0, 0.6)
		if gap > best_gap:
			best_gap = gap
			best = str(k)
	return best


## A soldier class for a bot: the goats' team picks from its squad weights, people's team from the human classes.
func bot_class(team: int) -> String:
	if team == goats_team:
		var squad: Dictionary = GD.goat_level(goat_level).get("squad", GD.GOAT_SQUAD) if goat_level >= 0 else GD.GOAT_SQUAD
		var total := 0
		for k in squad:
			total += int(squad[k])
		var r := _rng.randi() % maxi(1, total)
		for k in squad:
			r -= int(squad[k])
			if r < 0:
				return str(k)
	return GD.CLASS_ORDER[_rng.randi() % GD.CLASS_ORDER.size()]


## Room for one more aircraft of this kind on the team? person = a person asking (2.0.8): only people's aircraft
## count against them, so the computer's pilots never take every jet away from the kids. The gunship has its own
## limit (one a team) and doesn't count as a jet.
func air_slot_free(team: int, veh: String, person := false) -> bool:
	if not GD.VEHICLES.has(veh):
		return true
	var k := str(GD.VEHICLES[veh]["kind"])
	if not GD.TEAM_LIMITS.has(k) and not GD.TEAM_LIMITS.has(veh):
		return true
	var n := 0
	var same := 0
	for uid in units:
		var u = units[uid]
		if not (u.alive and u.is_vehicle and int(u.team) == team and str(u.data["kind"]) == k):
			continue
		if str(u.kind) == veh:
			same += 1
		if person and int(u.owner_peer) == 0:
			continue
		if not GD.TEAM_LIMITS.has(str(u.kind)):
			n += 1
	if GD.TEAM_LIMITS.has(veh):
		return same < int(GD.TEAM_LIMITS[veh])        # one gunship a team
	return n < int(GD.TEAM_LIMITS[k])


func spawn_unit(team: int, veh: String, cls: String, upg: Dictionary, owner_peer: int, pname: String, at_flag: int, skill: float) -> Node:
	var uid := next_uid
	next_uid += 1
	var u: Node
	if veh == "soldier" or not GD.VEHICLES.has(veh):
		var s := SoldierScript.new()
		if goat_war and team == goats_team:
			s.transform = goat_war.goat_spawn(false, _rng)
		else:
			s.transform = terrain.soldier_spawn(team, at_flag, _rng)
		s.name = "U%d" % uid
		units_root.add_child(s)
		s.setup(self, uid, team, cls, upg, false, camo_by_team[team])
		s.set_meta("spawn_at", s.global_position)
		u = s
	else:
		var v := VehicleScript.new()
		var kind := str(GD.VEHICLES[veh]["kind"])
		var xf: Transform3D
		match kind:
			"heli": xf = _free_spot(team, "heli")
			"jet": xf = _free_jet_spot(team)
			_: xf = goat_war.goat_spawn(true, _rng) if goat_war and team == goats_team else _free_spot(team, "ground")
		v.transform = xf
		v.name = "U%d" % uid
		units_root.add_child(v)
		v.setup(self, uid, team, veh, cls, upg, false, camo_by_team[team])
		u = v
	u.owner_peer = owner_peer
	u.pname = pname
	units[uid] = u
	if goat_war and goat_war.guns_jammed and team != goats_team and not u.is_vehicle:
		goat_war.arm_for_melee(u)      # the finale: knife and headbutt
	u.tree_exiting.connect(_on_unit_gone.bind(uid))
	if owner_peer == 0:
		var brain := BotScript.new()
		brain.setup(self, u, skill)
		u.bot = brain
	return u


func _free_spot(team: int, kind: String) -> Transform3D:
	for i in range(24):
		var slot := _rng.randi() % (3 if kind == "heli" else 18)
		var xf: Transform3D = terrain.heli_spawn(team, slot) if kind == "heli" else terrain.base_spawn(team, slot)
		var clear := true
		for u in units_near(xf.origin, 9.0 if kind == "heli" else 6.5):
			if u.is_vehicle and u.alive:
				clear = false
				break
		if clear:
			return xf
	return terrain.base_spawn(team, _rng.randi() % 18)


## Jets start in the air: pick one of six slots with no other aircraft near it.
func _free_jet_spot(team: int) -> Transform3D:
	var start := _rng.randi() % 6
	for i in range(6):
		var xf: Transform3D = terrain.jet_spawn(team, start + i)
		var clear := true
		for u in units_near(xf.origin, 120.0):
			if u.air and u.alive:
				clear = false
				break
		if clear:
			return xf
	return terrain.jet_spawn(team, start)


func _on_unit_gone(uid: int) -> void:
	units.erase(uid)


## Monster Campaign: the stage's monsters come out of Red's base (two of them side by side).
func _spawn_monsters() -> void:
	var ids: Array = GD.monster_stage(monster_stage)["monsters"]
	var b: Vector3 = terrain.bases[0]
	var toward: Vector3 = (terrain.bases[1] - b)
	toward.y = 0.0
	toward = toward.normalized()
	var side := toward.cross(Vector3.UP)
	for i in range(ids.size()):
		var p: Vector3 = b + toward * 120.0 + side * (float(i) - (ids.size() - 1) * 0.5) * 160.0
		p.y = terrain.height_at(p.x, p.z)
		spawn_monster(str(ids[i]), p, toward)


func spawn_monster(id: String, p: Vector3, facing: Vector3) -> Node:
	var uid := next_uid
	next_uid += 1
	var m := MonsterScript.new()
	m.name = "U%d" % uid
	units_root.add_child(m)
	m.rotation.y = atan2(-facing.x, -facing.z)
	m.global_position = p
	m.setup(self, uid, 0, id, false)
	if m.flyer:
		m.global_position.y = p.y + m.fly_h
	units[uid] = m
	monsters.append(m)
	m.tree_exiting.connect(_on_unit_gone.bind(uid))
	return m


func monsters_alive() -> int:
	var n := 0
	for m in monsters:
		if is_instance_valid(m) and m.alive:
			n += 1
	return n


# ---------------------------------------------------------------- deploying
## Called by the HUD's deploy screen (and on the host for a friend's request).
func deploy_me(choice: Dictionary) -> void:
	my_choice = choice.duplicate()
	var upg := Profile.upgrades_for(str(choice.get("veh", "mbt")))
	if Settings.has_arg("snorkel"):
		upg["snorkel"] = 1           # test: as if the snorkel were bought
	if host:
		var why := request_deploy(me, choice, upg)
		if why != "":
			hud.message(why, 3.0)
			hud.deploy_reply(why)
	else:
		_rpc_deploy.rpc_id(1, int(choice.get("team", -1)), str(choice.get("cls", "assault")), str(choice.get("veh", "mbt")), int(choice.get("spawn", -1)), upg)


## Host: check a deploy request and spawn the unit. Returns "" or why not.
func request_deploy(pid: int, choice: Dictionary, upg_in: Dictionary) -> String:
	if state != "playing":
		return "The battle is over."
	if not players.has(pid):
		return "Not in this battle."
	var p: Dictionary = players[pid]
	if int(p["uid"]) != 0 and units.has(int(p["uid"])) and units[int(p["uid"])].alive:
		return "You're already in the battle."
	var team := int(choice.get("team", -1))
	if team != 0 and team != 1:
		return "Pick a team first."
	if clock - float(p.get("died_at", -99.0)) < 2.0:
		return "Wait a moment..."
	if team != int(p["team"]):
		if not can_join(team, pid):
			return "%s has more players. Join %s to keep it fair!" % [team_names[clampi(team, 0, 1)], team_names[1 - clampi(team, 0, 1)]]
		p["team"] = team
		_balance_bots()
	var cls := str(choice.get("cls", "assault"))
	if not GD.CLASS_ORDER.has(cls):
		cls = "assault"          # people play people (the goat classes are the Horde's)
	var veh := str(choice.get("veh", "soldier"))
	if veh != "soldier" and not GD.VEHICLES.has(veh):
		veh = "soldier"
	if veh != "soldier" and not air_slot_free(team, veh, true):
		if GD.TEAM_LIMITS.has(veh):
			return "Your team already has a %s up. Only one at a time: pick something else." % str(GD.VEHICLES[veh]["name"])
		return "Your team already has %d %s in the air. Pick something else." % [int(GD.TEAM_LIMITS[str(GD.VEHICLES[veh]["kind"])]), "helicopters" if str(GD.VEHICLES[veh]["kind"]) == "heli" else "jets"]
	var duel: bool = goat_war != null and goat_war.guns_jammed and team != int(goats_team)
	if duel:
		veh = "soldier"          # single combat: on foot, straight into the ring (a tank's guns are jammed anyway)
	var at_flag := int(choice.get("spawn", -1))
	if at_flag >= 0 and (at_flag >= flag_owner.size() or int(flag_owner[at_flag]) != team or veh != "soldier"):
		at_flag = -1
	var upg := {}
	for k in GD.UPGRADES:
		upg[k] = clampi(int(upg_in.get(k, 0)) if typeof(upg_in.get(k, 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0, GD.upgrade_max(k))
	p["cls"] = cls
	p["veh"] = veh
	var u := spawn_unit(team, veh, cls, upg, pid, str(p["name"]), at_flag, 0.5)
	p["uid"] = u.uid
	if duel:
		goat_war.join_duel(u, pid)
	if pid == me:
		hud.hide_deploy()
	else:
		_rpc_deployed.rpc_id(pid, u.uid)
	if pid == me:
		Sfx.play2d("deploy")
	return ""


func my_unit() -> Node:
	if host:
		var p: Dictionary = players.get(me, {})
		var u = units.get(int(p.get("uid", 0)))
		return u if u and is_instance_valid(u) else null
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and int(u.owner_peer) == me and u.alive:
			return u
	return null


func my_uid() -> int:
	var u := my_unit()
	return int(u.uid) if u else -1


func my_team() -> int:
	if host:
		return int(players.get(me, {}).get("team", -1))
	return int(my_choice.get("team", -1)) if _my_team_remote < 0 else _my_team_remote


var _my_team_remote := -1


# ---------------------------------------------------------------- the frame
func _physics_process(dt: float) -> void:
	if not host:
		_client_step(dt)
		return
	if state == "playing":
		clock += dt
	net_time += dt
	_local_controls()
	for pid in players:
		var p: Dictionary = players[pid]
		var u = units.get(int(p["uid"]))
		if u and is_instance_valid(u) and u.alive:
			if int(pid) == me:
				_apply_ctl(u, _my_ctl)
			else:
				_apply_ctl(u, p["ctl"])
		elif int(p["uid"]) != 0:
			p["dead_t"] = float(p["dead_t"]) + dt
	for b in bots:
		var u = units.get(int(b["uid"]))
		if u and is_instance_valid(u) and u.alive:
			if u.bot and state == "playing":
				u.bot.update(dt)
			elif state != "playing":
				u.ctl["fire"] = false
		else:
			if b.get("retire", false):
				continue
			b["respawn"] = float(b["respawn"]) - dt
			if b["respawn"] <= 0.0 and state == "playing":
				if goat_war and int(b["team"]) == int(goats_team) and int(b.get("deaths", 0)) > 0 and not goat_war.reinforce():
					b["respawn"] = 2.0          # the sector they guard has no more goats to send (barn smashed, ran out)
					continue
				var veh := _bot_vehicle(int(b["team"]))
				var cls := bot_class(int(b["team"]))
				var at := -1
				if veh == "soldier":
					var owned := []
					for i in range(flag_owner.size()):
						if int(flag_owner[i]) == int(b["team"]):
							owned.append(i)
					if not owned.is_empty() and _rng.randf() < 0.6:
						at = owned[_rng.randi() % owned.size()]
				var nu := spawn_unit(int(b["team"]), veh, cls, {}, 0, str(b["name"]), at, float(b["skill"]))
				b["uid"] = nu.uid
				b["respawn"] = GD.RESPAWN_TIME
	for gid in garrison:
		var gu = units.get(int(gid))
		if gu and is_instance_valid(gu) and gu.alive and gu.bot:
			if state == "playing":
				gu.bot.update(dt)
			else:
				gu.ctl["fire"] = false
	for i in range(bots.size() - 1, -1, -1):
		var b: Dictionary = bots[i]
		if b.get("retire", false) and (int(b["uid"]) == 0 or not units.has(int(b["uid"])) or not units[int(b["uid"])].alive):
			bots.remove_at(i)
	_flag_t -= dt
	if _flag_t <= 0.0:
		_flag_t = 0.25
		_update_flags(0.25)
		_abandoned(0.25)
		_resupply(0.25)
	if online:
		_flush_shots()
		_snap_t -= dt
		if _snap_t <= 0.0:
			_snap_t = 0.05
			_send_snapshot()
		_ammo_t -= dt
		if _ammo_t <= 0.0:
			_ammo_t = 0.2
			_send_ammo()
	if state == "ended":
		_end_t += dt
	if Settings.has_arg("probe"):
		_probe_t -= dt
		if _probe_t <= 0.0:
			_probe_t = 4.0
			_probe()
	if Settings.has_arg("ammo-test") or Settings.has_arg("leave-test"):
		_rule_tests(dt)
	if Settings.has_arg("die-test"):
		_die_test(dt)
	if Settings.has_arg("kill-test") and host:
		_kill_test(dt)


var _probe_t := 0.0
var _test_t := 0.0
var _test_step := 0


## --kill-test: from 5 s in, every player "kills" an enemy every 1.2 s, vehicles and soldiers in turn (the kill
## pop-up and the kill count; on Wi-Fi the friends too).
var _kt := -5.0
var _kt_n := 0

func _kill_test(dt: float) -> void:
	_kt += dt
	if _kt < 1.2:
		return
	_kt = 0.0
	_kt_n += 1
	for pid in players:
		var pu = units.get(int(players[pid]["uid"]))
		if pu == null or not is_instance_valid(pu) or not pu.alive:
			continue
		for want in [_kt_n % 2 == 1, _kt_n % 2 == 0]:
			var got := false
			for uid in units.keys():
				var e = units[uid]
				if is_instance_valid(e) and e.alive and int(e.team) != int(pu.team) and bool(e.is_vehicle) == want and e.get("is_monster") != true:
					unit_killed(e, int(pu.uid), "cannon120", "ammo" if _kt_n == 3 else "")
					got = true
					break
			if got:
				break


## --die-test: 6 s after deploying, the nearest enemy "hits" you with its main gun (tests the killcam).
var _die_t := 0.0


func _die_test(dt: float) -> void:
	_die_t += dt
	if _die_t < 6.0:
		return
	for pid in players:
		var pu = units.get(int(players[pid]["uid"]))
		if pu and is_instance_valid(pu) and pu.alive:
			_die_one(pu)


func _die_one(u: Node) -> void:
	var best = null
	var bd := 1e9
	for uid in units:
		var e = units[uid]
		if is_instance_valid(e) and e.alive and int(e.team) != int(u.team) and e.is_vehicle:
			var d: float = e.global_position.distance_to(u.global_position)
			if d < bd:
				bd = d
				best = e
	if best == null:
		return
	var m: Node3D = best.weapons[0]["muzzles"][0]
	u.set_meta("last_shot", [m.global_position, u.global_position + Vector3(0, 1.0, 0), str(best.weapons[0]["id"]), clock])
	print("DIETEST killed by %s %s from %.0f m" % [best.pname, best.kind, bd])
	unit_killed(u, best.uid, str(best.weapons[0]["id"]), "pen")


## --ammo-test: empty your weapons at the base and print them refilling. --leave-test: earn 50 coins, leave early.
func _rule_tests(dt: float) -> void:
	var u := my_unit()
	if u == null:
		return
	_test_t += dt
	if Settings.has_arg("ammo-test"):
		if _test_step == 0 and _test_t > 1.0:
			_test_step = 1
			for s in u.weapons:
				if Arms.full(s) > 0:
					s["mag"] = 0
					s["reserve"] = 0
			print("AMMO emptied, out_of_ammo=", out_of_ammo(u.weapons[0]), " in_resupply=", in_resupply(u))
		elif _test_step >= 1 and _test_t > 1.0 + _test_step * 2.0:
			_test_step += 1
			var a := []
			for s in u.weapons:
				a.append("%s %d/%d" % [s["id"], int(s["mag"]), int(s["reserve"])])
			print("AMMO t=%.0f %s" % [_test_t, ", ".join(a)])
	if Settings.has_arg("leave-test") and _test_step == 0 and _test_t > 2.0:
		_test_step = 1
		coins_earned = 50
		print("LEAVE coins before=", Profile.coins())
		leave()


## --probe-perf: how long the frames since the last line took (the middle one, and the slowest one in a hundred), and the
## graphics chip's share. Only worth believing when nothing else is running on the computer.
var _perf_ms := PackedFloat32Array()
var _perf_gpu := PackedFloat32Array()

func _perf_sample(dt: float) -> void:
	var vp := get_viewport().get_viewport_rid()
	if _perf_ms.is_empty() and _perf_gpu.is_empty():
		RenderingServer.viewport_set_measure_render_time(vp, true)
	_perf_ms.append(dt * 1000.0)
	_perf_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))


func _perf_line() -> String:
	if _perf_ms.size() < 10:
		return "PERFMS too few frames"
	_perf_ms.sort()
	_perf_gpu.sort()
	var n := _perf_ms.size()
	var t := "PERFMS frames=%d median=%.1f ms slowest1%%=%.1f ms gpu=%.1f ms gpu_slowest1%%=%.1f ms quality=%d" % [n, _perf_ms[n / 2],
		_perf_ms[int(n * 0.99)], _perf_gpu[n / 2], _perf_gpu[int(n * 0.99)], Settings.quality]
	_perf_ms.clear()
	_perf_gpu.clear()
	return t


## --probe: a line about the battle every 4 seconds (for testing without looking).
func _probe() -> void:
	if goat_war:
		print(goat_war.probe_line())
	if breakables:
		print(breakables.probe_line())
	var counts := {}
	var alive := 0
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and u.alive:
			alive += 1
			var k: String = str(u.kind) if u.is_vehicle else "soldier"
			counts[k] = counts.get(k, 0) + 1
	var mu := my_unit()
	var kills := 0
	for b in bots:
		kills += int(b["kills"])
	if Settings.has_arg("probe-perf"):
		print(_perf_line())
		print("PERF process=%.1fms physics=%.1fms draws=%d prims=%dk objs=%d window=%s scale=%.2f" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			str(get_viewport().get_visible_rect().size * get_window().content_scale_factor if get_window() else Vector2.ZERO) + " px=" + str(DisplayServer.window_get_size()) + " dpi_scale=" + str(DisplayServer.screen_get_scale()),
			get_viewport().scaling_3d_scale])
	if Settings.has_arg("probe-iff") and hud:
		var cr = cam_rig
		print("IFF spotted_enemies=%d aim_unit=%s aim_dist=%.0f my_team=%d objective=%d" % [hud._spotted.size(),
			(str(cr.aim_unit.kind) + " team " + str(cr.aim_unit.team)) if cr.aim_unit and is_instance_valid(cr.aim_unit) else "-", cr.aim_dist, my_team(),
			objective_flag(my_team(), my_unit().global_position) if my_unit() else -1])
	if Settings.has_arg("probe-model"):
		for mo in monsters:
			if is_instance_valid(mo):
				for vi in mo.model.find_children("*", "VisualInstance3D", true, false):
					var g := vi as VisualInstance3D
					var gb: AABB = g.global_transform * g.get_aabb()
					print("  MODEL %s %s vis=%s layers=%d pos=%s aabb_min=%s aabb_size=%s ground=%.1f" % [mo.pname, g.name, g.is_visible_in_tree(), g.layers, str(g.global_position.snapped(Vector3.ONE)),
						str(gb.position.snapped(Vector3.ONE)), str(gb.size.snapped(Vector3.ONE)), terrain.height_at(mo.global_position.x, mo.global_position.z)])
				for hn in mo.model.find_children("Hit_*", "", true, false):
					print("    HIT %s at %s" % [hn.name, str((hn as Node3D).global_position.snapped(Vector3.ONE))])
				print("  ROOT %s pos=%s model_pos=%s model_vis=%s cam=%s" % [mo.pname, str(mo.global_position.snapped(Vector3.ONE)), str(mo.model.global_position.snapped(Vector3.ONE)), mo.model.is_visible_in_tree(), str(cam_rig.cam.global_position.snapped(Vector3.ONE)) if cam_rig and cam_rig.cam else "-"])
	if assault:
		var downs := 0
		for bid in _town_state:
			if int(_town_state[bid]["fall"]) == 0:
				downs += 1
		var dmg_h := 0.0
		var fallen_h := 0
		if _city_script():
			for bid in _blds:
				if _blds[bid]["city"]:
					dmg_h += 1.0 - float(_city.integrity(_blds[bid]["node"]))
					if _city.is_down(_blds[bid]["node"]):
						fallen_h += 1
		print("TOWN held=%d/%d defenders=%d/%d collapsed=%d broken_panels=%d damage=%.2f fallen=%d" % [held_count(), _blds.size(), int(tickets[0]), garrison_start, downs,
			_town_state.values().reduce(func(a, st): return a + (st["broken"] as PackedInt32Array).size(), 0), dmg_h, fallen_h])
	for mo in monsters:
		if is_instance_valid(mo):
			print("MONSTER %s hp=%d/%d action=%s t=%.1f pos=%s air=%s under=%s rise=%.2f tgt=%s rage=%.0f" % [mo.pname, int(mo.hp), int(mo.max_hp), mo.action, mo.act_t, str(mo.global_position.snapped(Vector3.ONE)), mo.air, mo.under, mo.rise, (str(mo.target.kind) if mo.target and is_instance_valid(mo.target) else "-"), mo.rage])
	print("PROBE t=%.0f fps=%d units=%d %s tickets=%d:%d flags=%s shots=%d bot_kills=%d me=%s hp=%s" % [clock, Engine.get_frames_per_second(), alive, str(counts),
		int(tickets[0]), int(tickets[1]), str(flag_owner), ballistics.shots.size(), kills,
		str(mu.global_position.snapped(Vector3(0.1, 0.1, 0.1))) if mu else "-", str(int(mu.hp)) if mu else "-"])
	if Settings.has_arg("probe-detail"):
		for uid in units:
			var u = units[uid]
			if not is_instance_valid(u) or not u.alive:
				continue
			var k: String = str(u.kind) if u.is_vehicle else "s:" + str(u.cls)
			if Settings.arg("probe-detail") != "1" and not k.contains(Settings.arg("probe-detail")):
				continue
			var tgt = u.bot.target if u.bot else null
			var gh: float = terrain.height_at(u.global_position.x, u.global_position.z)
			print("   %s t%d %s pos=%s agl=%.0f v=%.1f hp=%d goal=%d tgt=%s d=%s fire=%s slot=%d move=%s" % [u.pname, u.team, k, str(u.global_position.snapped(Vector3(1, 1, 1))), u.global_position.y - gh,
				u.linear_velocity.length(), int(u.hp), u.bot.goal_flag if u.bot else -9, (str(tgt.kind) if tgt and is_instance_valid(tgt) else "-"),
				("%.0f" % u.global_position.distance_to(tgt.global_position)) if tgt and is_instance_valid(tgt) else "-", str(u.ctl.get("fire", false)), int(u.ctl.get("slot", 0)), str(u.ctl.get("move", Vector2.ZERO))])


var aim_test: Node = null
var _turn_case := 0
var _turn_t := -1.0
var _my_ctl := {"move": Vector2.ZERO, "up": 0.0, "aim": Vector3.ZERO, "fire": false, "slot": 0, "sprint": false, "jump": false, "flares": false, "boom": false}


## Read this computer's keys, mouse and controller into controls.
func _local_controls() -> void:
	var playing: bool = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and hud.playing_input()) or Settings.arg("ditch-test") == "turn"
	var mv := Vector2(Input.get_axis("left", "right"), Input.get_axis("back", "forward")) if playing else Vector2.ZERO
	var nose := Input.get_axis("nose_down", "nose_up") if playing else 0.0
	if nose != 0.0 and (my_unit() == null or not cam_rig._jetlike(my_unit())):
		nose = 0.0
	if nose != 0.0:
		# in a jet the up and down arrows move the nose (cam._jet_help); only W and S are the throttle
		mv.y = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	_my_ctl["move"] = mv
	_my_ctl["up"] = clampf(Input.get_axis("down", "up") + nose, -1.0, 1.0) if playing else 0.0
	_my_ctl["aim"] = cam_rig.aim
	_my_ctl["fire"] = playing and Input.is_action_pressed("fire")
	_my_ctl["sprint"] = playing and Input.is_action_pressed("sprint")
	_my_ctl["jump"] = playing and Input.is_action_pressed("up")
	_my_ctl["flares"] = playing and Input.is_action_pressed("flares")
	_my_ctl["boom"] = playing and Input.is_action_pressed("boom")
	_my_ctl["slot"] = my_slot
	if Settings.has_arg("drive-test"):
		_drive_test()
	if Settings.has_arg("ditch-test"):
		_ditch_test()
	if Settings.has_arg("gunship-test"):
		_gunship_test()
	if Settings.has_arg("laser-test"):
		_laser_test()
	if Settings.has_arg("aim-test"):
		if aim_test == null and ResourceLoader.exists("res://scripts/dev/aim_test.gd"):
			aim_test = load("res://scripts/dev/aim_test.gd").new()          # does the gun point where you look?
			aim_test.battle = self
			add_child(aim_test)
		if aim_test:
			aim_test.step(my_unit(), _my_ctl, get_physics_process_delta_time())


## --laser-test (with --autodeploy --vehicle=soldier --class=scout): lase the nearest enemy vehicle within 900 m
## (else the current goat statue) and print the dot; our bot jets with guided bombs should bomb it.
var _lt_print := 0.0
func _laser_test() -> void:
	var u := my_unit()
	if u == null or u.is_vehicle:
		return
	var ls := -1
	for i in u.weapons.size():
		if str(u.weapons[i]["id"]) == "laser":
			ls = i
	if ls < 0:
		return
	var best = null
	var bd := 900.0
	for uid in units:
		var e = units[uid]
		if is_instance_valid(e) and e.alive and int(e.team) != int(u.team) and e.is_vehicle and not e.air and e.get("is_monster") != true:
			var d: float = e.global_position.distance_to(u.global_position)
			if d < bd:
				bd = d
				best = e
	var at := Vector3.ZERO
	if best:
		at = best.global_position + Vector3(0, 1.0, 0)
	elif goat_war and goat_war.statue_point() != Vector3.ZERO:
		at = goat_war.statue_point()
	my_slot = ls
	_my_ctl["slot"] = ls
	if at != Vector3.ZERO:
		_my_ctl["aim"] = at
		_my_ctl["fire"] = true
	_lt_print -= get_physics_process_delta_time()
	if _lt_print <= 0.0:
		_lt_print = 4.0
		print("LASERTEST target=%s at %.0f m dot=%s bomber=%s" % [str(best.kind) if best else "statue", u.global_position.distance_to(at) if at != Vector3.ZERO else -1.0,
			str(laser_spot(int(u.team)).snapped(Vector3.ONE)) if laser_spot(int(u.team)) != Vector3.INF else "-", str(has_bomber(int(u.team)))])


## --gunship-test (with --autodeploy --vehicle=gunship): aim at the nearest enemy on the ground, fire, change guns
## every 10 s, and print the orbit (radius, height) and the hits (2.0.8).
var _gt := 0.0
var _gt_print := 0.0
var _gt_ref := Vector3.INF
var _gt_drift := 0.0
var _gt_r := Vector2(1e9, 0.0)
var _gt_y := Vector2(1e9, -1e9)
func _gunship_test() -> void:
	var u := my_unit()
	if u == null or not u.is_vehicle or not u.data.get("orbit", false):
		return
	var dt := get_physics_process_delta_time()
	_gt += dt
	var best = null
	var bd := 1e9
	for uid in units:
		var e = units[uid]
		if is_instance_valid(e) and e.alive and int(e.team) != int(u.team) and not e.air and e.get("is_monster") != true:
			var d: float = e.global_position.distance_to(u.global_position)
			if d < bd:
				bd = d
				best = e
	if Settings.arg("gunship-test") == "burst":
		# --gunship-test=burst: one click of the 40 mm (4 shells), later one click cut short by picking another gun, then back
		my_slot = 0 if _gt > 12.3 and _gt < 14.0 else 1
		_my_ctl["slot"] = my_slot
		_my_ctl["aim"] = Vector3(u.orbit_center.x, terrain.height_at(u.orbit_center.x, u.orbit_center.z), u.orbit_center.z)
		_my_ctl["fire"] = (_gt > 8.0 and _gt < 8.05) or (_gt > 12.0 and _gt < 12.05)
		_gt_print -= dt
		if _gt_print <= 0.0 and _gt > 7.0:
			_gt_print = 1.0
			print("BURST t=%.1f gun=%d hopper=%d" % [_gt, my_slot + 1, int(u.weapons[1]["mag"])])
		return
	if Settings.arg("gunship-test") == "steady":
		# --gunship-test=steady [--sight]: nobody touches the mouse; how far does the crosshair move over the ground,
		# and how much do the circle and the height change?
		var rl: Vector3 = u.global_position - u.orbit_center
		if _gt > 12.0:
			if _gt_ref == Vector3.INF:
				_gt_ref = cam_rig.aim
			_gt_drift = maxf(_gt_drift, _gt_ref.distance_to(cam_rig.aim))
			_gt_r = Vector2(minf(_gt_r.x, Vector2(rl.x, rl.z).length()), maxf(_gt_r.y, Vector2(rl.x, rl.z).length()))
			_gt_y = Vector2(minf(_gt_y.x, u.global_position.y), maxf(_gt_y.y, u.global_position.y))
		_gt_print -= dt
		if _gt_print <= 0.0:
			_gt_print = 5.0
			var gd: float = rad_to_deg((-u.gun.global_basis.z).angle_to((cam_rig.aim - u.gun.global_position).normalized())) if u.gun else -1.0
			print("STEADY t=%.0f crosshair moved %.2f m, circle %.0f-%.0f m, height %.0f-%.0f m, gun %.1f deg off, at %.0f m" % [_gt, _gt_drift, _gt_r.x, _gt_r.y, _gt_y.x, _gt_y.y, gd, cam_rig.aim_dist])
		return
	var slot_now := int(_gt / 10.0) % 3
	my_slot = slot_now
	_my_ctl["slot"] = slot_now
	if best:
		_my_ctl["aim"] = best.global_position + Vector3(0, 1.0, 0)
		_my_ctl["fire"] = _gt > 6.0
	_my_ctl["move"] = Vector2(0, 1.0 if _gt > 30.0 and _gt < 40.0 else 0.0)
	_gt_print -= dt
	if _gt_print <= 0.0:
		_gt_print = 3.0
		var rel: Vector3 = u.global_position - u.orbit_center
		print("GUNSHIP t=%.0f r=%.0f agl=%.0f gun=%s target=%s at %.0f m  ammo=%s  kills=%d hp=%d" % [_gt, Vector2(rel.x, rel.z).length(),
			u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z), str(u.weapons[slot_now]["id"]),
			str(best.kind) if best and best.is_vehicle else (str(best.cls) if best else "-"), bd,
			str(u.weapons.map(func(w): return int(w["mag"]))), int(players[me].get("kills", 0)) if players.has(me) else -1, int(u.hp)])


## --ditch-test=ram|stand|satchel: the last-ditch moves by script, with enemies placed next to you (host).
##   ram: your vehicle (--vehicle=mbt) hits an enemy jeep at 14 m/s.  stand: your vehicle at 30% health holds B
##   with an IFV, a soldier and a jeep round it.  satchel (--class=engineer): throw one at a light tank, step back,
##   set it off; then throw the second and set it off too close.
var _dt2 := 0.0
var _dstep := 0
var rocket_aim = null
var _glide_home := Vector3.ZERO
var _glide_min := 1e9
var _glide_sum := 0.0
var _glide_n := 0
var _dtest_units: Array = []


func _turn_press(key: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = key
	e.pressed = down
	Input.parse_input_event(e)


func _ditch_test() -> void:
	var u := my_unit()
	var mode := Settings.arg("ditch-test")
	if u == null:
		return
	if not host:
		# a Wi-Fi friend in "stand" mode presses B twice (the host has put their vehicle at 30%): tests B over Wi-Fi
		_dt2 += get_physics_process_delta_time()
		_my_ctl["boom"] = mode == "stand" and ((_dt2 > 4.0 and _dt2 < 4.12) or (_dt2 > 6.0 and _dt2 < 6.12))
		if mode == "stand" and _dt2 > 5.5 and _dstep == 0:
			_dstep = 1
			print("DITCH friend sees armed=%.1f" % float(u.armed))
		return
	_dt2 += get_physics_process_delta_time()
	if mode == "stand":
		for pid in players:
			var pu = units.get(int(players[pid]["uid"]))
			if pid != me and pu and is_instance_valid(pu) and pu.alive and pu.is_vehicle and not pu.has_meta("ditch_hurt"):
				pu.set_meta("ditch_hurt", true)
				pu.spawn_safe = 0.0
				pu.hp = pu.max_hp * 0.3
				print("DITCH friend %s's %s put at 30%%" % [pu.pname, pu.kind])
	var fwd: Vector3 = -u.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	if _dstep == 0 and _dt2 > 2.0:
		_dstep = 1
		u.spawn_safe = 0.0
		var places := {"ram": [["jeep", fwd * 16.0]], "stand": [["ifv", right * 8.5], ["soldier", -right * 5.0], ["jeep", -fwd * 9.0], ["soldier", fwd * 6.0]],
			"satchel": [["light_tank", fwd * 12.0]]}
		for pl in places.get(mode, []):
			var q: Vector3 = u.global_position + pl[1]
			q.y = terrain.height_at(q.x, q.z) + 0.6
			var e := spawn_unit(0, str(pl[0]), "assault", {}, 0, "Test" + str(pl[0]), -1, 0.5)
			e.global_transform = Transform3D(Basis(Vector3.UP, atan2(-right.x, -right.z)), q)
			e.spawn_safe = 0.0
			if e.bot:
				e.bot = null       # stands still (not in the bots list either)
			_dtest_units.append(e)
		print("DITCH %s placed %d enemies; me=%s hp=%d" % [mode, _dtest_units.size(), u.kind if u.is_vehicle else u.cls, int(u.hp)])
	if _dstep == 0:
		return
	match mode:
		"dive":
			# --ditch-test=dive --vehicle=attack_jet: point your jet straight down 45 m over the ground at low throttle
			if _dstep == 1:
				_dstep = 2
				var gp: Vector3 = u.global_position
				gp.y = terrain.height_at(gp.x, gp.z) + 45.0
				u.global_transform = Transform3D(Basis.looking_at(Vector3(0.05, -1, 0).normalized(), Vector3.FORWARD), gp)
				u.jet_speed = 62.0
				u.jet_set = float(u.data["min_speed"])
				u.spawn_safe = 0.0
			_my_ctl["move"] = Vector2(0, -1)
			_my_ctl["aim"] = u.global_position + Vector3(0.05, -1, 0) * 400.0
			_dt_print -= get_physics_process_delta_time()
			if _dt_print <= 0.0 and _dt2 < 12.0:
				_dt_print = 0.5
				print("DIVE t=%.1f alive=%s hp=%d height=%.1f speed=%.0f nose_y=%.2f moved_v=%.1f" % [_dt2, str(u.alive), int(u.hp),
					u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z), float(u.jet_speed), (-u.global_basis.z).y, u.linear_velocity.length()])
		"climb":
			# --ditch-test=climb --vehicle=fighter: 300 m up, slowest speed, S (brake) held, looking 12 degrees up: it must climb
			if _dstep == 1:
				_dstep = 2
				var gp: Vector3 = u.global_position
				gp.y = terrain.height_at(gp.x, gp.z) + 300.0
				u.global_transform = Transform3D(Basis.looking_at(Vector3(0, 0, -1), Vector3.UP), gp)
				u.jet_speed = float(u.data["min_speed"])
				u.jet_set = u.jet_speed
				u.spawn_safe = 0.0
			var f2: Vector3 = -u.global_basis.z
			f2.y = 0.0
			_my_ctl["move"] = Vector2(0, -1)
			_my_ctl["aim"] = u.global_position + f2.normalized() * 400.0 + Vector3(0, 85.0 if _dt2 < 12.0 else 0.0, 0)
			_dt_print -= get_physics_process_delta_time()
			if _dt_print <= 0.0 and _dt2 < 20.0:
				_dt_print = 2.0
				print("CLIMB t=%.1f height=%.0f speed=%.0f nose_y=%.2f" % [_dt2, u.global_position.y, float(u.jet_speed), (-u.global_basis.z).y])
		"guns":
			# --ditch-test=guns --vehicle=X --test-slot=N (2.1.1): fire one weapon of any vehicle at a marked point and print
			# how far from it every round lands (ROCKET lines). Ground: from open ground at a point 200 m away with a clear
			# line. Jets: a shallow dive at a point on the ground (bombs: level flight, measured against where the HUD's
			# BOMBS LAND HERE ring said). Gunship: at the middle of its circle.
			var slot_n := int(Settings.arg("test-slot", "0"))
			var jet: bool = u.is_vehicle and str(u.data["kind"]) == "jet" and not u.data.get("orbit", false)
			var wkind := str(u.weapons[clampi(slot_n, 0, u.weapons.size() - 1)]["w"].get("kind", ""))
			if _dstep == 1:
				_dstep = 2
				u.spawn_safe = 0.0
				if jet:
					var jp := Vector3(0, terrain.height_at(0, 600) + 380.0, 600)
					u.global_transform = Transform3D(Basis.looking_at(Vector3(0, 0, -1), Vector3.UP), jp)
					u.jet_speed = float(u.data["cruise"])
					u.jet_set = u.jet_speed
					var tg := Vector3(0, 0, -500)
					tg.y = terrain.height_at(tg.x, tg.z)
					rocket_aim = tg
				elif u.data.get("orbit", false):
					var oc: Vector3 = u.orbit_center
					rocket_aim = Vector3(oc.x, terrain.height_at(oc.x, oc.z), oc.z)
				elif not u.air:
					# open ground: somewhere with a clear line over the terrain to a point 200 m away
					var found := false
					for gx in range(-400, 401, 100):
						for gz in range(-400, 401, 100):
							for k in 8:
								if found:
									break
								var d := Vector3(cos(k * TAU / 8.0), 0, sin(k * TAU / 8.0))
								var p0 := Vector3(gx, terrain.height_at(gx, gz), gz)
								var p1 := p0 + d * 200.0
								p1.y = terrain.height_at(p1.x, p1.z)
								if p0.y < terrain.water_level + 1.0 or p1.y < terrain.water_level + 1.0:
									continue
								var clear := true
								for t in range(10, 200, 10):
									var q := p0 + d * float(t)
									if terrain.height_at(q.x, q.z) > lerpf(p0.y + 1.2, p1.y + 1.5, t / 200.0) - 1.5:      # (clear even for a low machine gun)
										clear = false
										break
								for off in [Vector3.ZERO, Vector3(0, 1.0, 0), d.cross(Vector3.UP) * 1.2, d.cross(Vector3.UP) * -1.2]:
									if clear:          # (no tree or building in the way: a straight gun hits it every time)
										var rq := PhysicsRayQueryParameters3D.create(p0 + Vector3(0, 1.8, 0) + off, p1 + Vector3(0, 1.5, 0) + off, 1 | 8)
										clear = get_world_3d().direct_space_state.intersect_ray(rq).is_empty()
								if clear:
									found = true
									u.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP), p0 + Vector3(0, 0.8, 0))
									u.linear_velocity = Vector3.ZERO
									rocket_aim = p1 + Vector3(0, 1.5, 0)
					print("GUNS %s slot %d (%s): open ground found=%s" % [str(u.kind), slot_n, wkind, str(found)])
				else:
					var hp0: Vector3 = u.global_position
					hp0.y = terrain.height_at(hp0.x, hp0.z) + 60.0
					u.global_position = hp0
					var hf: Vector3 = -u.global_basis.z
					hf.y = 0.0
					var ht: Vector3 = hp0 + hf.normalized().rotated(Vector3.UP, deg_to_rad(8.0)) * 350.0
					ht.y = terrain.height_at(ht.x, ht.z)
					rocket_aim = ht
			_my_ctl["slot"] = slot_n
			my_slot = slot_n
			if rocket_aim == null:
				return
			var fire := false
			if jet:
				_my_ctl["move"] = Vector2.ZERO
				if wkind == "bomb":
					# level flight; release 3 s in, and compare with where the ring said they'd land at that moment
					_my_ctl["aim"] = u.global_position + Vector3(0, 0, -600)
					fire = _dt2 > 5.0 and _dt2 < 5.15
					if fire:
						var bp: Vector3 = u.global_position
						var bv: Vector3 = u.linear_velocity + Vector3(0, -2.0, 0)
						for i in range(400):
							bv.y -= 9.8 * 0.05
							bv -= bv * float(u.weapons[slot_n]["w"].get("drag", 0.0)) * 0.05
							bp += bv * 0.05
							if bp.y <= terrain.height_at(bp.x, bp.z):
								break
						rocket_aim = bp
				else:
					_my_ctl["aim"] = rocket_aim
					var ff := float(Settings.arg("fire-from", "650"))          # --fire-from=M: open fire this far from the point
					fire = u.global_position.distance_to(rocket_aim) < ff and u.global_position.distance_to(rocket_aim) > ff - 200.0
					if fire and Engine.get_physics_frames() % 20 == 0:
						print("STRAFE dist=%.0f height=%.0f nose_off=%.1f deg pull=%s" % [u.global_position.distance_to(rocket_aim), u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z),
							rad_to_deg((-u.global_basis.z).angle_to((rocket_aim - u.global_position).normalized())), str(u.auto_pull)])
			else:
				_my_ctl["aim"] = rocket_aim
				_my_ctl["move"] = Vector2.ZERO
				if u.air and not u.data.get("orbit", false):
					_my_ctl["up"] = 1.0 if u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z) < 55.0 else 0.0
				fire = _dt2 > 9.0 and _dt2 < (9.25 if wkind in ["atgm", "ir_missile"] else 9.8)
			_my_ctl["fire"] = fire
		"rockets":
			# --ditch-test=rockets --vehicle=attack_heli: 60 m up, sliding sideways at 15 m/s, the crosshair on the ground
			# 350 m ahead and 8 degrees off the nose: the rockets must land by the crosshair
			if _dstep == 1:
				_dstep = 2
				var gp: Vector3 = u.global_position
				if u.air:
					gp.y = terrain.height_at(gp.x, gp.z) + 60.0
					u.global_position = gp
				u.spawn_safe = 0.0
				u.owner_peer = 7          # (the aid is for people: the host's own number is 1 here anyway)
				u.owner_peer = me
			var f3: Vector3 = -u.global_basis.z
			f3.y = 0.0
			f3 = f3.normalized()
			if _dstep == 2 and _dt2 > 6.0:
				_dstep = 3
				var tgt: Vector3 = u.global_position + f3.rotated(Vector3.UP, deg_to_rad(8.0)) * (350.0 if u.air else 160.0)
				tgt.y = terrain.height_at(tgt.x, tgt.z) + (0.0 if u.air else 1.5)
				rocket_aim = tgt
				for wi in u.weapons.size():
					print("WEAPON %d %s fixed=%s turret=%s gun=%s" % [wi, str(u.weapons[wi]["id"]), str(u.weapons[wi].get("fixed", false)), str(u.turret != null), str(u.gun != null)])
			_my_ctl["move"] = Vector2(1, 0) if _dt2 > 4.0 and u.air else Vector2.ZERO          # (a ground vehicle stands still)
			_my_ctl["up"] = 1.0 if u.air and u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z) < 55.0 else 0.0
			if rocket_aim != null:
				_my_ctl["aim"] = rocket_aim
				var rs := int(Settings.arg("test-slot", "1"))          # --test-slot=N: which weapon to fire (default the rockets)
				_my_ctl["slot"] = rs
				my_slot = rs
				_my_ctl["fire"] = _dt2 > (8.0 if u.air else 10.0) and _dt2 < (8.6 if u.air else 10.6)
			else:
				_my_ctl["aim"] = u.global_position + f3 * 350.0
		"glide":
			# --ditch-test=glide: a person's jet 220 m up, nose 30 degrees down, the mouse held on the ground
			# ahead the whole time (a kid on a trackpad): the auto pull-up should save it
			if _dstep == 1:
				_dstep = 2
				var gp: Vector3 = u.global_position
				gp.y = terrain.height_at(gp.x, gp.z) + 220.0
				var d := Vector3(0, -0.5, -0.87).normalized()
				u.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP), gp)
				u.jet_speed = float(u.data["cruise"])
				u.jet_set = u.jet_speed
				u.spawn_safe = 0.0
			var f: Vector3 = -u.global_basis.z
			f.y = 0.0
			_my_ctl["aim"] = u.global_position + f.normalized() * 300.0 + Vector3(0, -260.0, 0)
			if absf(u.global_position.x) > 900.0 or absf(u.global_position.z) > 900.0:
				_glide_home = u.global_position.direction_to(Vector3(200.0 * sin(_dt2), u.global_position.y, 200.0 * cos(_dt2)))
			if _glide_home != Vector3.ZERO:
				_my_ctl["aim"] = u.global_position + _glide_home * 300.0 + Vector3(0, -260.0, 0)
			if Settings.has_arg("by-view"):          # as a person does it: the mouse pulls the VIEW down all the time
				cam_rig.pitch -= get_physics_process_delta_time() * 0.6
				if _glide_home != Vector3.ZERO:
					cam_rig.yaw = atan2(-_glide_home.x, -_glide_home.z)
				_my_ctl["aim"] = cam_rig.aim
			if _dt2 > 6.0:          # how low over the ground, and over whatever stands on it (houses, towers)
				var gpos: Vector3 = u.global_position
				var gnd: float = maxf(terrain.height_at(gpos.x, gpos.z), terrain.water_level)
				var gq := PhysicsRayQueryParameters3D.create(gpos, Vector3(gpos.x, gnd - 1.0, gpos.z), 1)
				var gh := get_world_3d().direct_space_state.intersect_ray(gq)
				var over: float = gpos.y - (float((gh["position"] as Vector3).y) if not gh.is_empty() else gnd)
				_glide_n += 1
				_glide_sum += gpos.y - gnd
				_glide_min = minf(_glide_min, over)
			_dt_print -= get_physics_process_delta_time()
			if _dt_print <= 0.0 and _dt2 > 55.0 and _dstep == 2:
				_dstep = 3
				print("GLIDE RESULT %s average height %.0f m, lowest over anything %.0f m, hp %d of %d" % [str(u.kind), _glide_sum / maxi(1, _glide_n), _glide_min, int(u.hp), int(u.max_hp)])
			if _dt_print <= 0.0 and _dt2 < 14.0:
				_dt_print = 1.0
				print("GLIDE view=%.2f low=%s " % [cam_rig.pitch, str(cam_rig.jet_low)] + "t=%.1f alive=%s hp=%d height=%.1f speed=%.0f nose_y=%.2f clear=%.0f pull=%s" % [_dt2, str(u.alive), int(u.hp),
					u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z), float(u.jet_speed), (-u.global_basis.z).y, float(u.ground_clear), str(u.auto_pull)])
		"turn":
			# --ditch-test=turn --vehicle=fighter|attack_jet: how fast does a person's jet answer? 900 m up, at its slowest, its
			# cruising and nearly its top speed: the view goes 40 degrees down, then 90 degrees to the side; TURN = how long
			# until the nose is there
			var spd: float = [float(u.data["min_speed"]), float(u.data["cruise"]), float(u.data["max_speed"]) * 0.9][mini(_turn_case / 2, 2)]
			var side := _turn_case % 2 == 1
			if _turn_case < 6:
				if _turn_t < 0.0:
					_turn_t = 0.0
					u.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, terrain.height_at(0, 0) + 900.0, 0))
					u.angular_velocity = Vector3.ZERO
					u.jet_speed = spd
					u.jet_set = spd
					u.spawn_safe = 0.0
				_turn_t += get_physics_process_delta_time()
				var td := Vector3(1, 0, 0) if side else Vector3(0, -sin(deg_to_rad(40.0)), -cos(deg_to_rad(40.0)))
				_my_ctl["aim"] = u.global_position + td * 1500.0
				if (-u.global_basis.z).angle_to(td) < deg_to_rad(3.0) or _turn_t > 12.0:
					print("TURN %s at %d m/s: %s in %.2f s" % [str(u.kind), int(spd), "90 degrees to the side" if side else "40 degrees down", _turn_t])
					_turn_case += 1
					_turn_t = -1.0
			elif _turn_case < 9:
				# the real arrow keys: the nose must swing, and the throttle must stay where it is
				var key: Key = [KEY_DOWN, KEY_UP, KEY_RIGHT][_turn_case - 6]
				if _turn_t < 0.0:
					_turn_t = 0.0
					u.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, terrain.height_at(0, 0) + 1100.0, 0))
					u.angular_velocity = Vector3.ZERO
					u.jet_speed = float(u.data["cruise"])
					u.jet_set = u.jet_speed
					cam_rig.yaw = 0.0
					cam_rig.pitch = 0.0
					_turn_press(key, true)
				_turn_t += get_physics_process_delta_time()
				var ny := rad_to_deg(asin(clampf((-u.global_basis.z).y, -1.0, 1.0)))
				if key == KEY_RIGHT:
					ny = absf(rad_to_deg(wrapf(atan2(-(-u.global_basis.z).x, -(-u.global_basis.z).z), -PI, PI)))
				if absf(ny) > (90.0 if key == KEY_RIGHT else 40.0) and not u.has_meta("turn40"):
					u.set_meta("turn40", _turn_t)
				if _turn_t > 2.5:
					_turn_press(key, false)
					print("TURN %s, the %s arrow: %d degrees in %.2f s, %d degrees after 2.5 s, throttle %d (it was %d)" % [str(u.kind), OS.get_keycode_string(key),
						90 if key == KEY_RIGHT else 40, float(u.get_meta("turn40", 99.0)), int(ny), int(u.jet_set), int(float(u.data["cruise"]))])
					u.remove_meta("turn40")
					_turn_case += 1
					_turn_t = -1.0
		"ram":
			if _dstep == 1 and _dt2 > 2.5:
				_dstep = 2
				u.linear_velocity = fwd * 14.0
			if _dstep == 2:
				_my_ctl["move"] = Vector2(0, 1)
				_my_ctl["aim"] = u.global_position + fwd * 300.0 + Vector3(0, 2, 0)
			if _dstep == 2 and _dt2 > 5.0:
				_dstep = 3
				_ditch_report(u)
		"stand":
			# B once and wait: it must cancel by itself; then B, B: it must blow up (at full health: 2.1.8)
			_my_ctl["boom"] = (_dt2 > 3.0 and _dt2 < 3.1) or (_dt2 > 13.0 and _dt2 < 13.1) or (_dt2 > 14.0 and _dt2 < 14.1)
			if _dstep == 1 and _dt2 > 3.5:
				print("DITCH stand: B once, armed=%.1f alive=%s hp=%d" % [float(u.armed), str(u.alive), int(u.hp)])
				_dstep = 2
			if _dstep == 2 and _dt2 > 12.5:
				print("DITCH stand: waited, armed=%.1f alive=%s" % [float(u.armed), str(u.alive)])
				_dstep = 3
			if _dstep == 3 and _dt2 > 15.0:
				_dstep = 4
				_ditch_report(u)
		"attack":
			# --ditch-test=attack --vehicle=fighter|attack_jet [--miss=M]: an enemy tank 900 m ahead of a jet 220 m up; B twice
			# (off and on again), then B once and fly at it, or M metres to its side: both must go
			if _dstep == 1:
				_dstep = 2
				u.spawn_safe = 0.0
				u.global_transform = Transform3D(Basis.looking_at(Vector3(0, 0, -1), Vector3.UP), Vector3(0, terrain.height_at(0, 450) + 220.0, 450))
				u.jet_speed = float(u.data["cruise"])
				u.jet_set = u.jet_speed
				if goat_war and Settings.has_arg("at"):          # --at=statue|barn
					var sec: Dictionary = goat_war.sectors[goat_war.current]
					var gp: Vector3 = goat_war.statue_point() if Settings.arg("at") == "statue" else (sec["barn"] as Node3D).global_position + Vector3(0, 3, 0)
					var from := gp + Vector3(0, 380.0, 700.0 if gp.z < 0.0 else -700.0)
					u.global_transform = Transform3D(Basis.looking_at((gp - from) * Vector3(1, 0, 1), Vector3.UP), from)
					rocket_aim = gp
				var e := spawn_unit(0, "mbt", "assault", {}, 0, "TestTank", -1, 0.5)
				e.global_position = Vector3(0, terrain.height_at(0, -450) + 0.8, -450)
				e.spawn_safe = 0.0
				e.bot = null
				_dtest_units.append(e)
			var tk = _dtest_units[0]
			if is_instance_valid(tk) and u.alive:
				_my_ctl["aim"] = tk.global_position + Vector3(float(Settings.arg("miss", "0")), 1.5, 0)
			if rocket_aim != null:
				_my_ctl["aim"] = rocket_aim
			if Settings.has_arg("by-view") and u.alive:          # as a person flies it: the view points at the target, the jet follows
				var vd: Vector3 = ((_my_ctl["aim"] as Vector3) - cam_rig.cam.global_position).normalized()
				cam_rig.yaw = atan2(-vd.x, -vd.z)
				cam_rig.pitch = asin(clampf(vd.y, -1.0, 1.0))
				_my_ctl["aim"] = cam_rig.aim
			_my_ctl["boom"] = (_dt2 > 2.2 and _dt2 < 2.3) or (_dt2 > 2.6 and _dt2 < 2.7) or (_dt2 > 3.2 and _dt2 < 3.3)
			_dt_print -= get_physics_process_delta_time()
			if _dt_print <= 0.0 and _dstep == 2:
				_dt_print = 0.5
				print("ATTACK t=%.1f armed=%.0f auto=%s height=%.0f to_tank=%.0f me=%s tank=%s" % [_dt2, float(u.armed), str(u.auto_pull), u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z),
					u.global_position.distance_to(tk.global_position) if is_instance_valid(tk) else -1.0, str(u.alive), str(is_instance_valid(tk) and tk.alive)])
				if not u.alive:
					_dstep = 3
					print("ATTACK RESULT me_alive=%s tank_alive=%s lives=%s" % [str(u.alive), str(is_instance_valid(tk) and tk.alive), str(tickets)])
					if goat_war and rocket_aim != null:
						var sc: Dictionary = goat_war.sectors[goat_war.current]
						print("ATTACK RESULT %s: statue %d of %d, barn %d of %d" % [Settings.arg("at"), int(sc["hp"]), int(sc["max"]), int(sc["barn_hp"]), int(sc["barn_max"])])
		"satchel":
			var t = _dtest_units[0] if not _dtest_units.is_empty() else null
			if t == null or not is_instance_valid(t):
				return
			my_slot = 3
			_my_ctl["slot"] = 3
			_my_ctl["aim"] = t.global_position + Vector3(0, 1.4, 0)
			_my_ctl["fire"] = (_dt2 > 2.5 and _dt2 < 2.6) or (_dt2 > 8.0 and _dt2 < 8.1)
			_my_ctl["boom"] = (_dt2 > 6.0 and _dt2 < 6.1) or (_dt2 > 10.0 and _dt2 < 10.1)
			if _dstep == 1 and _dt2 > 4.5:
				_dstep = 2
				print("DITCH satchel out=%s at %s tank=%s" % [str(has_satchel(u.uid)), str(satchel_pos(u.uid).snapped(Vector3(0.1, 0.1, 0.1))), str(t.global_position.snapped(Vector3(0.1, 0.1, 0.1)))])
				u.global_position = u.global_position - fwd * 6.0     # step back to a safe distance
			if _dstep == 2 and _dt2 > 7.0:
				_dstep = 3
				_ditch_report(u)
				u.global_position = t.global_position - fwd * 9.0     # close again for the second throw
			if _dstep == 3 and _dt2 > 9.5:
				_dstep = 4
				print("DITCH satchel 2 out=%s dist=%.1f" % [str(has_satchel(u.uid)), u.global_position.distance_to(satchel_pos(u.uid)) if has_satchel(u.uid) else -1.0])
				u.global_position = satchel_pos(u.uid) - fwd * 3.0 if has_satchel(u.uid) else u.global_position     # too close
			if _dstep == 4 and _dt2 > 11.0:
				_dstep = 5
				_ditch_report(u)


func _ditch_report(u: Node) -> void:
	var a := []
	for e in _dtest_units:
		if is_instance_valid(e):
			a.append("%s hp=%d/%d alive=%s" % [str(e.kind) if e.is_vehicle else "soldier", int(e.hp), int(e.max_hp), str(e.alive)])
	print("DITCH report: me %s hp=%d/%d alive=%s | %s | tickets=%d:%d" % [u.kind if u.is_vehicle else u.cls, int(u.hp), int(u.max_hp), str(u.alive), ", ".join(a), int(tickets[0]), int(tickets[1])])


## --drive-test: drive this computer's unit by script (forward, right turn, left turn, reverse) and print how it moves.
var _dt_t := 0.0
var _dt_print := 0.0


func _drive_test() -> void:
	var u := my_unit()
	if u == null:
		return
	# --place=river|dune|x,z puts the unit there first (to test getting stuck)
	if Settings.has_arg("place") and not u.has_meta("placed"):
		u.set_meta("placed", true)
		var where := Settings.arg("place")
		var p := Vector3.ZERO
		if where == "river":
			var z := 60.0
			p = Vector3(terrain.river_x(z) - 30.0, 0, z)
		elif where == "dune":
			p = Vector3(-300.0, 0, 150.0)
		elif where == "lake" and not terrain._lakes.is_empty():
			# on the lake shore, facing the middle of the lake (--place=lake: the snorkel test)
			var lc: Vector2 = terrain._lakes[0][0]
			var away := (Vector2(0, 0) - lc).normalized()
			var sp := lc + away * (float(terrain._lakes[0][1]) + 45.0)
			p = Vector3(sp.x, 0, sp.y)
			p.y = terrain.height_at(p.x, p.z) + 1.0
			u.global_transform = Transform3D(Basis.looking_at(Vector3(-away.x, 0, -away.y), Vector3.UP), p)
			u.linear_velocity = Vector3.ZERO
			print("PLACED by the lake at %s" % str(p.snapped(Vector3.ONE)))
			return
		else:
			var xz := where.split(",")
			p = Vector3(float(xz[0]), 0, float(xz[1]))
		p.y = terrain.height_at(p.x, p.z) + 1.0
		u.global_transform = Transform3D(Basis(Vector3.UP, -PI / 2.0), p)
		u.linear_velocity = Vector3.ZERO
		print("PLACED at %s water=%.1f depth_at_river=%.1f" % [str(p.snapped(Vector3.ONE)), terrain.water_level, terrain.water_depth(terrain.river_x(60.0), 60.0)])
	var dt := get_physics_process_delta_time()
	_dt_t += dt
	var t := _dt_t
	var mv := Vector2.ZERO
	var up := 0.0
	var phase := ""
	if t < 8.0:
		mv = Vector2(0, 1); phase = "forward"
	elif t < 12.0:
		mv = Vector2(1, 1); phase = "fwd+right"
	elif t < 16.0:
		mv = Vector2(-1, 1); phase = "fwd+left"
	elif t < 20.0:
		mv = Vector2(0, -1); phase = "reverse"
	else:
		mv = Vector2(0, 0); phase = "stop"
	if u.is_vehicle and str(u.data["kind"]) == "heli":
		up = 1.0 if t < 4.0 else 0.0
	var fwd: Vector3 = -u.global_basis.z
	_my_ctl["move"] = mv
	_my_ctl["up"] = up
	# aim far ahead along the body's heading plus the steering, like a player looking where they go
	var yaw := atan2(-fwd.x, -fwd.z) - mv.x * 0.6
	_my_ctl["aim"] = u.global_position + Vector3(-sin(yaw), 0.05, -cos(yaw)) * 600.0
	_dt_print -= dt
	if _dt_print <= 0.0:
		_dt_print = 1.0
		var e: Vector3 = u.global_rotation_degrees
		print("DRIVE depth=%.1f hp=%d flood=%.1f " % [terrain.water_level - terrain.height_at(u.global_position.x, u.global_position.z), int(u.hp), float(u._flood_t) if u.get("_flood_t") != null else 0.0] + "t=%.0f %-9s v=%5.1f m/s (%3d km/h) yaw=%6.1f pitch=%5.1f roll=%5.1f y=%.1f grounded=%s" % [t, phase, u.linear_velocity.length(), int(u.linear_velocity.length() * 3.6), e.y, e.x, e.z, u.global_position.y, str(u.get("grounded"))])


func _apply_ctl(u: Node, c: Dictionary) -> void:
	for k in c:
		u.ctl[k] = c[k]
	if u.is_vehicle and str(u.data["kind"]) == "heli":
		u.ctl["up"] = c.get("up", 0.0)
	elif not u.is_vehicle:
		u.ctl["up"] = 0.0


func _unhandled_input(e: InputEvent) -> void:
	if not hud.playing_input():
		return
	var u := my_unit()
	if u == null:
		return
	var n: int = u.weapons.size()
	if e.is_action_pressed("weapon_next"):
		my_slot = (my_slot + 1) % n
	elif e.is_action_pressed("weapon_prev"):
		my_slot = (my_slot - 1 + n) % n
	elif e.is_action_pressed("weapon1"):
		my_slot = 0
	elif e.is_action_pressed("weapon2") and n > 1:
		my_slot = 1
	elif e.is_action_pressed("weapon3") and n > 2:
		my_slot = 2
	elif e.is_action_pressed("weapon4") and n > 3:
		my_slot = 3
	elif e.is_action_pressed("reload"):
		if host:
			Arms.start_reload(u.weapons[clampi(my_slot, 0, n - 1)])
		else:
			_rpc_reload.rpc_id(1)
	elif e.is_action_pressed("use"):
		if host:
			use_pressed(me)
		else:
			_rpc_use.rpc_id(1)
	elif e.is_action_pressed("unstuck"):
		if host:
			unstick(me)
		else:
			_rpc_unstick.rpc_id(1)
	elif e.is_action_pressed("airdrop"):
		if host:
			var why: String = resupply.request_drop(me)
			if why != "":
				hud.message(why, 2.5)
		else:
			_rpc_airdrop.rpc_id(1)
	my_slot = clampi(my_slot, 0, n - 1)


# ---------------------------------------------------------------- flags and tickets
func _update_flags(dt: float) -> void:
	if force:
		_check_end()       # no flags: only losses count
		return
	var held := [0, 0]
	for i in range(terrain.flags.size()):
		var fp: Vector3 = terrain.flags[i]
		var counts := [0, 0]
		for u in units_near(fp, GD.FLAG_RADIUS):
			if u.alive and not u.air and not (u.is_vehicle and u.empty) and absf(u.global_position.y - fp.y) < 15.0:
				counts[int(u.team)] += 1
		var diff: int = counts[1] - counts[0]
		if diff != 0 and state == "playing":
			flag_prog[i] = clampf(float(flag_prog[i]) + signf(diff) * 0.07 * mini(absi(diff), 4) * dt, -1.0, 1.0)
		var o := int(flag_owner[i])
		var no := o
		if float(flag_prog[i]) >= 1.0:
			no = 1
		elif float(flag_prog[i]) <= -1.0:
			no = 0
		elif (o == 1 and float(flag_prog[i]) < 0.0) or (o == 0 and float(flag_prog[i]) > 0.0):
			no = -1
		if no != o:
			flag_owner[i] = no
			_flag_changed(i, o, no)
		if int(flag_owner[i]) >= 0:
			held[int(flag_owner[i])] += 1
		_draw_flag(i)
	if state == "playing":
		for t in range(2):
			var lead: int = held[1 - t] - held[t]
			if lead > 0:
				tickets[t] = maxf(0.0, float(tickets[t]) - lead * 0.3 * dt)
		_check_end()


var _props_script = null
var _flag_drawn := {}


func _draw_flag(i: int) -> void:
	if force:
		return
	if _props_script == null:
		var ps = load(PROPS_PATH) if ResourceLoader.exists(PROPS_PATH) else null
		_props_script = ps if ps and ps.can_instantiate() and ps.has_method("set_flag") else false
	if not _props_script:
		return
	var p := float(flag_prog[i])
	var t := int(flag_owner[i])
	if t < 0:
		t = 1 if p > 0.0 else (0 if p < 0.0 else -1)
	var key := Vector2(t, snappedf(absf(p), 0.02))
	if _flag_drawn.get(i) == key:
		return
	_flag_drawn[i] = key
	_props_script.set_flag(flag_nodes[i], t, clampf(absf(p), 0.05, 1.0))


func _flag_changed(i: int, old: int, now: int) -> void:
	var letter := "ABCDE"[i]
	var text := ""
	if now >= 0:
		text = "%s CAPTURED FLAG %s" % [team_names[now], letter]
		var fp: Vector3 = terrain.flags[i]
		for u in units_near(fp, GD.FLAG_RADIUS + 5.0):
			if u.alive and int(u.team) == now:
				_reward(u, "capture")
	else:
		text = "FLAG %s LOST BY %s" % [letter, team_names[old]]
	_event_flag(i, old, now, text)
	if online:
		for pid in _peers_ready():
			_rpc_flag.rpc_id(pid, i, old, now, text)


func _event_flag(i: int, old: int, now: int, text: String) -> void:
	hud.message(text, 3.0)
	radio.on_flag(i, old, now)
	var mt := my_team()
	if now >= 0 and now == mt:
		if Sfx.has_method("music_sting"):
			Sfx.music_sting("capture")      # in the music's key (the old jingle clashed with it)
		else:
			Sfx.play2d("capture")
	elif old >= 0 and old == mt:
		Sfx.play2d("flag_lost")


func _check_end() -> void:
	if state != "playing":
		return
	if practice:
		tickets = [9999.0, 9999.0]          # flight school never ends: leave with Esc
		_practice_targets()
		return
	var w := -1
	if monster_stage >= 0:
		# Blue wins when every monster is down (after a moment to watch it fall); loses on tickets or time
		if monsters_alive() == 0 and not monsters.is_empty():
			_monsters_dead_t += 0.25
			if _monsters_dead_t >= 4.0:
				w = 1
		elif tickets[1] <= 0.0 or clock >= time_limit:
			w = 0
	elif goat_war:
		# Goat War: win by liberating every sector (the HQ last); lose on lives or time
		if goat_war.won:
			_monsters_dead_t += 0.25          # a few seconds of fireworks before the end screen
			if _monsters_dead_t >= 6.0:
				w = 1
		elif (tickets[1] <= 0.0 or clock >= time_limit) and not goat_war.no_defeat():
			w = 0
	elif assault:
		if tickets[0] <= 0.0 and garrison_start > 0:
			w = 1
		elif tickets[1] <= 0.0 or clock >= time_limit:
			w = 0
	elif tickets[0] <= 0.0:
		w = 1
	elif tickets[1] <= 0.0:
		w = 0
	elif clock >= time_limit:
		w = 0 if tickets[0] > tickets[1] else 1
	if Settings.has_arg("end-after") and clock >= float(Settings.arg("end-after")):
		w = 0 if tickets[0] > tickets[1] else 1
	if w >= 0:
		_end(w)


func _end(w: int) -> void:
	state = "ended"
	winner = w
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u):
			u.ctl["fire"] = false
	_finish_locally(w)
	if online:
		for pid in _peers_ready():
			_rpc_end.rpc_id(pid, w)
		Net.patience_all(true)          # the next battle loads soon: nobody is dropped for being quiet meanwhile


var _banked := false


## Keep the coins and stats from a battle that didn't reach its end (you left, the host left, the
## window closed). No win or lose bonus. The end screen banks everything itself (_finish_locally).
func _bank_coins() -> void:
	if _banked:
		return
	_banked = true
	var mine := _my_stats()
	if coins_earned <= 0 and mine == Vector2i.ZERO:
		return
	Profile.add_coins(mini(coins_earned, COINS_CAP))
	Profile.data["kills"] = int(Profile.data.get("kills", 0)) + int(mine.x)
	Profile.data["deaths"] = int(Profile.data.get("deaths", 0)) + int(mine.y)
	Profile.save()
	if coins_earned > 0:
		Net.last_status = "You kept the %d coins you earned in that battle." % coins_earned


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if ResourceLoader.exists(LOOK_PATH):
		load(LOOK_PATH).sky_override = {}
	if Sfx.has_method("radio_stop"):
		Sfx.radio_stop()
	_bank_coins()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_bank_coins()


## This computer's player's kills and deaths this battle.
func _my_stats() -> Vector2i:
	if host:
		var p: Dictionary = players.get(me, {})
		return Vector2i(int(p.get("kills", 0)), int(p.get("deaths", 0)))
	for e in hud._roster_pl:
		if int(e[5]) == me:
			return Vector2i(int(e[2]), int(e[3]))
	return Vector2i.ZERO


## Coins for this computer's player, the campaign step, and the end screen.
func _finish_locally(w: int) -> void:
	if _banked:
		return
	_banked = true
	var mt := my_team()
	var won := mt == w
	if mt >= 0:
		coins_earned += GD.REWARDS["win"] if won else GD.REWARDS["lose"]
	if won and goat_level >= 0 and goat_level == Profile.goat_stage():
		coins_earned += int(GD.goat_level(goat_level).get("reward", 0))     # a level's prize: the first time only
	if won and monster_stage >= 0 and monster_stage == Profile.monster_stage():
		coins_earned += int(GD.monster_stage(monster_stage)["reward"])     # a stage's prize: the first time only
	Profile.add_coins(mini(coins_earned, COINS_CAP))
	Profile.data["battles"] = int(Profile.data.get("battles", 0)) + 1
	var mine := _my_stats()
	Profile.data["kills"] = int(Profile.data.get("kills", 0)) + int(mine.x)
	Profile.data["deaths"] = int(Profile.data.get("deaths", 0)) + int(mine.y)
	if won:
		Profile.data["wins"] = int(Profile.data.get("wins", 0)) + 1
		if campaign >= 0:
			Profile.beat_faction(campaign)
		if monster_stage >= 0:
			Profile.beat_monster(monster_stage)
		if goat_level >= 0:
			Profile.beat_goat(goat_level)
	Profile.save()
	if Sfx.has_method("music_sting"):
		Sfx.music_sting("victory" if won else "defeat")
	else:
		Sfx.play2d("victory" if won else "defeat")
	hud.show_end(w, won, coins_earned)


# ---------------------------------------------------------------- damage
## A round hit a unit (host). Works out armour and penetration. Returns "pen", "nopen" or "ricochet".
func hit_unit(u: Node, s: Dictionary, pos: Vector3, normal: Vector3, dir: Vector3, shape: int, kinetic: bool) -> String:
	u.set_meta("last_shot", [s.get("from", pos), pos, str(s["wid"]), clock])     # the killcam replays it
	if u.get("is_monster") == true:
		var res: String = u.hit_by(s, shape)
		if int(s["owner"]) == my_uid():
			if res == "weak":
				hud.weak_hit()
			elif res == "nopen":
				hud.tip("rockhide", "BULLETS BOUNCE OFF %s! Use tank shells, rockets, missiles or bombs." % str(u.pname).to_upper(), 4.5, 30.0)
		elif res == "weak" and online and int(s["owner"]) != 0:
			var au = units.get(int(s["owner"]))
			if au and is_instance_valid(au) and int(au.owner_peer) > 1:
				_rpc_weak.rpc_id(int(au.owner_peer))
		return "nopen" if res == "nopen" else "pen"
	var w: Dictionary = s["w"]
	var kind := str(w.get("kind", "bullet"))
	var dmg := float(w.get("dmg", 30.0)) * float(s["dmg_mul"])
	if not u.is_vehicle:
		var c: Dictionary = GD.CLASSES[u.cls]
		var local_y: float = pos.y - u.global_position.y
		var mult := 1.0
		if kind == "bullet":
			mult = 1.0 - float(c["armor"])
			if local_y > 1.45:
				mult *= 1.8 if float(c["armor"]) < 0.4 else 1.3
		u.take_damage(dmg * mult, int(s["owner"]), str(s["wid"]), "hit")
		return "pen"
	var on_turret: bool = u.is_turret_shape(shape)
	var b: Basis = u.turret_basis() if on_turret else u.global_basis
	var ln: Vector3 = (b.inverse() * normal).normalized()
	var arr: Array = u.data.get("turret_armor", u.data["armor"]) if on_turret else u.data["armor"]
	var face := 1
	if ln.y > 0.75:
		face = 3
	elif ln.y < -0.75:
		face = 2
	elif absf(ln.z) >= absf(ln.x):
		face = 0 if ln.z < 0.0 else 2
	var armor := float(arr[face]) * float(u.armor_mul())
	var cos_i := maxf(absf(dir.dot(normal)), 0.12)
	var eff := armor / cos_i
	if face == 3:
		eff = armor          # the roof is thin and flat: a hit on it is never "too slanted" (30mm from above gets in)
	var pen := float(w.get("pen", 10.0)) * _rng.randf_range(0.9, 1.1)
	if pen >= eff:
		var how := "pen"
		dmg *= FACE_MUL[face]          # through the side, back or roof does more than through the front
		if Settings.has_arg("probe-kills"):
			var hl: Array = u.get_meta("hits_log", [])
			hl.append("%s@%s" % [str(s["wid"]), ["front", "side", "back", "roof"][face]])
			u.set_meta("hits_log", hl)
		# a big round through a tank's armour can set off its ammunition: the turret flies off
		if kind == "shell" or kind == "atgm" or kind == "rocket":
			if str(u.data.get("role", "")) in ["tank", "ifv", "aa"] and pen >= 300.0 and _rng.randf() < 0.07:
				dmg = u.hp + 1.0
				how = "ammo"
		u.take_damage(dmg, int(s["owner"]), str(s["wid"]), how)
		return "pen"
	if kinetic and cos_i < 0.34:
		return "ricochet"
	var chip := 0.0
	if kind != "bullet":
		chip = dmg * 0.06
	if chip > 0.0:
		u.take_damage(chip, int(s["owner"]), str(s["wid"]), "nopen")
	if int(s["owner"]) == my_uid():
		hud.hit_marker(false)
	return "nopen"


## Splash damage around an explosion (host). Armour shrugs off most of it; friends aren't hurt.
## `heavy`: a charge right against the armour (satchel, last stand): armour stops less of it.
## `buildings`: false keeps it off the town's walls (a crashing aircraft).
const FACE_MUL := [1.0, 1.3, 1.6, 1.8]     # a round through the armour: front, side, back (and belly), roof


func blast(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String, team: int, direct: Node, heavy := false, buildings := true, full := false) -> void:
	if r <= 0.0 or dmg <= 0.0:
		return
	if cine:
		cine_event.emit("blast", pos, blast_from, units.get(owner_uid), direct)
	for u in units_near(pos, r + 6.0):
		if u == direct or not u.alive or int(u.team) == team:
			continue
		var c: Vector3 = u.global_position + Vector3(0, float(u.data.get("box_y", 0.9)) if u.is_vehicle else 0.9, 0)
		if u.get("is_monster") == true:
			c = u.center()
		var rad: float = (u.data["box"] as Vector3).length() * 0.35 if u.is_vehicle else 0.4
		var d := maxf(0.0, c.distance_to(pos) - rad)
		if d > r:
			continue
		var f := 1.0 - d / r
		if full:
			f = minf(1.0, f * 2.0)          # (people's last stands: everything in the inner half gets all of it)
		f *= f
		u.set_meta("last_shot", [blast_from if blast_from != Vector3.INF else pos, pos, wid, clock])
		var amount := dmg * f
		if u.get("is_monster") == true:
			u.blast_damage(amount, owner_uid, wid)
			continue
		if u.is_vehicle:
			var side := float(u.data["armor"][1]) * float(u.armor_mul())
			amount *= clampf(150.0 / (150.0 + side), 0.35, 1.0) if heavy else clampf(40.0 / (40.0 + side), 0.12, 1.0)
		else:
			amount *= 1.0 - float(GD.CLASSES[u.cls]["armor"]) * 0.5
		u.take_damage(amount, owner_uid, wid, "blast")
	if (assault or not _blds.is_empty()) and buildings:
		_blast_buildings(pos, r, dmg, owner_uid, wid)
	if goat_war:
		goat_war.blast(pos, r, dmg, owner_uid, wid, team)
	if breakables and buildings:
		breakables.blast(pos, r, dmg, owner_uid, wid)
	# big blasts flatten trees
	if r >= 8.0:
		for ti in terrain.trees_near(pos, r * 0.45):
			var tp: Vector3 = terrain.trees[ti]["p"]
			if terrain.knock_tree(ti, tp - pos):
				net_event("tree", [tp, tp - pos])


func on_damage(u: Node, amount: float, attacker: int, _wid: String, _how: String) -> void:
	if u == my_unit():
		heat = minf(1.6, heat + 0.35)
	if attacker == my_uid() and attacker != u.uid:
		hud.hit_marker(true)
	if u == my_unit():
		hud.damaged(amount / u.max_hp)
	if online and attacker != 0:
		var au = units.get(attacker)
		if au and is_instance_valid(au) and int(au.owner_peer) > 1:
			_rpc_hit.rpc_id(int(au.owner_peer))


## A unit died (host). Tickets, kill feed, scores, coins, respawns.
func unit_killed(u: Node, attacker: int, wid: String, how: String) -> void:
	if not u.alive:
		return
	u.set_meta("killer", attacker)
	u.set_meta("how", how)
	if Settings.has_arg("probe-kills") and u.is_vehicle and u.get("is_monster") != true and str(u.data.get("role", "")) in ["tank", "ifv", "aa"]:
		print("TANKKILL %s (%s) by %s how=%s hits=%s" % [str(u.kind), "people" if int(u.owner_peer) != 0 else ("goat" if goat_war and int(u.team) == int(goats_team) else "bot"), wid, how, str(u.get_meta("hits_log", []))])
	if cine:
		cine_event.emit("kill", u.global_position, Vector3.INF, units.get(attacker), u)
	var big: bool = u.is_vehicle and (how == "ammo" or how == "last_stand" or (_rng.randf() < 0.2 and not u.air))
	u.wreck(big)
	# a destroyed vehicle cooks off a moment later and hurts enemies right next to it (aircraft: when they hit the ground)
	if u.is_vehicle and u.get("is_monster") != true and not how in ["last_stand", "bounds", "flood"]:
		var agl: float = u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z)
		if not u.air or agl < 8.0:
			get_tree().create_timer(0.6, false).timeout.connect(_wreck_blast.bind(u, big))
	var sid := _satchel_of(int(u.uid))
	if sid != 0:
		_remove_satchel(sid, true)       # a charge whose thrower is gone can't be set off
	if state == "playing":
		tickets[int(u.team)] = maxf(0.0, float(tickets[int(u.team)]) - 1.0)
	var au = units.get(attacker)
	var killer := "" if au == null or not is_instance_valid(au) or au == u else str(au.pname)
	var kteam := -1 if au == null or not is_instance_valid(au) or au == u else int(au.team)
	if goat_war and int(u.team) == int(goats_team) and kteam >= 0 and kteam != int(goats_team) and u.get("is_monster") != true:
		goat_war.goat_beaten()
	if u.get("is_monster") == true:
		# everybody who hurt it gets coins; the one who finished it gets more
		for a_uid in u.damage_by:
			var a = units.get(int(a_uid))
			if a and is_instance_valid(a) and int(a.team) != int(u.team) and a != au:
				_reward(a, "monster_assist", 0)
		if au and is_instance_valid(au) and int(au.team) != int(u.team):
			_reward(au, "kill_monster", 1)
			if int(au.owner_peer) == me and players.has(me):
				hud.my_kill(u, how)
		hud.message("%s IS DOWN!" % str(u.pname).to_upper(), 4.0)
		if online:
			for pid in _peers_ready():
				_rpc_msg.rpc_id(pid, "%s IS DOWN!" % str(u.pname).to_upper())
	elif au and is_instance_valid(au) and au != u and int(au.team) != int(u.team):
		var kind := "kill_soldier"
		if u.is_vehicle:
			kind = "kill_air" if u.air else "kill_vehicle"
		_reward(au, kind, 1)
		if int(au.owner_peer) == me and players.has(me):
			hud.my_kill(u, how)
	_score_death(u)
	if assault and u.has_meta("bld"):
		var bid := int(u.get_meta("bld"))
		town_hold[bid] = maxi(0, int(town_hold.get(bid, 0)) - 1)
		net_event("hold", [bid, int(town_hold[bid])])
		if int(town_hold[bid]) == 0:
			_building_cleared(bid, au)
	if assault and int(u.team) == 0 and not _breakout and state == "playing" and tickets[0] <= maxf(3.0, garrison_start * 0.1) and tickets[0] > 0.0:
		_start_breakout()
	var wname := str(GD.WEAPONS.get(wid, {}).get("name", wid))
	if how == "roadkill":
		wname = "ran over"
	elif how == "crash":
		wname = "crashed"
		if Settings.has_arg("probe"):
			var gh: float = terrain.height_at(u.global_position.x, u.global_position.z)
			print("CRASH %s %s at %s agl=%.0f v=%.0f" % [u.pname, u.kind, str(u.global_position.snapped(Vector3.ONE)), u.global_position.y - gh, u.linear_velocity.length()])
	elif how == "flood":
		wname = "drowned the engine"
	elif how == "last_stand":
		wname = "LAST STAND"
	elif au == u:
		wname = "caught in their own blast"
	elif how == "bounds":
		wname = "left the battle"
	var feed := [killer, kteam, wname, str(u.pname), int(u.team), how == "ammo"]
	hud.kill_feed(feed)
	radio.on_kill(u, killer, kteam, how)
	if int(u.owner_peer) == me:
		hud.killed_by(killer if au != u else "", wname)
	if online:
		for pid in _peers_ready():
			_rpc_kill.rpc_id(pid, u.uid, big, feed)
	if how == "ammo" and attacker == my_uid():
		hud.message("AMMO RACK! TURRET OFF!", 2.0)


func _reward(u: Node, kind: String, kills: int = 0) -> void:
	var coins: int = GD.REWARDS.get(kind, 0)
	var who: Dictionary = {}
	if int(u.owner_peer) != 0 and players.has(int(u.owner_peer)):
		who = players[int(u.owner_peer)]
	else:
		for b in bots:
			if int(b["uid"]) == int(u.uid):
				who = b
				break
	if who.is_empty():
		return
	who["kills"] = int(who["kills"]) + kills
	who["score"] = int(who["score"]) + coins
	if int(u.owner_peer) == me and not who.is_empty() and players.has(me):
		coins_earned += coins
		if kills > 0:
			Sfx.play2d("kill")
	elif int(u.owner_peer) > 1 and online:
		_rpc_coins.rpc_id(int(u.owner_peer), coins, kills)


## What the killcam needs: who did it, and the shot (if a round did it in the last few seconds).
func _killcam_data(u: Node) -> Dictionary:
	var ls = u.get_meta("last_shot") if u.has_meta("last_shot") else null
	var how := str(u.get_meta("how", ""))
	var shot: bool = ls != null and clock - float(ls[3]) < 4.0 and not how in ["crash", "flood", "bounds", "fall", "roadkill", "monster", "ram", "last_stand"] \
		and not str(ls[2]) in ["satchel", "last_stand", "wreck", "ram"]
	return {"killer_uid": int(u.get_meta("killer", 0)), "has_shot": shot, "from": ls[0] if shot else Vector3.ZERO,
		"to": ls[1] if shot else u.global_position, "wid": str(ls[2]) if shot else "", "victim_pos": u.global_position + Vector3(0, 1.5, 0)}


func _score_death(u: Node) -> void:
	if int(u.owner_peer) != 0 and players.has(int(u.owner_peer)):
		var p: Dictionary = players[int(u.owner_peer)]
		p["deaths"] = int(p["deaths"]) + 1
		p["dead_t"] = 0.0
		p["died_at"] = clock
		var kc := _killcam_data(u)
		if int(u.owner_peer) == me:
			hud.on_my_death(kc)
		elif online:
			_rpc_you_died.rpc_id(int(u.owner_peer), int(kc["killer_uid"]), kc["has_shot"], kc["from"], kc["to"], str(kc["wid"]), kc["victim_pos"])
		return
	for b in bots:
		if int(b["uid"]) == int(u.uid):
			b["deaths"] = int(b["deaths"]) + 1
			b["respawn"] = goat_war.respawn_time(GD.RESPAWN_TIME) if goat_war and int(b["team"]) == int(goats_team) else GD.RESPAWN_TIME


## Engineers' repair torch: mend the nearest damaged friendly vehicle right in front.
## A soldier holds the laser designator's trigger (host): the dot goes where they aim (up to 1500 m), and our
## guided bombs (ballistics._guide_bomb) fly onto it. Friends hear about it 4 times a second (event "lase").
func lase(s: Node, dt: float) -> void:
	var eye: Vector3 = s.global_position + Vector3(0, 1.55, 0)
	var aim: Vector3 = s.ctl.get("aim", eye - s.global_basis.z * 100.0)
	var dir := (aim - eye).normalized()
	var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 1500.0, 1 | 2 | 4 | 32)
	q.exclude = [s.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var p: Vector3 = hit["position"]
	var first: bool = not lasers.has(int(s.team)) or clock - float(lasers[int(s.team)]["t"]) > 3.0
	lasers[int(s.team)] = {"pos": p, "uid": int(s.uid), "t": clock}
	_lase_net_t -= dt
	if _lase_net_t <= 0.0 or first:
		_lase_net_t = 0.25
		net_event("lase", [int(s.team), p])
	if first:
		radio_lase(s, p)


## Does this team have something up that can use a laser dot (a jet with guided bombs, or the gunship)?
var _bomber_cache := {}
func has_bomber(t: int) -> bool:
	var c = _bomber_cache.get(t)
	if c != null and clock - float(c[0]) < 2.0:
		return bool(c[1])
	var yes := false
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and u.alive and int(u.team) == t and u.is_vehicle and u.air and u.get("is_monster") != true:
			if u.data.get("orbit", false):
				yes = true
			for w in u.weapons:
				if str(w["id"]) == "lgb":
					yes = true
		if yes:
			break
	_bomber_cache[t] = [clock, yes]
	return yes


## The laser dot of a team, or Vector3.INF when nobody is lasing (it lasts 2.5 s after the trigger is let go).
func laser_spot(t: int) -> Vector3:
	var l = lasers.get(t)
	if l == null or clock - float(l["t"]) > 2.5:
		return Vector3.INF
	return l["pos"]


func radio_lase(s: Node, p: Vector3) -> void:
	if int(s.team) == my_team() and radio and radio.has_method("say_lase"):
		radio.say_lase(s, p)


func repair_from(s: Node, amount: float) -> void:
	var best = null
	var bd := 6.5
	for u in units_near(s.global_position, 9.0):
		if u.is_vehicle and u.alive and int(u.team) == int(s.team) and u.hp < u.max_hp:
			var d: float = u.global_position.distance_to(s.global_position) - (u.data["box"] as Vector3).z * 0.35
			if d < bd:
				bd = d
				best = u
	if best:
		best.hp = minf(best.max_hp, best.hp + amount)
		if fx:
			fx.impact(s.global_position + (best.global_position - s.global_position).normalized() * 1.2 + Vector3(0, 1.2, 0), Vector3.UP, "metal", 0.3)


# ---------------------------------------------------------------- getting in and out of vehicles
func use_pressed(pid: int) -> void:
	if not players.has(pid):
		return
	var p: Dictionary = players[pid]
	var u = units.get(int(p["uid"]))
	if u == null or not is_instance_valid(u) or not u.alive:
		return
	if u.is_vehicle:
		if str(u.data["kind"]) == "jet" or u.linear_velocity.length() > 6.0:
			_tell(pid, "Slow down (or land) to get out.")
			return
		if u.air:
			var gh: float = terrain.height_at(u.global_position.x, u.global_position.z)
			if u.global_position.y - gh > 4.0:
				_tell(pid, "Land first to get out.")
				return
		var side: Vector3 = u.global_basis.x * ((u.data["box"] as Vector3).x * 0.5 + 1.6)
		var out_pos: Vector3 = u.global_position + side
		out_pos.y = terrain.height_at(out_pos.x, out_pos.z) + 0.5
		u.empty = true
		u.owner_peer = 0
		u.ctl["fire"] = false
		var s := spawn_unit(int(u.team), "soldier", str(p["cls"]), {}, pid, str(p["name"]), -1, 0.5)
		s.global_position = out_pos
		p["uid"] = s.uid
		if pid != me and online:
			_rpc_deployed.rpc_id(pid, s.uid)
		return
	# on foot: climb into the nearest empty friendly vehicle
	var best = null
	var bd := 1e9
	for v in units_near(u.global_position, 14.0):
		if v.is_vehicle and v.alive and v.empty and int(v.team) == int(u.team):
			var d: float = v.global_position.distance_to(u.global_position) - (v.data["box"] as Vector3).z * 0.5
			if d < 3.5 and d < bd:
				bd = d
				best = v
	if best:
		best.empty = false
		best.owner_peer = pid
		best.cls = u.cls
		best.pname = str(p["name"])
		best.abandoned_t = 0.0
		p["uid"] = best.uid
		u.alive = false
		u.queue_free()
		if pid != me and online:
			_rpc_deployed.rpc_id(pid, best.uid)


## U: get unstuck. Puts your vehicle (or you) back on open ground nearby, upright. Once every 5 seconds.
func unstick(pid: int) -> void:
	if not players.has(pid):
		return
	var p: Dictionary = players[pid]
	var u = units.get(int(p["uid"]))
	if u == null or not is_instance_valid(u) or not u.alive:
		return
	if u.is_vehicle and str(u.data["kind"]) == "jet":
		return
	if clock - float(p.get("unstuck_t", -99.0)) < 5.0:
		_tell(pid, "Wait a moment before getting unstuck again.")
		return
	if u.is_vehicle and u.air and u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z) > 6.0:
		return
	p["unstuck_t"] = clock
	unstick_unit(u)
	_tell(pid, "Unstuck!")


## Puts a vehicle or soldier back on open ground nearby, upright (U for people; bots stuck for a long time too).
## toward: a point to prefer (bots: their goal), or ZERO.
func unstick_unit(u: Node, toward := Vector3.ZERO) -> void:
	var f: Vector3 = -u.global_basis.z
	if toward != Vector3.ZERO:
		f = toward - u.global_position
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var yaw := atan2(-f.x, -f.z)
	var best: Vector3 = u.global_position
	var best_cost := 1e9
	var offs: Array = [-f * 7.0, f * 7.0, f.cross(Vector3.UP) * 7.0, -f.cross(Vector3.UP) * 7.0, -f * 14.0, f * 14.0]
	if toward != Vector3.ZERO:
		offs = [f * 16.0, f * 24.0, f * 32.0, (f + f.cross(Vector3.UP)).normalized() * 20.0, (f - f.cross(Vector3.UP)).normalized() * 20.0]
	for off in offs:
		var q: Vector3 = u.global_position + off
		var cost: float = (1.0 - terrain.normal_at(q.x, q.z).y) * 100.0 + terrain.water_depth(q.x, q.z) * 20.0
		for o in units_near(q, 6.0):
			if o != u and o.alive:
				cost += 50.0
		if cost < best_cost:
			best_cost = cost
			best = q
	best.y = terrain.height_at(best.x, best.z) + (0.6 if u.is_vehicle else 0.3)
	if u.is_vehicle:
		u.global_transform = Transform3D(Basis(Vector3.UP, yaw), best)
		u.linear_velocity = Vector3.ZERO
		u.angular_velocity = Vector3.ZERO
	else:
		u.global_position = best
		u.velocity = Vector3.ZERO


## Who's in the garage on the end screen right now (host): the next level waits for them (at most 2 minutes).
var shoppers := {}


## FLIGHT SCHOOL (2.0.13; main menu): a battle with nobody in it but you and eight empty red target vehicles that
## come back when you destroy them. Nothing shoots, nothing ends: learn the jet and the helicopter in peace.
var practice := false
var _targets: Array = []          # uid per target spot (0 = none yet)
var _target_t := 0.0

func _practice_targets() -> void:
	_target_t -= 0.25
	if _target_t > 0.0:
		return
	_target_t = 3.0
	var kinds := ["mbt", "apc", "jeep", "ifv", "light_tank", "mbt", "apc", "jeep"]
	if _targets.is_empty():
		_targets.resize(kinds.size())
		_targets.fill(0)
	for i in kinds.size():
		var u = units.get(int(_targets[i]))
		if u and is_instance_valid(u) and u.alive:
			continue
		var a := TAU * float(i) / float(kinds.size())
		var p := Vector3(cos(a), 0, sin(a)) * (140.0 + 60.0 * float(i % 3))
		p.y = terrain.height_at(p.x, p.z)
		if p.y < terrain.water_level + 0.2:
			continue          # that spot is in the lake
		var t := spawn_unit(0, kinds[i], "assault", {}, 0, "Target", -1, 0.0)
		t.global_position = p + Vector3(0, 0.6, 0)
		t.rotation.y = a
		t.spawn_safe = 0.0
		t.bot = null          # nobody home: it never moves or shoots
		_targets[i] = t.uid


@rpc("any_peer", "call_remote", "reliable")
func _rpc_shop(on: bool) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if host and typeof(on) == TYPE_BOOL:
		var pid := multiplayer.get_remote_sender_id()
		if on:
			shoppers[pid] = true
		else:
			shoppers.erase(pid)


func set_shopping(on: bool) -> void:
	if host:
		if on:
			shoppers[me] = true
		else:
			shoppers.erase(me)
	elif online:
		_rpc_shop.rpc_id(1, on)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_airdrop() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if host:
		var pid := multiplayer.get_remote_sender_id()
		var why: String = resupply.request_drop(pid)
		if why != "":
			_tell(pid, why)


## The host tells a friend when they can call their next airdrop (their HUD counts down).
func tell_drop_cool(pid: int, secs: float) -> void:
	_rpc_drop_cool.rpc_id(pid, secs)


@rpc("authority", "call_remote", "reliable")
func _rpc_drop_cool(secs: float) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if not host and is_finite(secs):
		resupply._cool[me] = float(clock) + clampf(secs, 0.0, 600.0)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_unstick() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if host:
		unstick(multiplayer.get_remote_sender_id())


func _tell(pid: int, text: String) -> void:
	if pid == me:
		hud.message(text, 2.0)
	elif online:
		_rpc_msg.rpc_id(pid, text)


## Your base and the flags your team holds refill ammunition (about 8 seconds from empty to full).
func in_resupply(u: Node) -> bool:
	var p: Vector3 = u.global_position
	var b: Vector3 = terrain.bases[int(u.team)]
	if u.is_vehicle and str(u.data["kind"]) == "jet":
		return Vector2(p.x - b.x, p.z - b.z).length() < 450.0     # jets reload by flying over their base
	if Vector2(p.x - b.x, p.z - b.z).length() < RESUPPLY_BASE:
		return true
	if resupply and resupply.source_for(u) != "":
		return true          # next to an ammo carrier or an airdrop
	for i in range(flag_owner.size()):
		if int(flag_owner[i]) == int(u.team):
			var f: Vector3 = terrain.flags[i]
			if Vector2(p.x - f.x, p.z - f.z).length() < GD.FLAG_RADIUS + 8.0 and absf(p.y - f.y) < 20.0:
				return true
	return false


func in_own_base(u: Node) -> bool:
	var p: Vector3 = u.global_position
	var b: Vector3 = terrain.bases[int(u.team)]
	return Vector2(p.x - b.x, p.z - b.z).length() < RESUPPLY_BASE


## True when the weapon has run dry (nothing in the magazine or in reserve).
static func out_of_ammo(s: Dictionary) -> bool:
	return int(s["reserve"]) == 0 and int(s["mag"]) <= 0 and float(s["reload"]) <= 0.0


func _resupply(dt: float) -> void:
	for uid in units:
		var u = units[uid]
		if not is_instance_valid(u) or not u.alive:
			continue
		# helicopters reload when they've landed
		if u.is_vehicle and str(u.data["kind"]) == "heli" and u.global_position.y - terrain.height_at(u.global_position.x, u.global_position.z) > 8.0:
			continue
		if not in_resupply(u):
			continue
		for s in u.weapons:
			var full := Arms.full(s)
			if full < 0 or int(s["reserve"]) >= full:
				continue
			s["reserve"] = mini(full, int(s["reserve"]) + maxi(1, ceili(full * 0.12 * dt)))
			if int(s["mag"]) <= 0 and float(s["reload"]) <= 0.0:
				Arms.start_reload(s)


const RESUPPLY_BASE := 130.0


## Empty vehicles nobody comes back for are towed away after 90 s.
func _abandoned(dt: float) -> void:
	for uid in units.keys():
		var u = units[uid]
		if is_instance_valid(u) and u.is_vehicle and u.alive and u.empty:
			u.abandoned_t += dt
			if u.abandoned_t > 90.0:
				u.queue_free()


# ---------------------------------------------------------------- questions bots and weapons ask
func units_near(p: Vector3, r: float) -> Array:
	var out := []
	var r2 := r * r
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and u.global_position.distance_squared_to(p) <= r2:
			out.append(u)
	return out


func air_unit_near(p: Vector3, r: float, not_team: int) -> Node:
	for uid in units:
		var u = units[uid]
		if is_instance_valid(u) and u.alive and u.air and int(u.team) != not_team:
			var extra := float((u.data["box"] as Vector3).x) * 0.5 if u.get("is_monster") == true else 0.0
			if (u.global_position + Vector3(0, float(u.data["box_y"]), 0)).distance_to(p) < r + 4.0 + extra:
				return u
	return null


## The enemy aircraft closest to where the shooter aims (within 12 degrees) for a missile lock.
func lock_candidate(shooter: Node, aim: Vector3, rng: float) -> Node:
	var best = null
	var best_a := deg_to_rad(12.0)
	var from: Vector3 = shooter.global_position
	var dir := (aim - from).normalized()
	for uid in units:
		var u = units[uid]
		if not is_instance_valid(u) or not u.alive or not u.air or int(u.team) == int(shooter.team):
			continue
		var to: Vector3 = u.global_position - from
		if to.length() > rng:
			continue
		var a := dir.angle_to(to.normalized())
		if a < best_a:
			best_a = a
			best = u
	return best


var _los_q := PhysicsRayQueryParameters3D.new()


func can_see(a: Node, b: Node) -> bool:
	var from: Vector3 = a.global_position + Vector3(0, 2.2 if a.is_vehicle else 1.6, 0)
	var to: Vector3 = b.global_position + Vector3(0, float(b.data.get("box_y", 1.0)) if b.is_vehicle else 1.2, 0)
	_los_q.from = from
	_los_q.to = to
	_los_q.collision_mask = 1 | 8 | 16
	_los_q.exclude = [a.get_rid(), b.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(_los_q).is_empty()


## The best enemy for a bot to shoot: near, in sight, and the kind its vehicle is made for.
func find_target(u: Node, rng: float) -> Node:
	var cands := []
	var me_p: Vector3 = u.global_position
	var role := str(u.data.get("role", "soldier")) if u.is_vehicle else "soldier"
	for uid in units:
		var t = units[uid]
		if not is_instance_valid(t) or not t.alive or int(t.team) == int(u.team):
			continue
		if t.is_vehicle and t.empty:
			continue
		if float(t.spawn_safe) > 0.0:
			continue      # still protected at its base: no point shooting
		var d := me_p.distance_to(t.global_position)
		if d > rng:
			continue
		var score := d
		match role:
			"aa": score *= 0.25 if t.air else 1.6
			"fighter": score *= 0.2 if t.air else 1.4
			"tank": score *= 0.7 if (t.is_vehicle and not t.air) else 1.3
			"attack_jet", "attack_heli": score *= 0.6 if (t.is_vehicle and not t.air) else (2.5 if t.air else 1.0)
			"soldier":
				if t.air:
					score *= 3.0
				if u.cls == "heavy" and t.is_vehicle:
					score *= 0.6
		if not t.is_vehicle and u.is_vehicle and str(u.data["kind"]) == "jet":
			score *= 3.0
		cands.append([score, t])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(mini(3, cands.size())):
		if can_see(u, cands[i][1]):
			return cands[i][1]
	return null


func damaged_friend_near(u: Node, r: float) -> Node:
	for v in units_near(u.global_position, r):
		if v.is_vehicle and v.alive and int(v.team) == int(u.team) and v.hp < v.max_hp * 0.7 and not v.air:
			return v
	return null


## A flag for a bot to go to: one its team doesn't hold, preferring near ones; sometimes defend.
func pick_flag(team: int, p: Vector3, current: int) -> int:
	if current >= 0 and current < flag_owner.size() and int(flag_owner[current]) != team and _rng.randf() < 0.9:
		return current
	var best := -1
	var best_s := 1e9
	for i in range(terrain.flags.size()):
		var fp: Vector3 = terrain.flags[i]
		var s := p.distance_to(fp)
		if int(flag_owner[i]) == team:
			s += 900.0
		elif int(flag_owner[i]) == -1:
			s -= 150.0
		s += _rng.randf_range(0.0, 350.0)
		if s < best_s:
			best_s = s
			best = i
	return best


## Force on Force: where to push. The nearest enemy on the ground within 1.5 km, otherwise their base.
func front_goal(team: int, p: Vector3) -> Vector3:
	if assault and team == 1:
		# the nearest building with defenders in it: go to where one of them is looking out (a window, the
		# roof edge), so we can see each other, and stand off a little (shells and rockets do the rest)
		var e := nearest_held(p)
		if not e.is_empty():
			var bid := int(e["id"])
			var inside := []
			for gid in garrison:
				var g = units.get(int(gid))
				if g and is_instance_valid(g) and g.alive and int(g.get_meta("bld", -1)) == bid:
					inside.append(g)
			var c: Vector3 = (e["node"] as Node3D).global_position
			if not inside.is_empty():
				var g = inside[int(absf(p.x * 0.37 + p.z * 0.11)) % inside.size()]
				var look: Vector3 = g.get_meta("look", c) - g.global_position
				look.y = 0.0
				if look.length() > 1.0:
					var spot: Vector3 = g.global_position + look.normalized() * 55.0
					if terrain.in_battle_area(spot):
						return spot
			var off := p - c
			off.y = 0.0
			if off.length() < 1.0:
				off = Vector3(1, 0, 0)
			return c + off.normalized() * minf(70.0, off.length())
	if monster_stage >= 0 and team == 1:
		# head for the nearest monster (flying or not); keep a little way off so it can't stomp everybody
		var mb := Vector3.INF
		var md := 1e9
		for m in monsters:
			if is_instance_valid(m) and m.alive:
				var d: float = m.global_position.distance_to(p)
				if d < md:
					md = d
					mb = m.global_position
		if mb != Vector3.INF:
			var off := p - mb
			off.y = 0.0
			if off.length() < 1.0:
				off = Vector3(1, 0, 0)
			return mb + off.normalized() * 110.0
	var best: Vector3 = terrain.bases[1 - team]
	var bd := 1500.0
	for uid in units:
		var e = units[uid]
		if is_instance_valid(e) and e.alive and int(e.team) != team and not e.air and not (e.is_vehicle and e.empty):
			if terrain.in_battle_area(e.global_position):
				var d: float = e.global_position.distance_to(p)
				if d < bd:
					bd = d
					best = e.global_position
	return best


## The flag a player should head for: the nearest one their team doesn't hold (or one being taken from them).
func objective_flag(team: int, p: Vector3) -> int:
	if force:
		return -1
	var best := -1
	var bd := 1e9
	for i in range(terrain.flags.size()):
		var fp: Vector3 = terrain.flags[i]
		var mine := int(flag_owner[i]) == team
		var under_attack: bool = mine and absf(float(flag_prog[i])) < 0.98
		if mine and not under_attack:
			continue
		var d := p.distance_to(fp) - (300.0 if under_attack else 0.0)
		if d < bd:
			bd = d
			best = i
	return best


func flag_pos(i: int) -> Vector3:
	if i < 0 or i >= terrain.flags.size():
		return Vector3.ZERO
	return terrain.flags[i]


## Fighting near you heats up the music: shots and explosions close by, damage to you.
func add_heat(p: Vector3, amount: float) -> void:
	if animals:
		animals.scare(p, 0.0)      # gunfire sends the animals running
	if cam_rig == null or cam_rig.cam == null:
		return
	var d: float = cam_rig.cam.global_position.distance_to(p)
	if d < 450.0:
		heat = minf(1.6, heat + amount * (1.0 - d / 450.0))


## Falling snow round the camera (levels whose "sky" has "snowfall": the Arctic, Moscow). Only a picture.
var _snow: GPUParticles3D = null

func _make_snow() -> void:
	var p := GPUParticles3D.new()
	p.name = "Snow"
	p.amount = 4000                      # the same on every graphics setting: snow hides things too
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-60, -50, -60), Vector3(120, 80, 120))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(38, 2, 38)
	m.direction = Vector3(0.3, -1.0, 0.12)
	m.spread = 10.0
	m.initial_velocity_min = 3.0
	m.initial_velocity_max = 5.0
	m.gravity = Vector3(0, -0.4, 0)
	m.scale_min = 0.6
	m.scale_max = 1.3
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(0.13, 0.13)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_color = Color(0.95, 0.97, 1.0, 0.9)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var gt := GradientTexture2D.new()          # a soft round flake, not a square
	gt.width = 16
	gt.height = 16
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])
	gr.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gt.gradient = gr
	sm.albedo_texture = gt
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.billboard_keep_scale = true
	q.material = sm
	p.draw_pass_1 = q
	add_child(p)
	_snow = p
	if Settings.has_arg("probe"):
		print("SNOW falling: %d flakes" % p.amount)


func _process(dt: float) -> void:
	if Settings.has_arg("probe-perf"):
		_perf_sample(dt)
	if online and not host and Settings.has_arg("flood-test") and clock > 6.0:
		for _i in 20:          # test: a friend that sends far too many messages (the host must drop it)
			_rpc_reload.rpc_id(1)
	if _snow and cam_rig and cam_rig.cam:
		var cf: Transform3D = cam_rig.cam.global_transform
		_snow.global_position = cf.origin + Vector3(0, 16, 0) - cf.basis.z * 12.0
	if assault and not _active_b.is_empty():
		_update_buildings(dt)
	if not satchels.is_empty():
		_update_satchels(dt)
	heat = maxf(0.0, heat - dt * 0.12)
	_music_t -= dt
	if _music_t <= 0.0:
		_music_t = 0.25
		if Sfx.has_method("music_intensity"):
			var base := 0.15 if my_unit() != null else 0.05
			Sfx.music_intensity(clampf(base + heat, 0.0, 1.0) if state == "playing" else 0.0)


func shake_at(p: Vector3, size: float) -> void:
	if animals:
		animals.scare(p, size * 15.0)
	add_heat(p, size * 0.12)
	if cam_rig == null or cam_rig.cam == null:
		return
	var d: float = cam_rig.cam.global_position.distance_to(p)
	var s := size * 12.0 / maxf(8.0, d)
	if s > 0.05:
		cam_rig.shake(s)


## The moment on the host's clock that a friend's screen shows now: a steady 120 ms behind the host.
## (Until 2.0.12 it was re-set by every packet, so a packet 70 ms late made everything jump back 70 ms.)
const NET_DELAY := 0.12
var _net_off := 0.0             # my clock minus the host's, from the quickest packets
var _net_off_set := false

func render_time() -> float:
	if Settings.has_arg("net-old"):
		return _remote_t + (Time.get_ticks_msec() - _remote_recv) / 1000.0 - 0.1      # tests: how it was
	return Time.get_ticks_msec() / 1000.0 - _net_off - NET_DELAY


func _net_clock(t: float) -> void:
	var off := Time.get_ticks_msec() / 1000.0 - t
	if not _net_off_set or off < _net_off or off > _net_off + 1.0:
		_net_off = off          # the first packet, a quicker one, or the host froze for a while: start again from here
		_net_off_set = true
	else:
		_net_off = lerpf(_net_off, off, 0.01)      # drift slowly towards later ones (clocks aren't quite equal)


# ---------------------------------------------------------------- Wi-Fi (host side)
## Snapshots go out as small binary packets (at most SNAP_CHUNK units each, so a packet fits in one
## network frame). Names and scores follow once a second on the reliable channel.
const SNAP_CHUNK := 20
var _roster_t := 0.0


## Goat War: the host sends the level's state (goat_war.state()) to friends whose battle has loaded.
func send_goat_state(a: PackedFloat32Array) -> void:
	for pid in _peers_ready():
		_rpc_goat.rpc_id(pid, a)


@rpc("authority", "call_remote", "reliable")
func _rpc_goat(a: PackedFloat32Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if host or goat_war == null or a.size() > 64:
		return
	goat_war.apply_state(a)


func _peers_ready() -> Array:
	var out := []
	for pid in players:
		if int(pid) != me and players[pid].get("ready", false):
			out.append(int(pid))
	return out


func _send_snapshot() -> void:
	var peers := _peers_ready()
	if peers.is_empty():
		return
	var list := []
	for uid in units:
		if is_instance_valid(units[uid]):
			list.append(units[uid])
	var i := 0
	while i < list.size() or i == 0:
		var b := StreamPeerBuffer.new()
		b.put_float(net_time)
		b.put_float(clock)
		b.put_float(float(tickets[0]))
		b.put_float(float(tickets[1]))
		b.put_u8(flag_prog.size())
		for k in range(flag_prog.size()):
			b.put_half(float(flag_prog[k]))
			b.put_8(int(flag_owner[k]))
		b.put_u8(0 if state == "playing" else 1)
		b.put_8(winner)
		var n := mini(SNAP_CHUNK, list.size() - i)
		b.put_u16(maxi(n, 0))
		for k in range(maxi(n, 0)):
			var u = list[i + k]
			b.put_u32(int(u.uid))
			b.put_u8(_kind_code(u))
			b.put_u8(int(u.team))
			b.put_u32(int(u.owner_peer))
			u.pack(b)
		for pid in peers:
			_rpc_snap.rpc_id(pid, b.data_array)
		i += maxi(n, 1)
	_roster_t -= 0.05
	if _roster_t <= 0.0:
		_roster_t = 1.0
		var names := {}
		for uid in units:
			if is_instance_valid(units[uid]):
				names[int(uid)] = str(units[uid].pname)
		var pl := []
		for pid in players:
			var p: Dictionary = players[pid]
			pl.append([str(p["name"]), int(p["team"]), int(p["kills"]), int(p["deaths"]), int(p["score"]), int(pid)])
		var bl := []
		for bb in bots:
			bl.append([str(bb["name"]), int(bb["team"]), int(bb["kills"]), int(bb["deaths"]), int(bb["score"])])
		for pid in peers:
			_rpc_roster.rpc_id(pid, names, pl, bl)


static func _kind_code(u: Node) -> int:
	if u.get("is_monster") == true:
		return 200 + GD.MONSTER_ORDER.find(str(u.kind))
	if u.is_vehicle:
		return GD.VEHICLE_ORDER.find(str(u.kind))
	return 100 + GD.NET_CLASSES.find(str(u.cls))


## Shots are gathered and sent once a frame (one message per friend, not one per bullet).
var _shot_queue: Array = []


func net_shot(p: Dictionary, slot: int, mi: int) -> void:
	if online and host:
		_shot_queue.append([int(p["owner"]), slot, mi, p["pos"], p["vel"], str(p["wid"]), int(p.get("target", 0))])


func _flush_shots() -> void:
	if _shot_queue.is_empty():
		return
	var peers := _peers_ready()
	var i := 0
	while i < _shot_queue.size():
		var part := _shot_queue.slice(i, i + 12)
		for pid in peers:
			_rpc_shots.rpc_id(pid, part)
		i += 12
	_shot_queue.clear()


func net_event(what: String, args: Array) -> void:
	if online and host:
		for pid in _peers_ready():
			_rpc_event.rpc_id(pid, what, args)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(nm: String) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if not host or nm.length() > 64:
		return
	var pid := multiplayer.get_remote_sender_id()
	if not Net.players.has(pid):
		return
	if not players.has(pid):
		if players.size() >= GD.MAX_PLAYERS:
			return
		players[pid] = new_player(pid, str(nm).strip_edges().substr(0, 16) if typeof(nm) == TYPE_STRING else "Soldier")
	if players[pid].get("ready", false):
		return          # said hello already (the big answers below go out once)
	players[pid]["ready"] = true
	Net.patience(pid, false)
	if state == "ended":
		_rpc_end.rpc_id(pid, winner)      # came in after the end: straight to the end screen, to go on with everyone
	if assault:
		_rpc_town.rpc_id(pid, _town_state_pack())
	if breakables and not breakables.down_list().is_empty():
		_rpc_event.rpc_id(pid, "brk_all", [breakables.down_list()])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_deploy(team: int, cls: String, veh: String, spawn_at: int, upg: Dictionary) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if not host or upg.size() > 8 or cls.length() > 32 or veh.length() > 32:
		return
	var pid := multiplayer.get_remote_sender_id()
	if typeof(team) != TYPE_INT or typeof(cls) != TYPE_STRING or typeof(veh) != TYPE_STRING or typeof(spawn_at) != TYPE_INT or typeof(upg) != TYPE_DICTIONARY:
		return
	var why := request_deploy(pid, {"team": team, "cls": cls, "veh": veh, "spawn": spawn_at}, upg)
	if Settings.has_arg("probe"):
		print("DEPLOY request from %d: %s" % [pid, why if why != "" else "ok"])
	if why != "":
		_rpc_msg.rpc_id(pid, why)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_ctl(mv: Vector2, up: float, aim: Vector3, fire: bool, slot: int, sprint: bool, jump: bool, flares: bool, boom: bool) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if not host:
		return
	var pid := multiplayer.get_remote_sender_id()
	if not players.has(pid):
		return
	if typeof(mv) != TYPE_VECTOR2 or typeof(aim) != TYPE_VECTOR3 or not mv.is_finite() or not aim.is_finite():
		return
	if typeof(up) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(up)):
		return
	var c: Dictionary = players[pid]["ctl"]
	c["move"] = mv.limit_length(1.42)
	c["up"] = clampf(float(up), -1.0, 1.0) if typeof(up) in [TYPE_FLOAT, TYPE_INT] else 0.0
	c["aim"] = aim.clamp(Vector3(-20000, -2000, -20000), Vector3(20000, 20000, 20000))
	c["fire"] = fire == true
	c["slot"] = clampi(int(slot), 0, 3) if typeof(slot) == TYPE_INT else 0
	c["sprint"] = sprint == true
	c["jump"] = jump == true
	c["flares"] = flares == true
	c["boom"] = boom == true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_use() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if not host:
		return
	var pid := multiplayer.get_remote_sender_id()
	if not players.has(pid) or clock - float(players[pid].get("use_t", -9.0)) < 0.5:
		return
	players[pid]["use_t"] = clock
	use_pressed(pid)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_reload() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if Net.flood(multiplayer.get_remote_sender_id()):
		return
	if not host:
		return
	var p: Dictionary = players.get(multiplayer.get_remote_sender_id(), {})
	var u = units.get(int(p.get("uid", 0)))
	if u and is_instance_valid(u) and u.alive:
		Arms.start_reload(u.weapons[clampi(int(p["ctl"].get("slot", 0)), 0, u.weapons.size() - 1)])


func _on_player_left(pid: int) -> void:
	if not is_inside_tree() or not host:
		return
	shoppers.erase(pid)          # the next level doesn't wait for someone who left with the garage open
	if not players.has(pid):
		return
	var u = units.get(int(players[pid]["uid"]))
	if u and is_instance_valid(u) and u.alive:
		if u.is_vehicle:
			u.empty = true
			u.owner_peer = 0
		else:
			u.queue_free()
	players.erase(pid)
	_balance_bots()


# ---------------------------------------------------------------- Wi-Fi (friend side)
func _client_step(dt: float) -> void:
	if Settings.has_arg("probe"):
		_probe_t -= dt
		if _probe_t <= 0.0:
			_probe_t = 4.0
			var mu := my_unit()
			print("CLIENT t=%.0f units=%d tickets=%d:%d flags=%s shots=%d me=%s team=%d" % [clock, units.size(), int(tickets[0]), int(tickets[1]), str(flag_owner), ballistics.shots.size(),
				(str(mu.kind) + " " + str(mu.global_position.snapped(Vector3(1, 1, 1)))) if mu else "-", my_team()])
			if breakables:
				print("CLIENT " + breakables.probe_line())
			print("CLIENT NETQ jerks=%d of %d moves wipes=%d units=%d" % [_nq_jerks, _nq_moves, _nq_wipes, units.size()])
			print("CLIENT LASER dot=%s" % (str(laser_spot(my_team()).snapped(Vector3.ONE)) if my_team() >= 0 and laser_spot(my_team()) != Vector3.INF else "-"))
			if assault and _city_script():
				var dmg := 0.0
				var fallen := 0
				for bid in _blds:
					if _blds[bid]["city"]:
						dmg += 1.0 - float(_city.integrity(_blds[bid]["node"]))
						if _city.is_down(_blds[bid]["node"]):
							fallen += 1
				print("CLIENT TOWN held=%d damage=%.2f fallen=%d" % [held_count(), dmg, fallen])
			for mo in monsters:
				if is_instance_valid(mo):
					print("CLIENT MONSTER %s hp=%d/%d action=%s t=%.1f pos=%s alive=%s" % [mo.pname, int(mo.hp), int(mo.max_hp), mo.action, mo.act_t, str(mo.global_position.snapped(Vector3.ONE)), mo.alive])
	_ctl_t -= dt
	_local_controls()
	if _ctl_t <= 0.0:
		_ctl_t = 1.0 / 30.0
		var c := _my_ctl
		_rpc_ctl.rpc_id(1, c["move"], c["up"], c["aim"], c["fire"], c["slot"], c["sprint"], c["jump"], c["flares"], c["boom"])
	_replay_bad_wifi()
	_net_quality(dt)
	# units the host stopped sending are gone. Counted in time WITH packets arriving (_flow), not on the clock: when
	# the Wi-Fi hiccups for a second or two nothing is "gone" (it used to wipe the whole battlefield, then rebuild it),
	# and after the hiccup every part of the snapshot gets its chance to arrive
	if Time.get_ticks_msec() - _remote_recv < 300:
		_flow += int(dt * 1000.0)
	var now := _flow
	var gone := 0
	for uid in units.keys():
		if now - int(_last_seen.get(uid, now)) > 1500:
			gone += 1
			var u = units[uid]
			if is_instance_valid(u):
				u.queue_free()
			units.erase(uid)
			_last_seen.erase(uid)
	if gone >= 8:
		_nq_wipes += 1


## --bad-wifi=JITTER_MS,LOSS_PERCENT[,STALL_AT_S,STALL_S] (a friend, tests): every snapshot arrives up to JITTER late,
## LOSS % never arrive, and from STALL_AT nothing arrives for STALL seconds. Like a laptop at the far end of the house.
var _flow := 0
var _bw_queue: Array = []
var _bw_in := false
var _bw_t0 := 0

func _bad_wifi(data: PackedByteArray) -> bool:
	if _bw_in or not Settings.has_arg("bad-wifi"):
		return false
	var a := Settings.arg("bad-wifi").split(",")
	var now := Time.get_ticks_msec()
	if _bw_t0 == 0:
		_bw_t0 = now
	if a.size() >= 4 and now - _bw_t0 > int(float(a[2]) * 1000.0) and now - _bw_t0 < int((float(a[2]) + float(a[3])) * 1000.0):
		return true
	if randf() * 100.0 < float(a[1]):
		return true
	var due := now + int(randf() * float(a[0]))
	if not _bw_queue.is_empty():
		due = maxi(due, int(_bw_queue[-1][0]))      # in order, as the real thing
	_bw_queue.append([due, data])
	return true


func _replay_bad_wifi() -> void:
	var now := Time.get_ticks_msec()
	while not _bw_queue.is_empty() and int(_bw_queue[0][0]) <= now:
		_bw_in = true
		_rpc_snap(_bw_queue.pop_front()[1])
		_bw_in = false


## How smooth a friend's picture is (tests, the CLIENT NETQ line): jerks = a moving vehicle or soldier that goes
## backwards for a frame; wipes = most of the battlefield vanishing at once.
var _nq_prev := {}
var _nq_jerks := 0
var _nq_wipes := 0
var _nq_moves := 0

func _net_quality(_dt: float) -> void:
	if not Settings.has_arg("probe"):
		return
	for uid in units:
		var u = units[uid]
		if not is_instance_valid(u) or not u.alive:
			continue
		var p: Vector3 = u.global_position
		var e = _nq_prev.get(uid)
		if e != null:
			var d: Vector3 = p - e[0]
			if d.length() > 0.04 and (e[1] as Vector3).length() > 0.04:
				_nq_moves += 1
				if d.dot(e[1]) < 0.0:
					_nq_jerks += 1
			_nq_prev[uid] = [p, d]
		else:
			_nq_prev[uid] = [p, Vector3.ZERO]


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_snap(data: PackedByteArray) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if host or typeof(data) != TYPE_PACKED_BYTE_ARRAY or data.size() < 16 or data.size() > 8192:
		return
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var t := b.get_float()
	var game_clock := b.get_float()
	var t0 := b.get_float()
	var t1 := b.get_float()
	if not is_finite(t) or not is_finite(t0) or not is_finite(t1):
		return
	if not is_finite(game_clock):
		return
	if _bad_wifi(data):
		return
	_remote_t = t
	_net_clock(t)
	if _remote_recv == 0:
		Net.patience(1, false)          # the host has loaded too
	_remote_recv = Time.get_ticks_msec()
	clock = game_clock
	tickets = [clampf(t0, 0.0, 9999.0), clampf(t1, 0.0, 9999.0)]
	var nf := b.get_u8()
	if nf != flag_prog.size():
		return
	for k in range(nf):
		var fp := b.get_half()
		var fo := b.get_8()
		flag_prog[k] = clampf(fp, -1.0, 1.0) if is_finite(fp) else 0.0
		flag_owner[k] = clampi(fo, -1, 1)
		_draw_flag(k)
	b.get_u8()
	b.get_8()
	var n := b.get_u16()
	if n > 400:
		return
	var now := _flow
	for k in range(n):
		if b.get_available_bytes() < 10:
			return
		var uid := b.get_u32()
		var kc := b.get_u8()
		var team := clampi(b.get_u8(), 0, 1)
		var owner := b.get_u32()
		var kind := ""
		var need := 0
		if kc < GD.VEHICLE_ORDER.size():
			kind = GD.VEHICLE_ORDER[kc]
			need = VehicleScript.SNAP_BYTES
		elif kc >= 100 and kc - 100 < GD.NET_CLASSES.size():
			kind = "s:" + GD.NET_CLASSES[kc - 100]
			need = SoldierScript.SNAP_BYTES
		elif kc >= 200 and kc - 200 < GD.MONSTER_ORDER.size():
			kind = "m:" + GD.MONSTER_ORDER[kc - 200]
			need = MonsterScript.SNAP_BYTES
		else:
			return       # unknown: can't read the rest of this packet
		if b.get_available_bytes() < need:
			return
		var u = units.get(uid)
		if u == null or not is_instance_valid(u):
			u = _make_copy(uid, kind, team)
			if u == null:
				return
		u.owner_peer = owner
		if owner == me:
			_my_team_remote = team
		if not u.unpack(b, _remote_t):
			continue      # its bytes were read, so the rest of the packet is still in step
		u.pname = _names.get(uid, u.pname)
		_last_seen[uid] = now


var _names := {}


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(names: Dictionary, pl: Array, bl: Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if host or typeof(names) != TYPE_DICTIONARY or names.size() > 400 or pl.size() > 64 or bl.size() > 64:
		return
	_names.clear()
	for k in names:
		if typeof(k) == TYPE_INT:
			_names[k] = str(names[k]).substr(0, 16)
			var u = units.get(k)
			if u and is_instance_valid(u):
				u.pname = _names[k]
	var cpl := []
	if typeof(pl) == TYPE_ARRAY:
		for p in pl.slice(0, GD.MAX_PLAYERS):
			if typeof(p) == TYPE_ARRAY and p.size() == 6:
				cpl.append([str(p[0]).substr(0, 16), clampi(int(p[1]), -1, 1), int(p[2]), int(p[3]), int(p[4]), int(p[5])])
	var cbl := []
	if typeof(bl) == TYPE_ARRAY:
		for p in bl.slice(0, 64):
			if typeof(p) == TYPE_ARRAY and p.size() == 5:
				cbl.append([str(p[0]).substr(0, 16), clampi(int(p[1]), 0, 1), int(p[2]), int(p[3]), int(p[4])])
	hud.set_roster(cpl, cbl)


func _make_copy(uid: int, k: String, team: int) -> Node:
	if units.size() >= 300:
		return null
	var u: Node
	if k.begins_with("m:"):
		var mid := k.substr(2)
		if not GD.MONSTERS.has(mid):
			return null
		var m := MonsterScript.new()
		m.name = "U%d" % uid
		units_root.add_child(m)
		m.setup(self, uid, team, mid, true)
		monsters.append(m)
		u = m
	elif k.begins_with("s:"):
		var cls := k.substr(2)
		if not GD.CLASSES.has(cls):
			return null
		var s := SoldierScript.new()
		s.name = "U%d" % uid
		units_root.add_child(s)
		s.setup(self, uid, team, cls, {}, true, camo_by_team[team])
		u = s
	else:
		if not GD.VEHICLES.has(k):
			return null
		var v := VehicleScript.new()
		v.name = "U%d" % uid
		units_root.add_child(v)
		v.setup(self, uid, team, k, "assault", {}, true, camo_by_team[team])
		u = v
	units[uid] = u
	u.tree_exiting.connect(_on_unit_gone.bind(uid))
	return u


## Friends' own ammo and reloads (their copies don't run the weapons): 5 times a second.
func _send_ammo() -> void:
	for pid in _peers_ready():
		var p: Dictionary = players[pid]
		var u = units.get(int(p["uid"]))
		if u == null or not is_instance_valid(u) or not u.alive:
			continue
		var a := []
		for s in u.weapons:
			a.append([int(s["mag"]), int(s["reserve"]), float(s["reload"])])
		_rpc_ammo.rpc_id(pid, int(u.uid), a)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_ammo(uid: int, a: Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	var u = units.get(uid)
	if host or u == null or not is_instance_valid(u) or typeof(a) != TYPE_ARRAY or a.size() != u.weapons.size():
		return
	for i in range(a.size()):
		var e = a[i]
		if typeof(e) == TYPE_ARRAY and e.size() == 3:
			u.weapons[i]["mag"] = clampi(int(e[0]), 0, 9999)
			u.weapons[i]["reserve"] = clampi(int(e[1]), -1, 9999)
			u.weapons[i]["reload"] = clampf(float(e[2]), 0.0, 60.0) if is_finite(float(e[2])) else 0.0


@rpc("authority", "call_remote", "unreliable", 3)
func _rpc_shots(list: Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if host or typeof(list) != TYPE_ARRAY or list.size() > 64:
		return
	for e in list:
		if typeof(e) == TYPE_ARRAY and e.size() == 7 and typeof(e[3]) == TYPE_VECTOR3 and typeof(e[4]) == TYPE_VECTOR3 and typeof(e[5]) == TYPE_STRING:
			_shot_copy(int(e[0]), int(e[1]), int(e[2]), e[3], e[4], e[5], int(e[6]))


func _shot_copy(owner_uid: int, slot: int, mi: int, pos: Vector3, vel: Vector3, wid: String, target: int) -> void:
	if not GD.WEAPONS.has(wid) or not pos.is_finite() or not vel.is_finite() or ballistics.shots.size() > 1500:
		return
	ballistics.spawn({"pos": pos, "vel": vel, "wid": wid, "owner": owner_uid, "team": -1, "target": target}, false)
	var u = units.get(owner_uid)
	if u and is_instance_valid(u) and slot >= 0 and slot < u.weapons.size():
		var s: Dictionary = u.weapons[slot]
		var ms: Array = s["muzzles"]
		var m: Node3D = ms[clampi(mi, 0, ms.size() - 1)] if not ms.is_empty() else null
		ballistics.shot_effects(u, m, GD.weapon(wid), s)


@rpc("authority", "call_remote", "reliable")
func _rpc_kill(uid: int, big: bool, feed: Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	var u = units.get(uid)
	if _my_kill_next:
		_my_kill_next = false
		hud.my_kill(u if u and is_instance_valid(u) else null, "ammo" if typeof(feed) == TYPE_ARRAY and feed.size() == 6 and feed[5] == true else "")
	if u and is_instance_valid(u) and u.alive:
		u.wreck(big == true)
	if typeof(feed) == TYPE_ARRAY and feed.size() == 6 and u and is_instance_valid(u) and int(u.owner_peer) == me:
		hud.killed_by(str(feed[0]).substr(0, 16), str(feed[2]).substr(0, 40))
	if typeof(feed) == TYPE_ARRAY and feed.size() == 6 and u and is_instance_valid(u):
		radio.on_kill(u, str(feed[0]).substr(0, 16), clampi(int(feed[1]), -1, 1), "last_stand" if str(feed[2]) == "LAST STAND" else ("ammo" if feed[5] == true else ""))
	if typeof(feed) == TYPE_ARRAY and feed.size() == 6:
		hud.kill_feed([str(feed[0]).substr(0, 16), clampi(int(feed[1]), -1, 1), str(feed[2]).substr(0, 40), str(feed[3]).substr(0, 16), clampi(int(feed[4]), 0, 1), feed[5] == true])


@rpc("authority", "call_remote", "reliable")
func _rpc_flag(i: int, old: int, now: int, text: String) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if i >= 0 and i < flag_owner.size():
		_event_flag(i, clampi(old, -1, 1), clampi(now, -1, 1), str(text).substr(0, 60))


@rpc("authority", "call_remote", "reliable")
func _rpc_end(w: int) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if state == "ended":
		return
	state = "ended"
	winner = clampi(w, 0, 1)
	if Settings.has_arg("probe"):
		print("CLIENT END winner=%d" % winner)
	Net.patience_all(true)
	_finish_locally(winner)


@rpc("authority", "call_remote", "reliable")
func _rpc_deployed(_uid: int) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	hud.hide_deploy()
	Sfx.play2d("deploy")


@rpc("authority", "call_remote", "reliable")
func _rpc_you_died(killer_uid: int, has_shot: bool, from: Vector3, to: Vector3, wid: String, vpos: Vector3) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if typeof(from) != TYPE_VECTOR3 or typeof(to) != TYPE_VECTOR3 or typeof(vpos) != TYPE_VECTOR3 or not from.is_finite() or not to.is_finite() or not vpos.is_finite():
		hud.on_my_death({})
		return
	var shot: bool = has_shot == true and GD.WEAPONS.has(str(wid)) and from.distance_to(to) < 6000.0
	hud.on_my_death({"killer_uid": int(killer_uid), "has_shot": shot, "from": from, "to": to, "wid": str(wid), "victim_pos": vpos})


@rpc("authority", "call_remote", "reliable")
func _rpc_msg(text: String) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	hud.message(str(text).substr(0, 120), 3.0)
	hud.deploy_reply(str(text).substr(0, 120))
	if Settings.has_arg("probe"):
		print("CLIENT MSG %s" % str(text).substr(0, 120))


@rpc("authority", "call_remote", "reliable")
func _rpc_coins(coins: int, kills: int) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	# coins only from the host (authority), and never more than a battle could really earn
	coins_earned = mini(coins_earned + clampi(coins, 0, 1000), COINS_CAP)
	if kills > 0:
		Sfx.play2d("kill")
		_my_kill_next = true


## A friend's own kill: the host sends _rpc_coins (kills 1) and then, in the same order, _rpc_kill with what it was.
## (No new network message: every version since 2.1.3 plays together.)
var _my_kill_next := false


@rpc("authority", "call_remote", "unreliable")
func _rpc_hit() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	hud.hit_marker(true)


@rpc("authority", "call_remote", "unreliable")
func _rpc_weak() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	hud.weak_hit()


## The first n arguments of an event are finite Vector3s (checked before use).
func _vecs_ok(args: Array, n: int) -> bool:
	for i in n:
		if typeof(args[i]) != TYPE_VECTOR3 or not (args[i] as Vector3).is_finite():
			return false
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_event(what: String, args: Array) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	match str(what):
		"tree":
			if args.size() == 2 and typeof(args[0]) == TYPE_VECTOR3 and typeof(args[1]) == TYPE_VECTOR3 and (args[0] as Vector3).is_finite():
				for ti in terrain.trees_near(args[0], 0.8):
					terrain.knock_tree(ti, args[1])
					break
		"bhit":
			if args.size() == 2 and _blds.has(int(args[0])) and typeof(args[1]) == TYPE_PACKED_INT32_ARRAY and (args[1] as PackedInt32Array).size() < 600 and _city_script():
				var e: Dictionary = _blds[int(args[0])]
				_city.break_panels(e["node"], args[1])
				_active_b[int(args[0])] = 6.0
		"bfall":
			if args.size() == 2 and _blds.has(int(args[0])) and _city_script():
				var e2: Dictionary = _blds[int(args[0])]
				_city.collapse(e2["node"], clampi(int(args[1]), 0, 20))
				_active_b[int(args[0])] = 9.0
		"hold":
			if args.size() == 2 and _blds.has(int(args[0])):
				town_hold[int(args[0])] = clampi(int(args[1]), 0, 50)
		"boom":
			if Settings.has_arg("probe"):
				print("CLIENT BOOM %s" % str(args))
			if args.size() == 3 and typeof(args[0]) == TYPE_VECTOR3 and (args[0] as Vector3).is_finite() and typeof(args[1]) == TYPE_FLOAT \
					and is_finite(float(args[1])) and typeof(args[2]) == TYPE_INT:
				_boom_fx(args[0], clampf(float(args[1]), 0.2, 30.0), clampi(int(args[2]), 0, 3))
		"satchel":
			if Settings.has_arg("probe"):
				print("CLIENT SATCHEL %s" % str(args))
			if args.size() == 6 and typeof(args[0]) == TYPE_INT and typeof(args[1]) == TYPE_INT and typeof(args[2]) == TYPE_INT \
					and typeof(args[3]) == TYPE_VECTOR3 and (args[3] as Vector3).is_finite() and typeof(args[4]) == TYPE_VECTOR3 \
					and (args[4] as Vector3).is_finite() and typeof(args[5]) == TYPE_INT and satchels.size() < 64 and not satchels.has(int(args[0])):
				_place_satchel(int(args[0]), int(args[1]), clampi(int(args[2]), 0, 1), args[3], args[4], int(args[5]), 1.0)
		"satchel_gone":
			if args.size() == 1 and typeof(args[0]) == TYPE_INT:
				_remove_satchel(int(args[0]), false)
		"lase":
			if args.size() == 2 and typeof(args[0]) == TYPE_INT and typeof(args[1]) == TYPE_VECTOR3 and (args[1] as Vector3).is_finite():
				var first: bool = laser_spot(clampi(int(args[0]), 0, 1)) == Vector3.INF
				lasers[clampi(int(args[0]), 0, 1)] = {"pos": args[1], "uid": 0, "t": clock}
				if first and int(args[0]) == my_team() and radio and radio.has_method("say_lase"):
					radio.say_lase(null, args[1])
		"brk":
			if breakables and args.size() == 2 and typeof(args[0]) == TYPE_INT and typeof(args[1]) == TYPE_FLOAT and is_finite(float(args[1])):
				breakables.knock_down(int(args[0]), float(args[1]), false)
		"brk_all":
			if breakables and args.size() == 1 and typeof(args[0]) == TYPE_PACKED_INT32_ARRAY and (args[0] as PackedInt32Array).size() <= breakables.items.size():
				for bi in (args[0] as PackedInt32Array):
					breakables.knock_down(int(bi), 0.0, true)
		"drop":
			if resupply:
				resupply.on_drop_event(args)
		"airstrike":
			# the finale's air power: [where we stand, towards the Horde, the Horde's middle]
			if goat_war and args.size() == 3 and _vecs_ok(args, 3):
				goat_war.show.begin_strike(args[0], args[1], args[2])
		"horde":
			# the Horde's last counterattack: [where we stand, from the Grand Billy towards us]
			if goat_war and args.size() == 2 and _vecs_ok(args, 2):
				goat_war._arena = args[0]
				goat_war._face = (args[1] as Vector3).normalized() if (args[1] as Vector3).length() > 0.1 else Vector3(1, 0, 0)
		"last":
			# the last blow: [who landed it, where the Grand Billy stood, from them towards him]
			if goat_war and args.size() == 3 and typeof(args[0]) == TYPE_INT and typeof(args[1]) == TYPE_VECTOR3 and typeof(args[2]) == TYPE_VECTOR3 \
					and (args[1] as Vector3).is_finite() and (args[2] as Vector3).is_finite() and (args[1] as Vector3).length() < 20000.0:
				goat_war.show.set_last(args)
		"ord":
			# a bomb, missile, shell or rocket of the finale's air power: [kind, from, to, target uid]
			if goat_war and args.size() == 4 and typeof(args[0]) == TYPE_INT and typeof(args[3]) == TYPE_INT \
					and typeof(args[1]) == TYPE_VECTOR3 and typeof(args[2]) == TYPE_VECTOR3 \
					and (args[1] as Vector3).is_finite() and (args[2] as Vector3).is_finite():
				goat_war.show.launch(int(args[0]), args[1], args[2], int(args[3]))
		"sfx":
			# a sound at a place (goat war horns, headbutts): only known names
			if args.size() == 2 and typeof(args[0]) == TYPE_STRING and str(args[0]) in ["headbutt", "goat_horn", "goat_baah"] \
					and typeof(args[1]) == TYPE_VECTOR3 and (args[1] as Vector3).is_finite():
				Sfx.play3d(str(args[0]), args[1])
		"flares":
			if args.size() == 1:
				var u = units.get(int(args[0]))
				if u and is_instance_valid(u) and fx:
					fx.flares(u.model)


## Leave the battle (Esc menu, or after the end screen). Coins earned so far are kept.
func leave(to_scene := "res://scenes/menu.tscn") -> void:
	Engine.time_scale = 1.0
	if Sfx.has_method("radio_stop"):
		Sfx.radio_stop()
	_bank_coins()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if online and host:
		Net.return_to_lobby(to_scene == "res://scenes/ending.tscn")      # everyone comes along
	elif online:
		Net.leave(true)          # (only from the Esc menu's confirmed "Leave the Wi-Fi game")
	else:
		Net.in_game = false
		Net.go_to(to_scene)


# ---------------------------------------------------------------- City Assault
## The town's defenders: soldiers at the buildings' windows and roofs, vehicles in the plaza and the
## crossings. They hold their posts and never come back: Red's tickets are how many are left.
func _spawn_garrison() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(map.get("seed", 81)) * 13 + 5
	var per := {"house_s": 1, "house_m": 1, "house_l": 1, "shops": 1, "tower": 2, "hall": 2}
	var classes := ["assault", "assault", "assault", "heavy", "heavy", "engineer", "scout"]
	var count := 0
	for e in terrain.town_buildings:
		var bid := int(e["id"])
		var posts := _posts_of(e)
		town_hold[bid] = 0
		if posts.is_empty():
			continue
		# shuffle with our own dice (the same town on every computer)
		for i in range(posts.size() - 1, 0, -1):
			var j := rng.randi() % (i + 1)
			var tmp = posts[i]
			posts[i] = posts[j]
			posts[j] = tmp
		var n := mini(posts.size(), int(per.get(str(e["kind"]), 1)) + (1 if rng.randf() < 0.4 else 0))
		if goat_war:
			n = mini(n, maxi(0, GOAT_GARRISON_MAX - count))     # big Goat War cities: keep it playable on older PCs
		for i in range(n):
			var po: Dictionary = posts[i]
			var cls: String = "scout" if po["roof"] and rng.randf() < 0.35 else classes[rng.randi() % classes.size()]
			if goat_war:
				cls = bot_class(goats_team)       # a Goat War city: the goats hold the buildings
			var nm: String = bot_name(0, rng)
			var u := spawn_unit(0, "soldier", cls, {}, 0, nm, -1, float(skill_by_team[0]) + rng.randf_range(-0.1, 0.1))
			var pp: Vector3 = po["pos"]
			var nn: Vector3 = po["normal"]
			u.global_position = pp + Vector3(0, 0.05, 0)
			u.rotation.y = atan2(-nn.x, -nn.z)
			u.spawn_safe = 0.0
			u.set_meta("post", pp)
			u.set_meta("look", pp + nn * 60.0 + Vector3(0, 1.5, 0))
			u.set_meta("bld", bid)
			u.set_meta("floor", int(po["floor"]))
			garrison.append(u.uid)
			town_hold[bid] = int(town_hold[bid]) + 1
			count += 1
	var vk := ["mbt", "spaag", "ifv", "light_tank", "ifv", "apc"]
	var spots: Array = terrain.town.get("vehicle_spots", [])
	for i in range(mini(spots.size(), vk.size())):
		var sp: Vector2 = spots[i]
		var p: Vector3 = terrain.ground_point(sp.x, sp.y) + Vector3(0, 0.6, 0)
		var nm2: String = bot_name(0, rng)
		var v := spawn_unit(0, vk[i], "assault", {}, 0, nm2, -1, float(skill_by_team[0]))
		v.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), p)     # facing east, where Blue comes from
		v.spawn_safe = 0.0
		v.set_meta("post", p)
		garrison.append(v.uid)
		count += 1
	garrison_start = count
	if not goat_war:
		tickets[0] = float(count)


## Every computer: which building is which (ids are the same everywhere: the town comes from the map's seed).
func _init_town() -> void:
	animals = AnimalsScript.new()
	animals.name = "Animals"
	add_child(animals)
	animals.setup(self)
	for e in terrain.town_buildings:
		var bid := int(e["id"])
		_blds[bid] = e
		_town_state[bid] = {"broken": PackedInt32Array(), "fall": -1}
		town_hold[bid] = 0
	_city_script()


## Where defenders can stand in a building (world space): its posts, or (for a stand-in house) by its front door.
func _posts_of(e: Dictionary) -> Array:
	var node: Node3D = e["node"]
	var out := []
	if e["city"] and _city_script() and _city.has_method("posts"):
		for po in _city.posts(node):
			out.append({"pos": node.global_transform * (po["pos"] as Vector3), "normal": (node.global_basis * (po["normal"] as Vector3)).normalized(),
				"floor": int(po.get("floor", 0)), "roof": po.get("roof", false) == true})
		return out
	var front := -node.global_basis.z
	var rad := float(node.get_meta("radius", 8.0))
	for k in range(2):
		var side := node.global_basis.x * (float(k) * 4.0 - 2.0)
		var p := node.global_position + front * (rad + 1.5) + side
		p.y = terrain.height_at(p.x, p.z) + 0.1
		out.append({"pos": p, "normal": front, "floor": 0, "roof": false})
	return out


func _city_script():
	if _city == null and ResourceLoader.exists(CITY_PATH):
		var c = load(CITY_PATH)
		_city = c if c and c.can_instantiate() else false
	return _city if _city else null


## The nearest building that still has defenders in it (an entry of terrain.town_buildings), or {}.
func nearest_held(p: Vector3) -> Dictionary:
	var best := {}
	var bd := 1e9
	for bid in town_hold:
		if int(town_hold[bid]) <= 0 or not _blds.has(bid):
			continue
		var e: Dictionary = _blds[bid]
		var d: float = (e["node"] as Node3D).global_position.distance_to(p)
		if d < bd:
			bd = d
			best = e
	return best


## What an attacking bot with nobody in sight shoots at: a defender's spot in the nearest held building.
func assault_aim(u: Node) -> Vector3:
	if goat_war:
		return goat_war.statue_aim(u) if int(u.team) != goats_team else Vector3.ZERO
	var e := nearest_held(u.global_position)
	if e.is_empty():
		return Vector3.ZERO
	var bid := int(e["id"])
	if (e["node"] as Node3D).global_position.distance_to(u.global_position) > 450.0:
		return Vector3.ZERO
	for gid in garrison:
		var g = units.get(int(gid))
		if g and is_instance_valid(g) and g.alive and int(g.get_meta("bld", -1)) == bid:
			return g.global_position + Vector3(0, 1.2, 0)
	return (e["node"] as Node3D).global_position + Vector3(0, 3.0, 0)


## The last defenders leave their posts and come at us (so nobody has to hunt the last one house by house).
func _start_breakout() -> void:
	_breakout = true
	for gid in garrison:
		var g = units.get(int(gid))
		if g and is_instance_valid(g) and g.alive:
			g.remove_meta("post")
	_event_breakout()
	if online:
		for pid in _peers_ready():
			_rpc_breakout.rpc_id(pid)


func _event_breakout() -> void:
	hud.message("THE LAST DEFENDERS ARE COMING OUT!", 4.0)
	if radio:
		radio.say("HQ", "They're breaking! The last defenders are coming out of the buildings: finish them!", -1, 4, "", 0.0, 0.9)


@rpc("authority", "call_remote", "reliable")
func _rpc_breakout() -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	_event_breakout()


func held_count() -> int:
	var n := 0
	for bid in town_hold:
		if int(town_hold[bid]) > 0:
			n += 1
	return n


func _building_cleared(bid: int, au) -> void:
	if au and is_instance_valid(au) and int(au.team) == 1:
		_reward(au, "clear_building")
	_event_cleared(bid)
	if online:
		for pid in _peers_ready():
			_rpc_cleared.rpc_id(pid, bid)


func _event_cleared(bid: int) -> void:
	hud.building_cleared(bid)
	if radio and radio.has_method("on_town"):
		radio.on_town("clear", (_blds[bid]["node"] as Node3D).global_position if _blds.has(bid) else Vector3.ZERO)


@rpc("authority", "call_remote", "reliable")
func _rpc_cleared(bid: int) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if _blds.has(bid):
		town_hold[bid] = 0
		_event_cleared(bid)


## Explosions knock panels out of nearby buildings; a floor without enough walls brings down what's above.
func _blast_buildings(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String) -> void:
	if not _city_script():
		return
	var w: Dictionary = GD.weapon(wid)
	if str(w.get("kind", "")) in ["bullet", "monster", "repair"]:
		return
	var rb := clampf(r * 0.5, 1.5, 12.0)
	# desert mud-plaster goes down a little easier than the green town's brick (keeps both towns ~10 minutes)
	var db := (GD.hard_dmg(w) + dmg) * (1.2 if str(map.get("biome", "")) == "desert" else 0.65)
	if db < 60.0:
		return
	for bid in _blds:
		var e: Dictionary = _blds[bid]
		if not e["city"]:
			continue
		var node: Node3D = e["node"]
		var rad := float(node.get_meta("radius", 10.0))
		if Vector2(pos.x - node.global_position.x, pos.z - node.global_position.z).length() > rad + rb + 2.0:
			continue
		var res: Dictionary = _city.damage(node, pos, rb, db)
		if owner_uid == my_uid() and (res.get("broken", PackedInt32Array()) as PackedInt32Array).size() > 0:
			hud.tip("crumble", "WALL DOWN! Knock out enough walls and the floor comes crashing down, with the enemies inside!", 5.0, 90.0)
		_building_result(int(bid), res, owner_uid, pos)


func _building_result(bid: int, res: Dictionary, owner_uid: int, pos: Vector3) -> void:
	var broken: PackedInt32Array = res.get("broken", PackedInt32Array())
	var st: Dictionary = _town_state[bid]
	if broken.size() > 0:
		var all_broken: PackedInt32Array = st["broken"]      # a packed array is a copy: write it back
		all_broken.append_array(broken)
		st["broken"] = all_broken
		net_event("bhit", [bid, broken])
		_active_b[bid] = 6.0
	var cf := int(res.get("collapse_from", -1))
	if cf >= 0 and (int(st["fall"]) < 0 or cf < int(st["fall"])):
		var node: Node3D = _blds[bid]["node"]
		_city.collapse(node, cf)
		if cine:
			cine_event.emit("collapse", node.global_position, pos, units.get(owner_uid), null)
		st["fall"] = cf if int(st["fall"]) < 0 else mini(int(st["fall"]), cf)
		net_event("bfall", [bid, cf])
		_active_b[bid] = 9.0
		_collapse_kill(bid, cf, owner_uid)
		if radio and radio.has_method("on_town"):
			radio.on_town("collapse", pos)


## A floor came down: everybody posted on it and above goes down with it.
func _collapse_kill(bid: int, from_floor: int, owner_uid: int) -> void:
	for gid in garrison.duplicate():
		var g = units.get(int(gid))
		if g and is_instance_valid(g) and g.alive and int(g.get_meta("bld", -1)) == bid and int(g.get_meta("floor", 0)) >= from_floor:
			g.set_meta("last_shot", [g.global_position + Vector3(0, 8, 0), g.global_position, "b_collapse", clock])
			g.take_damage(99999.0, owner_uid, "b_collapse", "collapse")


func _update_buildings(dt: float) -> void:
	if not _city_script():
		_active_b.clear()
		return
	for bid in _active_b.keys():
		_active_b[bid] = float(_active_b[bid]) - dt
		var e: Dictionary = _blds[bid]
		var ev: Array = _city.update(e["node"], dt)
		for x in ev:
			if typeof(x) != TYPE_DICTIONARY:
				continue
			var p: Vector3 = x.get("p", Vector3.ZERO)
			match str(x.get("e", "")):
				"dust":
					if fx:
						fx.impact(p, Vector3.UP, "concrete", 3.5)
						if fx.has_method("shockwave"):
							fx.shockwave(p, 9.0, "dirt")
					shake_at(p, 1.5)
				"rumble":
					Sfx.play3d("rock_smash" if Sfx.names().has("rock_smash") else "explosion_big", p, 6.0)
					shake_at(p, 4.0)
			_active_b[bid] = maxf(float(_active_b[bid]), 1.0)
		if float(_active_b[bid]) <= 0.0:
			_active_b.erase(bid)


func _town_state_pack() -> Dictionary:
	var out := {}
	for bid in _town_state:
		var st: Dictionary = _town_state[bid]
		out[int(bid)] = [st["broken"], int(st["fall"]), int(town_hold.get(bid, 0))]
	return out


@rpc("authority", "call_remote", "reliable")
func _rpc_town(state: Dictionary) -> void:
	if not is_inside_tree():
		return          # this battle is over (see Net.go_to)
	if host or typeof(state) != TYPE_DICTIONARY or state.size() > 200:
		return
	for k in state:
		var bid := int(k)
		var v = state[k]
		if not _blds.has(bid) or typeof(v) != TYPE_ARRAY or (v as Array).size() != 3:
			continue
		town_hold[bid] = clampi(int(v[2]), 0, 50)
		if _city_script() and _blds[bid]["city"]:
			# straight to how it looks now: no flying debris, no replayed collapses
			if typeof(v[0]) == TYPE_PACKED_INT32_ARRAY and (v[0] as PackedInt32Array).size() > 0 and (v[0] as PackedInt32Array).size() < 2000:
				_city.break_panels(_blds[bid]["node"], v[0], true)
			if int(v[1]) >= 0:
				_city.collapse(_blds[bid]["node"], clampi(int(v[1]), 0, 20), true)
				_active_b[bid] = 1.0


# ---------------------------------------------------------------- last-ditch moves: ramming, last stand, wrecks, satchels
## Vehicle `v` crashed into enemy `o` and lost `share` of its health (vehicle.gd _ram, called for both of them).
## A person's jet bounced off the ground (vehicle._jet_bounce): tell its pilot.
func jet_bounced(v: Node, frac: float) -> void:
	if int(v.owner_peer) != 0:
		_tell(int(v.owner_peer), "BOUNCED OFF THE GROUND! -%d%% health. SPACE climbs." % int(frac * 100.0))
	if v == my_unit():
		cam_rig.pitch = maxf(cam_rig.pitch, 0.3)
		Sfx.play2d("impact_metal", -2.0)
		hud.tip("bounce", "Your jet BOUNCED off the ground and lost some health. Keep it higher: SPACE climbs, SHIFT dives.", 6.0, 90.0)


func rammed(v: Node, o: Node, share: float, closing: float, p: Vector3) -> void:
	if int(v.uid) < int(o.uid) and closing > 4.0:
		var size := clampf(closing / 10.0, 0.4, 2.0)
		_boom_fx(p, size, BOOM_RAM)       # one crunch per crash
		net_event("boom", [p, size, BOOM_RAM])
	var pct := int(round(share * 100.0))
	if Settings.has_arg("probe"):
		print("RAM %s %s (%.0f t) hit by %s %s (%.0f t) closing=%.1f m/s lost=%d%%" % [v.pname, v.kind, float(v.mass) / 1000.0, o.pname, o.kind, float(o.mass) / 1000.0, closing, pct])
	if pct < 1:
		return
	var vn := str(v.data.get("name", "vehicle")).to_upper()
	if int(v.owner_peer) != 0:
		_tell(int(v.owner_peer), "RAMMED! You lost %d%% of your health" % pct)
	if int(o.owner_peer) != 0:
		_tell(int(o.owner_peer), "YOU RAMMED THE %s! It lost %d%%" % [vn, pct])
	if v == my_unit() or o == my_unit():
		hud.tip("ram", "RAMMING: the heavier vehicle wins. A tank crushes a jeep, but ramming hurts you too.", 5.0, 120.0)


## LAST STAND (vehicle.gd: B, then B again; bots: badly damaged and surrounded) and the jets' ATTACK DIVE (`hit` =
## what it flew into): it blows itself up, badly hurting enemies close by. Its driver gets the credit for what the
## blast destroys, and it costs the vehicle and one of the team's lives, so one for one never wins a battle.
func last_stand(v: Node, hit = null, at := Vector3.INF) -> void:
	if not host or not v.alive:
		return
	var jet: bool = v.is_jet()
	var person: bool = v.bot == null
	var bl: Array = GD.last_stand_blast(float(v.mass), v.air)
	var p: Vector3 = at if at != Vector3.INF else v.global_position + Vector3(0, float(v.data["box_y"]), 0)
	if hit == null and person:
		# "get close and press B": the enemy vehicle right next to it goes with it (one for one)
		var best := GD.TOUCHING
		for u in units_near(p, 40.0):
			if u.alive and int(u.team) != int(v.team) and u.is_vehicle and u.get("is_monster") != true:
				var gap: float = u.global_position.distance_to(v.global_position) - ((u.data["box"] as Vector3).length() + (v.data["box"] as Vector3).length()) * 0.35
				if gap < best:
					best = gap
					hit = u
	var near: Array = []
	for u in units_near(p, float(bl[0]) + 30.0):
		if u.alive and int(u.team) != int(v.team):
			near.append(u)
	blast_from = Vector3.INF
	var direct: Node = v
	if hit != null and is_instance_valid(hit) and hit.has_method("take_damage") and hit.get("alive") == true and int(hit.team) != int(v.team) and hit.get("is_monster") != true:
		direct = hit
		hit.set_meta("last_shot", [p, hit.global_position, "last_stand", clock])
		hit.take_damage(GD.DIVE_HIT if not hit.has_meta("boss") else GD.DIVE_HIT_BOSS, int(v.uid), "last_stand", "blast")
	blast(p, float(bl[0]), float(bl[1]), int(v.uid), "last_stand", int(v.team), direct, true, true, person)
	var took := 0
	for u in near:
		if is_instance_valid(u) and not u.alive:
			took += 1
	if Settings.has_arg("probe"):
		print("LASTSTAND %s %s r=%.1f dmg=%.0f hit=%s took=%d of %d near" % [v.pname, v.kind, float(bl[0]), float(bl[1]), str(hit.get("kind")) if hit != null and is_instance_valid(hit) and hit.get("kind") != null else ("ground" if jet else "-"), took, near.size()])
	if int(v.owner_peer) != 0:
		_tell(int(v.owner_peer), "%s! It took %s with it" % ["ATTACK DIVE" if jet else "LAST STAND", "%d %s" % [took, "enemy" if took == 1 else "enemies"]] if took > 0 else "%s! It destroyed nobody" % ("ATTACK DIVE" if jet else "LAST STAND"))
	if jet:
		v.set_meta("crashed", true)          # it's gone in one blast: no second one when the pieces land
	_boom_fx(p, float(bl[0]), BOOM_LAST_STAND)
	net_event("boom", [p, float(bl[0]), BOOM_LAST_STAND])
	unit_killed(v, int(v.uid), "last_stand", "last_stand")
	if v.air:
		v.linear_velocity *= 0.1          # what's left of it falls here, it doesn't fly on


## A destroyed vehicle's wreck cooks off (0.6 s after it was destroyed): enemies of its team right next to it
## get hurt, and the credit goes to whoever was driving it.
func _wreck_blast(u: Node, big: bool) -> void:
	if not is_inside_tree() or not host or u == null or not is_instance_valid(u):
		return
	var bl: Array = GD.wreck_blast(float(u.mass), big)
	var p: Vector3 = u.global_position + Vector3(0, float(u.data["box_y"]), 0)
	if Settings.has_arg("probe"):
		var near := 0
		for o in units_near(p, float(bl[0]) + 4.0):
			if o.alive and int(o.team) != int(u.team):
				near += 1
		print("WRECKBLAST %s %s big=%s r=%.1f dmg=%.0f enemies_near=%d" % [u.pname, u.kind, str(big), float(bl[0]), float(bl[1]), near])
	blast_from = Vector3.INF
	blast(p, float(bl[0]), float(bl[1]), int(u.uid), "wreck", int(u.team), u, false, not u.air)
	_boom_fx(p, 2.0, BOOM_WRECK)
	net_event("boom", [p, 2.0, BOOM_WRECK])


## A falling aircraft wreck hit the ground (vehicle.gd _wreck_step): its crash hurts enemies where it lands.
func wreck_crashed(v: Node, p: Vector3) -> void:
	if not host:
		return
	var bl: Array = GD.wreck_blast(float(v.mass), true)
	blast_from = Vector3.INF
	blast(p, float(bl[0]), float(bl[1]), int(v.uid), "wreck", int(v.team), v, false, false)


## What a "boom" looks and sounds like (the host, and friends through the "boom" event).
func _boom_fx(p: Vector3, size: float, kind: int) -> void:
	var surf: String = terrain.surface_at(p) if terrain else "dirt"
	match kind:
		BOOM_SATCHEL:
			if fx:
				fx.explosion(p, Vector3.UP, 2.4, "he", surf)
				fx.scorch(p, Vector3.UP, 1.4)
			Sfx.play3d("explosion", p)
			shake_at(p, 2.4)
		BOOM_LAST_STAND:
			if fx:
				fx.explosion(p + Vector3(0, 1.5, 0), Vector3.UP, 6.0, "he", surf)
				if fx.has_method("shockwave"):
					fx.shockwave(p, size, surf)
				fx.scorch(p, Vector3.UP, 4.0)
			Sfx.play3d("explosion_big", p)
			shake_at(p, 6.0)
		BOOM_RAM:
			if fx:
				fx.impact(p, Vector3.UP, "metal", size)
				fx.impact(p, Vector3.UP, "dirt", size * 0.8)
			Sfx.play3d("armor_hit", p, 0.0, 0.7)
			Sfx.play3d("debris", p, -2.0)
			shake_at(p, size)
		BOOM_WRECK:
			if fx:
				fx.explosion(p, Vector3.UP, 2.2, "he", surf)
			Sfx.play3d("explosion", p, -2.0)
			shake_at(p, 2.0)
			var mu := my_unit()
			if mu and mu.alive and mu.global_position.distance_to(p) < 30.0:
				hud.tip("wreck", "WRECKS EXPLODE! A destroyed vehicle blows up a moment later: keep away from burning wrecks.", 5.0, 300.0)


func has_satchel(owner_uid: int) -> bool:
	return _satchel_of(owner_uid) != 0


## Where `owner_uid`'s satchel charge is (Vector3.INF if it has none out).
func satchel_pos(owner_uid: int) -> Vector3:
	var id := _satchel_of(owner_uid)
	if id == 0:
		return Vector3.INF
	var n = satchels[id]["node"]
	return n.global_position if n and is_instance_valid(n) else satchels[id]["pos"]


func satchel_age(owner_uid: int) -> float:
	var id := _satchel_of(owner_uid)
	return float(satchels[id]["t"]) if id != 0 else 0.0


func _satchel_of(owner_uid: int) -> int:
	for id in satchels:
		if int(satchels[id]["owner"]) == owner_uid:
			return int(id)
	return 0


## A thrown satchel charge landed (ballistics.gd, host): it sticks to a vehicle, a wall or the ground.
func satchel_landed(s: Dictionary, pos: Vector3, normal: Vector3, collider: Object) -> void:
	var ou = units.get(int(s["owner"]))
	if ou == null or not is_instance_valid(ou) or not ou.alive or has_satchel(int(s["owner"])):
		return
	var on := 0
	var where := pos
	var n := normal
	if collider and collider.has_method("take_damage"):
		if collider.is_vehicle:
			on = int(collider.uid)
		else:
			where = Vector3(pos.x, terrain.height_at(pos.x, pos.z), pos.z)     # a soldier: it drops at their feet
			n = Vector3.UP
	var id := _satchel_next
	_satchel_next += 1
	_place_satchel(id, int(s["owner"]), int(s["team"]), where, n, on, float(s["dmg_mul"]))
	if Settings.has_arg("probe"):
		print("SATCHEL %s placed on=%s at %s" % [ou.pname, str(units[on].kind) if on != 0 and units.has(on) else "-", str(where.snapped(Vector3(0.1, 0.1, 0.1)))])
	net_event("satchel", [id, int(s["owner"]), int(s["team"]), where, n, on])
	if int(ou.owner_peer) != 0:
		var tu = units.get(on)
		var stuck := ""
		if tu and is_instance_valid(tu) and tu.alive and int(tu.team) != int(ou.team):
			stuck = " ON THE %s" % str(tu.pname if tu.get("is_monster") == true else tu.data.get("name", "")).to_upper()
		_tell(int(ou.owner_peer), "CHARGE PLACED%s! Run back 9 m, then click again or press B." % stuck)


func satchel_sank(s: Dictionary) -> void:
	var ou = units.get(int(s["owner"]))
	if ou and is_instance_valid(ou) and int(ou.owner_peer) != 0:
		_tell(int(ou.owner_peer), "Your satchel charge sank in the water.")


func _place_satchel(id: int, owner_uid: int, team: int, pos: Vector3, n: Vector3, on: int, mul: float) -> void:
	var node := Node3D.new()
	node.name = "Satchel%d" % id
	var mi := MeshInstance3D.new()
	mi.mesh = BallisticsScript.satchel_mesh()
	node.add_child(mi)
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(1.0, 0.15, 0.1)
	sm.material = lm
	lamp.mesh = sm
	lamp.position = Vector3(0.11, 0.1, 0.0)
	node.add_child(lamp)
	var parent: Node = self
	var u = units.get(on) if on != 0 else null
	if u and is_instance_valid(u):
		parent = u
	parent.add_child(node)
	var up := n.normalized() if n.length() > 0.1 else Vector3.UP
	var side := Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD
	node.global_transform = Transform3D(Basis.looking_at(up.cross(side).normalized(), up), pos + up * 0.08)
	satchels[id] = {"owner": owner_uid, "team": team, "on": on, "node": node, "pos": pos, "t": 0.0, "mul": mul}


func _remove_satchel(id: int, tell: bool) -> void:
	if not satchels.has(id):
		return
	var n = satchels[id]["node"]
	if n and is_instance_valid(n):
		n.queue_free()
	satchels.erase(id)
	if tell:
		net_event("satchel_gone", [id])


## Set off `owner_unit`'s charge (a click with the satchel picked, or B). Stuck on an enemy vehicle it does its full
## damage whatever the armour; it blasts everything around it, and its thrower too if they're still too close.
func satchel_detonate(owner_unit: Node) -> void:
	if not host:
		return
	var id := _satchel_of(int(owner_unit.uid))
	if id == 0:
		return
	var e: Dictionary = satchels[id]
	var p := satchel_pos(int(owner_unit.uid))
	_remove_satchel(id, true)
	var w: Dictionary = GD.weapon("satchel")
	var mul := float(e["mul"])
	var ouid := int(owner_unit.uid)
	var on = units.get(int(e["on"])) if int(e["on"]) != 0 else null
	if on and is_instance_valid(on) and on.alive and int(on.team) != int(e["team"]):
		on.set_meta("last_shot", [p, p, "satchel", clock])
		if on.get("is_monster") == true:
			on.blast_damage(float(w["dmg"]) * mul, ouid, "satchel")
		else:
			on.take_damage(float(w["dmg"]) * mul, ouid, "satchel", "pen")
	else:
		on = null
	blast_from = Vector3.INF
	blast(p, float(w["blast_r"]), float(w["blast_dmg"]) * mul, ouid, "satchel", int(e["team"]), on, true)
	var od: float = owner_unit.global_position.distance_to(p) - 0.4
	if owner_unit.alive and od < float(w["blast_r"]):
		var f := pow(1.0 - maxf(0.0, od) / float(w["blast_r"]), 2.0)
		owner_unit.set_meta("last_shot", [p, p, "satchel", clock])
		owner_unit.take_damage(float(w["blast_dmg"]) * mul * f * (1.0 - float(GD.CLASSES[owner_unit.cls]["armor"]) * 0.5), ouid, "satchel", "blast")
	_boom_fx(p, 2.4, BOOM_SATCHEL)
	net_event("boom", [p, 2.4, BOOM_SATCHEL])
	if Settings.has_arg("probe"):
		print("SATCHEL %s set off: stuck_on=%s thrower_dist=%.1f thrower_hp=%d" % [owner_unit.pname, str(on.kind) if on else "-", od + 0.4, int(owner_unit.hp)])


## Charges: blink their lamps; the host takes away ones whose thrower is gone, or that sat too long.
func _update_satchels(dt: float) -> void:
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.2
	for id in satchels.keys():
		var e: Dictionary = satchels[id]
		e["t"] = float(e["t"]) + dt
		var n = e["node"]
		if n == null or not is_instance_valid(n):
			_remove_satchel(int(id), host)
			continue
		e["pos"] = n.global_position
		var lamp = n.get_node_or_null("Lamp")
		if lamp:
			lamp.visible = blink
		if host:
			var ou = units.get(int(e["owner"]))
			if ou == null or not is_instance_valid(ou) or not ou.alive or float(e["t"]) > 180.0:
				_remove_satchel(int(id), true)
