extends RefCounted
## Who made what, and the licences that go with it (2.2.1): the CREDITS AND LICENCES page in the menu, and the text files
## that tools/build_all.sh puts next to the Windows and Linux programs (scripts/dev/write_licences.gd).
## Godot's own licence asks every game made with it to carry its text; so do the free parts Godot is built from. The engine
## itself hands us all of them, so this never goes out of date.

const OURS := "res://LICENSE"          # (packed into the game by include_filter in export_presets.cfg)


## The game itself: our licence, and the goat recordings.
static func ours() -> String:
	var t := FileAccess.get_file_as_string(OURS).strip_edges()
	return "GOAT WAR FRONT\n\n%s\n\nThe goat sounds are cut from \"Herd of goats bleating\" by stephan (Wikimedia Commons), released into the public domain.\nhttps://commons.wikimedia.org/wiki/File:Herd_of_goats_bleating.ogg\n" % t


## Godot Engine and everything inside it.
static func godot() -> String:
	var out := PackedStringArray(["This game is made with Godot Engine (https://godotengine.org), under this licence:\n", Engine.get_license_text().strip_edges(), "",
		"Godot is built from these free parts, with thanks to everybody who made them:\n"])
	for c: Dictionary in Engine.get_copyright_info():
		out.append(str(c["name"]))
		for p: Dictionary in c["parts"]:
			for who: String in p["copyright"]:
				out.append("    (c) " + who)
			out.append("    Licence: " + str(p["license"]))
		out.append("")
	out.append("The licences named above, in full:\n")
	var all: Dictionary = Engine.get_license_info()
	for k: String in all:
		out.append("---------------- %s\n" % k)
		out.append(str(all[k]).strip_edges() + "\n")
	return "\n".join(out)
