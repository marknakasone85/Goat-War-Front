extends SceneTree
## Dev: build every goat sound and write each variant as a .wav to listen to, with its length and peak.
##   godot --headless --path . -s res://scripts/dev/goat_sounds.gd -- --out=<folder>

const NAMES := ["goat_bleat", "goat_baah", "goat_hurt", "goat_death", "goat_horn", "headbutt"]


func _initialize() -> void:
	await process_frame
	var sfx = root.get_node("/root/Sfx")
	var out := "/tmp/goat_sounds"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	# which goat sounds the game will really play: the recordings (sounds/goats/) or the made-in-code ones
	for n in NAMES:
		var st: Array = sfx._streams(n)
		var rec: bool = sfx.RECORDINGS.has(n) and st.size() == (sfx.RECORDINGS[n] as Array).size() and str((st[0] as Resource).resource_path).begins_with("res://sounds/")
		print("PLAYS %s: %d clips, %s" % [n, st.size(), "RECORDED" if rec else "made in code"])
	for n in NAMES:
		var d: Array = sfx.SOUNDS[n]
		for v in int(d[1]):
			var raw: PackedFloat32Array = sfx.raw(n, v)
			var pk := 0.0
			for x in raw:
				pk = maxf(pk, absf(x))
			var wav: AudioStreamWAV = sfx.S.to_wav(raw, int(d[2]))
			var path := "%s/%s_%d.wav" % [out, n, v]
			wav.save_to_wav(path)
			print("%s v%d  %.2f s  peak %.2f  -> %s" % [n, v, raw.size() / float(d[2]), pk, path])
	quit()
