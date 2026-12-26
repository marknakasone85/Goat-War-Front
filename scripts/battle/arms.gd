extends RefCounted
## Weapon state for a vehicle or soldier: magazines, reloads, cooldowns and which muzzle fires next.
## Shared by preload. Only the host (or a game on its own) fires real rounds; Wi-Fi friends see copies.

const GD := preload("res://scripts/data/game_data.gd")

## Goat War Front carries bigger loads (battle.gd sets it before anything spawns): every reserve times this.
static var ammo_mul := 1.0


## A weapon's full reserve (-1 = never runs out: soldiers' guns).
static func full(s: Dictionary) -> int:
	return int(s.get("full", -1))


## One state per weapon slot. Muzzles come from the model: "Muzzle1*" for slot 1 and so on.
static func make_states(ids: Array, model: Node3D, upg: Dictionary) -> Array:
	var out := []
	var guns := int(upg.get("guns", 0))
	for i in range(ids.size()):
		var w: Dictionary = GD.weapon(str(ids[i]))
		var muzzles: Array = []
		if model:
			muzzles = model.find_children("Muzzle%d*" % (i + 1), "", true, false)
			muzzles.sort_custom(func(a, b): return str(a.name) < str(b.name))
		if muzzles.is_empty() and model:
			muzzles = [model]
		var full_load := int(w.get("ammo", -1))
		if full_load > 0:
			full_load = ceili(full_load * ammo_mul)
		out.append({"id": str(ids[i]), "w": w, "mag": int(w.get("mag", 1)), "reserve": full_load, "full": full_load,
			"cool": 0.0, "reload": 0.0, "muzzles": muzzles, "mi": 0,
			"burst": 0, "dmg_mul": 1.0 + 0.1 * guns, "reload_mul": 1.0 / (1.0 + 0.08 * guns), "snd_t": 0.0})
	return out


static func tick(states: Array, dt: float) -> void:
	for s in states:
		s["cool"] = maxf(-0.05, s["cool"] - dt)
		s["snd_t"] = maxf(0.0, s["snd_t"] - dt)
		if s["reload"] > 0.0:
			s["reload"] -= dt
			if s["reload"] <= 0.0:
				s["reload"] = 0.0
				var w: Dictionary = s["w"]
				var want := int(w.get("mag", 1))
				if s["reserve"] < 0:
					s["mag"] = want
				else:
					var take := mini(want, int(s["reserve"]))
					s["mag"] = take
					s["reserve"] = int(s["reserve"]) - take


static func start_reload(s: Dictionary) -> void:
	var w: Dictionary = s["w"]
	if s["reload"] > 0.0 or s["reserve"] == 0 or s["mag"] >= int(w.get("mag", 1)):
		return
	s["reload"] = float(w.get("reload", 1.0)) * float(s["reload_mul"])


## A gun with a "burst" (the gunship's 40 mm): one click fires that many, holding the trigger empties the hopper.
## True while the gun has rounds of a started burst to fire.
static func burst_on(s: Dictionary, trigger: bool) -> bool:
	var b := int((s["w"] as Dictionary).get("burst", 0))
	if b <= 0:
		return trigger
	if s["reload"] > 0.0 or s["mag"] <= 0:
		s["burst"] = 0
		return trigger
	if trigger and int(s["burst"]) <= 0 and s["cool"] <= 0.0:
		s["burst"] = b
	return trigger or int(s["burst"]) > 0


## How many rounds a held trigger fires this frame (fast guns fire several a frame). Uses the ammo.
static func shots_now(s: Dictionary) -> int:
	if s["reload"] > 0.0 or s["cool"] > 0.0:
		return 0
	var w: Dictionary = s["w"]
	if s["mag"] <= 0:
		start_reload(s)
		return 0
	var rof := float(w.get("rof", 1.0))
	var n := 0
	while s["cool"] <= 0.0 and s["mag"] > 0 and n < 6:
		s["cool"] += 1.0 / rof
		s["mag"] -= 1
		s["burst"] = maxi(0, int(s.get("burst", 0)) - 1)
		n += 1
	if s["mag"] <= 0:
		start_reload(s)
	return n


static func next_muzzle(s: Dictionary) -> Node3D:
	var ms: Array = s["muzzles"]
	if ms.is_empty():
		return null
	var m = ms[int(s["mi"]) % ms.size()]
	s["mi"] = int(s["mi"]) + 1
	return m if is_instance_valid(m) else null


## Resupply everything (spawning, or standing at your base).
static func refill(states: Array) -> void:
	for s in states:
		var w: Dictionary = s["w"]
		s["mag"] = int(w.get("mag", 1))
		s["reserve"] = full(s)
		s["reload"] = 0.0


static func is_guided(w: Dictionary) -> bool:
	return str(w.get("kind", "")) in ["atgm", "ir_missile"]


static func is_explosive(w: Dictionary) -> bool:
	return float(w.get("blast_r", 0.0)) > 0.0
