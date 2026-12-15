extends RefCounted
## A city's landmarks, built in code (2.0.6, the owner: "London looks nothing like London... just a few landmarks").
##   var n: Node3D = Landmarks.build("clock_tower")
## landmarks_a.gd: London, Moscow, Tokyo. landmarks_b.gd: Las Vegas, New York, Cairo, and street props (bus, phone box).
## Each: origin on the ground in the middle, faces -Z; children "Whole" (the model; "Spin" in a wheel), "Body"
## (StaticBody3D, layer 1), "Rubble" (hidden); metas foot (Vector2), height, title, topple, hp.
## GD.TOWNS lists a city's landmarks and street props; town.gd gives each landmark a block; breakables.gd blows them up.

const A_PATH := "res://scripts/battle/landmarks_a.gd"
const B_PATH := "res://scripts/battle/landmarks_b.gd"


static func build(id: String) -> Node3D:
	for path in [A_PATH, B_PATH]:
		if not ResourceLoader.exists(path):
			continue
		var s = load(path)
		if s == null or not (id in s.ids()):
			continue
		return s.build(id)
	return null


static func ids() -> Array:
	var out := []
	for path in [A_PATH, B_PATH]:
		if ResourceLoader.exists(path):
			var s = load(path)
			if s:
				out.append_array(s.ids())
	return out
