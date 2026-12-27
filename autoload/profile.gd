extends Node
## This computer's player: name, coins, garage upgrades, campaign progress and favourite picks.
## Saved in user://profile.json (test runs with --profile=X use profile_X.json, so they never touch the real save).

const GD := preload("res://scripts/data/game_data.gd")

var path := "user://profile.json"
var data := {}


func _ready() -> void:
	if Settings.has_arg("profile"):
		path = "user://profile_%s.json" % Settings.arg("profile").validate_filename()
	load_profile()
	if Settings.has_arg("name"):
		data["name"] = Settings.arg("name").substr(0, 16)
	if Settings.has_arg("rich"):
		data["coins"] = 99999


func defaults() -> Dictionary:
	return {"name": "Soldier", "coins": 300, "upgrades": {}, "campaign": 0, "class": "assault", "vehicle": "mbt",
		"kills": 0, "deaths": 0, "wins": 0, "battles": 0, "champion": false,
		"monsters": 0, "monster_hunter": false,
		"goats": 0, "world_saved": false, "goats_v": 2, "intro_seen": false}       # Goat War progress (a key missing here is dropped when loading!)


var _old_goats := false

func load_profile() -> void:
	data = defaults()
	_old_goats = false
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
		var d = _read(path)
		if typeof(d) != TYPE_DICTIONARY:
			d = _read(path + ".bak")          # the save was cut off mid-write (lid closed, battery): the one before it
		if typeof(d) == TYPE_DICTIONARY:
			_old_goats = not d.has("goats_v")
			for k in d:
				if data.has(k) and typeof(d[k]) == typeof(data[k]):
					data[k] = d[k]
				elif data.has(k) and typeof(data[k]) == TYPE_INT and typeof(d[k]) == TYPE_FLOAT:
					data[k] = int(d[k])   # JSON brings every number back as a float
	# 2.1.0 put a new first level (the farm) in front of the others: a save from before it moves one level on, so
	# nobody loses a level they had reached ("goats_v" marks saves that already count the farm)
	if _old_goats and int(data["goats"]) > 0:
		data["goats"] = int(data["goats"]) + 1
	if OS.get_cmdline_user_args().has("--probe"):
		print("PROFILE goats=%d (old save moved on: %s)" % [int(data["goats"]), str(_old_goats and int(data["goats"]) > 0)])
	data["coins"] = maxi(0, int(data["coins"]))
	data["campaign"] = clampi(int(data["campaign"]), 0, GD.FACTIONS.size())
	data["monsters"] = clampi(int(data["monsters"]), 0, GD.MONSTER_STAGES.size())
	data["goats"] = clampi(int(data["goats"]), 0, GD.GOAT_LEVELS.size())
	if not GD.CLASSES.has(str(data["class"])):
		data["class"] = "assault"
	if not GD.VEHICLES.has(str(data["vehicle"])) and str(data["vehicle"]) != "soldier":
		data["vehicle"] = "mbt"


func _read(p: String):
	if not FileAccess.file_exists(p):
		return null
	var f := FileAccess.open(p, FileAccess.READ)
	return JSON.parse_string(f.get_as_text()) if f else null


## Written to a new file first, then swapped in, with the last good save kept as .bak: a save that's cut off
## half-way can never wipe the progress.
func save() -> void:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	if typeof(_read(path + ".tmp")) != TYPE_DICTIONARY:
		return
	if typeof(_read(path)) == TYPE_DICTIONARY:
		DirAccess.remove_absolute(path + ".bak")          # (Windows won't rename onto a file that's there)
		DirAccess.rename_absolute(path, path + ".bak")
	DirAccess.rename_absolute(path + ".tmp", path)


func player_name() -> String:
	return str(data.get("name", "Soldier"))


func coins() -> int:
	return int(data.get("coins", 0))


func add_coins(n: int) -> void:
	data["coins"] = maxi(0, coins() + n)


## Garage level (0..3) of one upgrade on one vehicle.
func upgrade_level(vehicle_id: String, kind: String) -> int:
	var u: Dictionary = data.get("upgrades", {})
	var v = u.get(vehicle_id, {})
	if typeof(v) != TYPE_DICTIONARY:
		return 0
	return clampi(int(v.get(kind, 0)), 0, GD.upgrade_max(kind))


## All three levels of one vehicle, as sent to the host when deploying: {"armor": n, "engine": n, "guns": n}.
func upgrades_for(vehicle_id: String) -> Dictionary:
	var out := {}
	for k in GD.UPGRADES:
		out[k] = upgrade_level(vehicle_id, k)
	return out


func buy_upgrade(vehicle_id: String, kind: String) -> bool:
	var lv := upgrade_level(vehicle_id, kind)
	if lv >= GD.upgrade_max(kind) or not GD.upgrade_fits(kind, vehicle_id):
		return false
	var price: int = GD.upgrade_price(kind, lv)
	if coins() < price:
		return false
	add_coins(-price)
	var u: Dictionary = data.get("upgrades", {})
	if not u.has(vehicle_id) or typeof(u[vehicle_id]) != TYPE_DICTIONARY:
		u[vehicle_id] = {}
	u[vehicle_id][kind] = lv + 1
	data["upgrades"] = u
	save()
	return true


func campaign_stage() -> int:
	return int(data.get("campaign", 0))


## Monster Campaign: how many stages are beaten (the next one to fight).
func monster_stage() -> int:
	return int(data.get("monsters", 0))


func beat_monster(i: int) -> void:
	if i == monster_stage():
		data["monsters"] = i + 1
		if data["monsters"] >= GD.MONSTER_STAGES.size():
			data["monster_hunter"] = true
	save()


## Goat War Front: how many levels are beaten (the next one to play).
func goat_stage() -> int:
	return int(data.get("goats", 0))


func beat_goat(i: int) -> void:
	if i >= goat_stage():
		data["goats"] = i + 1          # (a friend who won it with the host over Wi-Fi gets it too)
	if GD.goat_level(i).get("final", false):
		data["world_saved"] = true          # the whole Goat War campaign is won
	save()


func beat_faction(i: int) -> void:
	if i == campaign_stage():
		data["campaign"] = i + 1
		if data["campaign"] >= GD.FACTIONS.size():
			data["champion"] = true
	save()
