extends Node
## Dev: how hilly each map is (range, steep ground, deep water, the edge peak). godot --headless --path . res://scenes/dev/map_stats.tscn
const GD := preload("res://scripts/data/game_data.gd")
const T := preload("res://scripts/battle/terrain.gd")
func _ready() -> void:
	for id in (Settings.arg("maps", "valley,dunes,swamp,steppe,atoll,pass,highlands,plateau,london,nyc,moscow,cairo,vegas,tokyo").split(",")):
		var m: Dictionary = GD.town_by_id(id) if id in ["london", "nyc", "moscow", "cairo", "vegas", "tokyo"] else GD.map_by_id(id)
		var t = T.new()
		add_child(t)
		t.build(m)
		var lo := 1e9; var hi := -1e9; var steep := 0; var n := 0; var wet := 0
		var x := -700.0
		while x <= 700.0:
			var z := -700.0
			while z <= 700.0:
				var h: float = t.height_at(x, z)
				lo = minf(lo, h); hi = maxf(hi, h)
				var nn: Vector3 = t.normal_at(x, z)
				if nn.y < cos(deg_to_rad(20.0)): steep += 1
				if h < t.water_level - 1.3: wet += 1
				n += 1
				z += 20.0
			x += 20.0
		var edge := -1e9
		for k in range(-1000, 1001, 50):
			edge = maxf(edge, t.height_at(float(k), 1000.0))
		print("MAP %-9s range=%4.0f m  steep>20deg=%4.1f%%  deep water=%4.1f%%  edge peak=%4.0f m" % [id, hi - lo, 100.0 * steep / n, 100.0 * wet / n, edge])
		t.queue_free()
	get_tree().quit()
