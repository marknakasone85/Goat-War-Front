extends Node
## Dev check: settings survive a save and a reload (godot --headless --path . res://scenes/dev/settings_check.tscn).
## Puts the old settings back afterwards.


func _ready() -> void:
	var keep := FileAccess.get_file_as_string(Settings.SAVE_PATH) if FileAccess.file_exists(Settings.SAVE_PATH) else ""
	Settings.difficulty = "easy"
	Settings.blood = false
	Settings.radio_english = false
	Settings.music_volume = 0.33
	Settings.save()
	Settings.difficulty = "hard"
	Settings.blood = true
	Settings.radio_english = true
	Settings.music_volume = 1.0
	Settings._load()
	var ok: bool = Settings.difficulty == "easy" and Settings.blood == false and Settings.radio_english == false and absf(Settings.music_volume - 0.33) < 0.01
	print("SETTINGS saved+loaded: difficulty=%s blood=%s english=%s music=%.2f -> %s" % [Settings.difficulty, str(Settings.blood), str(Settings.radio_english), Settings.music_volume, "OK" if ok else "FAILED"])
	if keep != "":
		var f := FileAccess.open(Settings.SAVE_PATH, FileAccess.WRITE)
		f.store_string(keep)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.SAVE_PATH))
	Settings._load()
	# the save: Goat War progress (and every other field) must survive a reload, like a restart of the game
	Profile.path = "user://profile_savecheck.json"
	Profile.data = Profile.defaults()
	Profile.data["goats"] = 3
	Profile.data["world_saved"] = true
	Profile.data["coins"] = 1234
	Profile.data["upgrades"] = {"mbt": {"armor": 2}}
	Profile.save()
	Profile.data = {}
	Profile.load_profile()
	var pok: bool = Profile.goat_stage() == 3 and Profile.data.get("world_saved", false) == true and Profile.coins() == 1234 \
		and Profile.upgrade_level("mbt", "armor") == 2
	print("PROFILE saved+reloaded: goats=%d world_saved=%s coins=%d mbt armor=%d -> %s" % [Profile.goat_stage(), str(Profile.data.get("world_saved")), Profile.coins(), Profile.upgrade_level("mbt", "armor"), "OK" if pok else "FAILED"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://profile_savecheck.json"))
	get_tree().quit()
