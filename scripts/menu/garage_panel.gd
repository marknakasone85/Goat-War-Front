extends PanelContainer
## The garage as a window over the battle's end screen: spend coins on upgrades between levels without leaving
## (a Wi-Fi game keeps going). Upgrades count from your next deploy. closed is emitted when DONE is pressed.

signal closed

const GD := preload("res://scripts/data/game_data.gd")

var _sel := "mbt"
var _body: VBoxContainer


func _ready() -> void:
	# centred on the screen, 980 x 600 (smaller windows: it shrinks to fit, the list scrolls)
	var vs := get_viewport().get_visible_rect().size
	var w := minf(980.0, vs.x - 40.0)
	var h := minf(600.0, vs.y - 40.0)
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -w * 0.5
	offset_right = w * 0.5
	offset_top = -h * 0.5
	offset_bottom = h * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.07, 0.97)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(18)
	add_theme_stylebox_override("panel", sb)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	sc.add_child(_body)
	_fill()


func _label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l


func _fill() -> void:
	for c in _body.get_children():
		c.queue_free()
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	_body.add_child(top)
	var title := _label("GARAGE   You have %d coins" % Profile.coins(), 26, Color(1, 0.85, 0.3))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var done := Button.new()
	done.text = "DONE"
	done.custom_minimum_size = Vector2(180, 48)
	done.add_theme_font_size_override("font_size", 22)
	done.pressed.connect(func() -> void:
		closed.emit()
		queue_free())
	top.add_child(done)
	_body.add_child(_label("Pick a vehicle, then buy upgrades. They work from your next deploy, in every battle.", 15, Color(0.8, 0.82, 0.85)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_body.add_child(row)
	var list := GridContainer.new()
	list.columns = 2
	row.add_child(list)
	for id in GD.VEHICLE_ORDER:
		var vid: String = id
		var b := Button.new()
		b.text = str(GD.VEHICLES[id]["name"])
		b.toggle_mode = true
		b.button_pressed = vid == _sel
		b.custom_minimum_size = Vector2(170, 34)
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(func() -> void:
			_sel = vid
			_fill())
		list.add_child(b)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var v: Dictionary = GD.VEHICLES[_sel]
	info.add_child(_label(str(v["name"]), 22, Color(1, 1, 1)))
	info.add_child(_label(str(v["desc"]), 14, Color(0.8, 0.82, 0.85)))
	for k in GD.UPGRADES:
		if not GD.upgrade_fits(k, _sel):
			continue
		var lv := Profile.upgrade_level(_sel, k)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 10)
		info.add_child(r)
		var l := _label("%s  %s\n%s" % [GD.UPGRADES[k]["name"], "*".repeat(lv) + "-".repeat(GD.upgrade_max(k) - lv), GD.UPGRADES[k]["desc"]], 14, Color(0.9, 0.9, 0.9))
		l.custom_minimum_size = Vector2(330, 0)
		r.add_child(l)
		if lv >= GD.upgrade_max(k):
			r.add_child(_label("MAX" if GD.upgrade_max(k) > 1 else "FITTED", 16, Color(0.5, 1, 0.4)))
			continue
		var price: int = GD.upgrade_price(k, lv)
		var kk: String = k
		var bb := Button.new()
		bb.text = "BUY  %d coins" % price
		bb.custom_minimum_size = Vector2(160, 36)
		bb.disabled = Profile.coins() < price
		bb.pressed.connect(func() -> void:
			if Profile.buy_upgrade(_sel, kk):
				Sfx.play2d("ui_buy")
			_fill())
		r.add_child(bb)
