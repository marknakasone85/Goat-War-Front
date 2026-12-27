extends SceneTree
## tools/build_all.sh: godot --headless --path . -s res://scripts/dev/write_licences.gd -- <folder>
## writes GODOT_COPYRIGHT.txt there (what Godot's licence asks us to give people together with the game).

func _init() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	var f := FileAccess.open(dir + "/GODOT_COPYRIGHT.txt", FileAccess.WRITE)
	f.store_string(load("res://scripts/menu/licences.gd").godot())
	f.close()
	quit()
