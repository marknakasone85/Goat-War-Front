extends SceneTree
## Dev tool: the README's banner, a band of a screenshot with the game's title on it (needs a window):
##   godot --path . --resolution 1920x720 -s res://scripts/dev/banner.gd -- --in=<shot.jpg> --out=<banner.jpg>
##     [--focus=0.5]  where the band sits in the shot (0 top .. 1 bottom)
##     [--sub=...]    the line under the title

const W := 1920
const H := 720

var _out := ""
var _frames := 0


func _initialize() -> void:
	var src := ""
	var focus := 0.5
	var sub := "16 vs 16  ·  tanks, jets, helicopters and giant monsters  ·  Wi-Fi battles with friends"
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		if kv.size() < 2:
			continue
		match kv[0]:
			"in": src = kv[1]
			"out": _out = kv[1]
			"focus": focus = float(kv[1])
			"sub": sub = kv[1]
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(W, H)
	var img := Image.load_from_file(src)
	if img == null or img.is_empty():
		push_error("banner: can't read " + src)
		quit(1)
		return
	if img.get_width() != W:
		img.resize(W, int(img.get_height() * float(W) / img.get_width()), Image.INTERPOLATE_LANCZOS)
	var y0 := clampi(int(focus * img.get_height() - H * 0.5), 0, maxi(0, img.get_height() - H))
	var band := img.get_region(Rect2i(0, y0, W, mini(H, img.get_height())))
	var pic := TextureRect.new()
	pic.texture = ImageTexture.create_from_image(band)
	pic.size = Vector2(W, H)
	root.add_child(pic)
	# darker towards the bottom left, where the title goes
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.0))
	g.set_color(1, Color(0, 0, 0, 0.78))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.95, 0.0)
	gt.fill_to = Vector2(0.0, 1.25)
	gt.width = 256
	gt.height = 128
	var shade := TextureRect.new()
	shade.texture = gt
	shade.size = Vector2(W, H)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(shade)
	var heavy := SystemFont.new()
	heavy.font_names = PackedStringArray(["Impact", "DIN Condensed", "Arial Black"])
	heavy.font_weight = 800
	var title := Label.new()
	title.text = "JACOB'S WAR FRONT"
	title.add_theme_font_override("font", heavy)
	title.add_theme_font_size_override("font_size", 150)
	title.add_theme_color_override("font_color", Color(1, 0.86, 0.45))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	title.add_theme_constant_override("outline_size", 22)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_x", 6)
	title.add_theme_constant_override("shadow_offset_y", 8)
	title.position = Vector2(70, H - 300)
	root.add_child(title)
	var plain := SystemFont.new()
	plain.font_names = PackedStringArray(["DIN Alternate", "Helvetica Neue", "Arial"])
	plain.font_weight = 700
	var line := Label.new()
	line.text = sub
	line.add_theme_font_override("font", plain)
	line.add_theme_font_size_override("font_size", 38)
	line.add_theme_color_override("font_color", Color(1, 1, 1))
	line.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	line.add_theme_constant_override("outline_size", 10)
	line.position = Vector2(80, H - 112)
	root.add_child(line)


func _process(_dt: float) -> bool:
	_frames += 1
	if _frames == 6:
		var shot := root.get_texture().get_image()
		shot.save_jpg(_out, 0.9)
		print("BANNER %s %dx%d" % [_out, shot.get_width(), shot.get_height()])
		return true
	return false
