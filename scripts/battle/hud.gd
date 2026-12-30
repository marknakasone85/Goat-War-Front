extends CanvasLayer
## Everything drawn over the battle: crosshairs (where you aim, and where the gun really points while the
## turret catches up), health, weapons and ammo, speed and height, missile locks and warnings, the flags
## and tickets, the minimap, the kill feed, the scoreboard (Tab), the deploy screen, the pause menu (Esc)
## and the end screen.

const GD := preload("res://scripts/data/game_data.gd")

var battle: Node
var draw: Control
var deploy: Control
var pause: Control
var end_panel: Control
var font: Font
var _msgs: Array = []           # [text, time left]
var _feed: Array = []           # [entry, time left]
var _hit_t := 0.0
var _hit_kill := false
var _dmg_t := 0.0
var _dead := false
var _dead_t := 0.0
var _minimap: ImageTexture
var _roster_pl: Array = []
var _roster_bl: Array = []
var _lock_snd_t := 0.0
var _warn_snd_t := 0.0
var _choice := {"team": -1, "cls": "assault", "veh": "mbt", "spawn": -1}
var _team_btns: Array = []
var _cls_btns := {}
var _veh_btns := {}
var _spawn_box: HBoxContainer
var _deploy_btn: Button
var _deploy_info: Label
var _sens: HSlider
var _tip := ""                  # the tip on screen now (explains what just happened or what to do)
var _tip_t := 0.0
var _tip_seen := {}             # tip key -> time it may show again
var _tip_queue: Array = []      # tips waiting their turn
var _stuck_for := 0.0           # how long you've pushed to move without moving
var _kc_printed := -1
var _spotted := {}              # enemy uid -> true while your team can see it (markers and the map)
var _iff_q := PhysicsRayQueryParameters3D.new()
const SLOW_FPS := 28.0           # slower than this for 15 s: a tip says what helps
const MERGE_FROM := 80.0       # metres: enemies on foot nearer than this always have a marker of their own
const MERGE_PX := 24.0          # and further away, markers closer together than this on screen become one
const PANEL_H := 194.0          # the panel at the bottom: name, health, weapons, and how the selected one works
var _tip_check := 0.0
var _last_uid := -1
var _last_slot := -1
var _killed_by := ""
var stand_msg := ""              # what your last stand or attack dive took out ("" = it wasn't one; see own_stand)
var stand_at := -99999
var _win_label: Label
var _killed_label: Label


func setup(b: Node) -> void:
	battle = b
	layer = 10
	font = ThemeDB.fallback_font
	draw = Control.new()
	draw.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	draw.draw.connect(_draw_hud)
	add_child(draw)
	_choice["cls"] = str(Profile.data.get("class", "assault"))
	_choice["veh"] = str(Profile.data.get("vehicle", "mbt"))
	_build_deploy()
	_build_pause()
	_make_minimap()


## The Wi-Fi Goat War: the next level's countdown on the host's end screen (waits while anyone shops).
var _next_cfg: Dictionary = {}
var _next_left := 0.0
var _next_wait := 0.0
var _next_btn: Button = null
var _next_label := ""


## The next Goat War battle: with everyone over Wi-Fi, or on your own.
func _play(cfg: Dictionary) -> void:
	if battle.online:
		Net.play_next(cfg)
	else:
		Engine.time_scale = 1.0
		Net.start_offline(cfg)


## Tests: press a button at the point in a frame where a real click lands, BEFORE the network messages are read
## (a timer fires after them, which hid the crash when a friend's message reached a battle already taken down).
func _press_like_a_person(b: Button) -> void:
	await get_tree().physics_frame
	OS.delay_msec(150)          # a hiccup, so friends' messages are certainly waiting to be read
	if is_instance_valid(b):
		b.pressed.emit()


func _next_tick(dt: float) -> void:
	if _next_cfg.is_empty() or not is_instance_valid(_next_btn):
		return
	if not battle.shoppers.is_empty() and _next_wait < 120.0:
		_next_wait += dt
		_next_btn.text = "%s   (waiting: someone's in the garage)" % _next_label
		return
	_next_left -= dt
	_next_btn.text = "%s   (starts by itself in %d s)" % [_next_label, ceili(maxf(0.0, _next_left))]
	if _next_left <= 0.0:
		var c := _next_cfg
		_next_cfg = {}
		_play(c)


## The coins on the end screen: again after shopping (they used to stay at what you had before you bought).
var _coins_line: Label = null
var _coins_got := 0
var _garage_btn: Button = null

func _refresh_coins() -> void:
	if is_instance_valid(_coins_line):
		_coins_line.text = "Coins earned: %d   (you have %d)" % [_coins_got, Profile.coins()]
	if is_instance_valid(_garage_btn):
		_garage_btn.text = "GARAGE: spend your %d coins on upgrades" % Profile.coins()


## --garage-test: open the garage on the end screen, press the first BUY and DONE, print what the screens say.
func _garage_test() -> void:
	_open_garage()
	var g := get_node("Garage")
	var had := Profile.coins()
	for word in ["BUY", "DONE"]:
		for b in g.find_children("*", "Button", true, false):
			if (b as Button).text.begins_with(word) and not (b as Button).disabled and not b.is_queued_for_deletion():
				(b as Button).pressed.emit()
				break
		await get_tree().process_frame
		if word == "BUY":
			print("GARAGETEST title: ", (g.find_children("*", "Label", true, false)[0] as Label).text)
	var ok: bool = Profile.coins() < had and _coins_line.text.contains("have %d)" % Profile.coins()) and _garage_btn.text.contains(" %d " % Profile.coins())
	print("GARAGETEST had=%d have=%d | %s | %s -> %s" % [had, Profile.coins(), _coins_line.text, _garage_btn.text, "OK" if ok else "FAILED"])


## The garage over the end screen: spend coins between levels without leaving the game.
func _open_garage() -> void:
	if has_node("Garage"):
		return
	var g = load("res://scripts/menu/garage_panel.gd").new()
	g.name = "Garage"
	add_child(g)
	battle.set_shopping(true)
	g.closed.connect(func() -> void:
		battle.set_shopping(false)
		_refresh_coins()
		if end_panel:
			end_panel.visible = true)
	if end_panel:
		end_panel.visible = false


func _process(dt: float) -> void:
	_next_tick(dt)
	for k in _cleared.keys():
		_cleared[k] = float(_cleared[k]) - dt
		if float(_cleared[k]) <= 0.0:
			_cleared.erase(k)
	for m in _msgs:
		m[1] -= dt
	_msgs = _msgs.filter(func(m): return m[1] > 0.0)
	for f in _feed:
		f[1] -= dt
	_feed = _feed.filter(func(f): return f[1] > 0.0)
	for k in _my_kills:
		k[1] -= dt
	_my_kills = _my_kills.filter(func(k): return k[1] > 0.0)
	_hit_t = maxf(0.0, _hit_t - dt)
	_weak_t = maxf(0.0, _weak_t - dt)
	flash_t = maxf(0.0, flash_t - dt * 0.8)
	deploy.modulate.a = 0.0 if battle.cam_rig.cut_on else 1.0          # nobody misses a cutscene because they're choosing a vehicle
	var mu = battle.my_unit()
	if mu and mu.alive and not deploy.visible:
		_update_slow(dt)
		_update_stuck(mu, dt)
	else:
		_stuck_for = 0.0
	_reply_t = maxf(0.0, _reply_t - dt)
	_tip_t = maxf(0.0, _tip_t - dt)
	if _tip_t <= 0.0 and not _tip_queue.is_empty():
		var nx: Array = _tip_queue.pop_front()
		_tip = str(nx[0])
		_tip_t = float(nx[1])
	_tip_check -= dt
	if _tip_check <= 0.0:
		_tip_check = 0.25
		_check_tips()
		_update_spotted()
	_dmg_t = maxf(0.0, _dmg_t - dt)
	if _dead:
		_dead_t += dt / maxf(0.05, Engine.time_scale)       # real seconds, even in slow motion
		var cr: Node = battle.cam_rig
		if Settings.has_arg("probe-killcam") and not cr.kc.is_empty() and int(cr.kc_t * 2.0) != _kc_printed:
			_kc_printed = int(cr.kc_t * 2.0)
			var k0 = cr.killer()
			print("KILLCAM t=%.1f replay=%s shot=%s killer=%s cam=%s time_scale=%.2f" % [cr.kc_t, str(cr.in_replay()), str(cr.kc.get("has_shot", false)),
				(str(k0.pname) + " " + str(k0.kind)) if k0 else "-", str(cr.cam.global_position.snapped(Vector3.ONE)), Engine.time_scale])
		if _dead_t > battle.cam_rig.killcam_length() and not deploy.visible and battle.state == "playing":
			show_deploy()
	if deploy.visible:
		_refresh_deploy()
	_lock_sounds(dt)
	draw.queue_redraw()


func _unhandled_input(e: InputEvent) -> void:
	# skip the killcam
	if _dead and not deploy.visible and battle.state == "playing" and (e.is_action_pressed("up") or e.is_action_pressed("deploy") \
			or (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT)):
		show_deploy()
		get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("help"):
		Settings.show_help = not Settings.show_help
		Settings.save()
		get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("menu"):
		if deploy.visible:
			pause.visible = not pause.visible
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed and not deploy.visible and not pause.visible and not end_panel_visible():
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
	elif e.is_action_pressed("deploy") and deploy.visible and not _deploy_btn.disabled:
		_on_deploy()


## True while keys and mouse should drive your unit (no menu open).
## Test (--esc-test): press Q and Esc like a person and print what the screen does.
func _esc_test() -> void:
	var seq := ["Q", "ESC", "ESC", "Q", "ESC", "ESC"]
	for k in seq:
		await get_tree().create_timer(1.2).timeout
		for down in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = KEY_Q if k == "Q" else KEY_ESCAPE
			ev.physical_keycode = ev.keycode
			ev.pressed = down
			Input.parse_input_event(ev)
		await get_tree().create_timer(0.4).timeout
		var cr: Node = battle.cam_rig
		print("ESCTEST after %s: menu=%s mouse=%d sight_on=%s zoomed=%s fov=%.0f deploy=%s window_mode=%d" % [k, str(pause.visible), Input.mouse_mode, str(cr.sight_on), str(cr.zoomed), cr.cam.fov, str(deploy.visible), get_window().mode])


func playing_input() -> bool:
	return not deploy.visible and not pause.visible and not end_panel_visible() and not battle.cam_rig.cut_on


func end_panel_visible() -> bool:
	return (end_panel != null and end_panel.visible) or has_node("Garage")


# ---------------------------------------------------------------- the deploy screen
## The deploy screen. Never taller than the window: the choices scroll (mouse wheel) when they don't fit, and the
## DEPLOY button stays at the bottom, always on screen (_fit_deploy). In a short or wide window it used to hang
## below the edge or behind the Mac's Dock.
var _deploy_scroll: ScrollContainer
var _deploy_v: VBoxContainer
const DEPLOY_TOP := 10.0
const DEPLOY_BOTTOM := 72.0


func _build_deploy() -> void:
	deploy = PanelContainer.new()
	deploy.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	deploy.custom_minimum_size = Vector2(1180, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.07, 0.88)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	deploy.add_theme_stylebox_override("panel", sb)
	add_child(deploy)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	deploy.add_child(outer)
	_deploy_scroll = ScrollContainer.new()
	_deploy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_deploy_scroll)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	_deploy_scroll.add_child(v)
	_deploy_v = v
	var title := _label("DEPLOY", 34, Color(1, 0.85, 0.4))
	v.add_child(title)
	_deploy_info = _label("", 16, Color(0.8, 0.85, 0.9))
	v.add_child(_deploy_info)
	_killed_label = _label("", 18, Color(1, 0.55, 0.45))
	_killed_label.visible = false
	v.add_child(_killed_label)
	_win_label = _label(_how_to_win(), 16, Color(1, 0.92, 0.65))
	_win_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_win_label.custom_minimum_size = Vector2(1140, 0)
	v.add_child(_win_label)
	# teams
	v.add_child(_label("1. Pick your team", 18, Color(0.9, 0.9, 0.9)))
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 12)
	v.add_child(th)
	for t in range(2):
		var b := Button.new()
		b.custom_minimum_size = Vector2(560, 54)
		b.add_theme_font_size_override("font_size", 20)
		b.toggle_mode = true
		b.pressed.connect(func() -> void: _choice["team"] = t)
		var st := StyleBoxFlat.new()
		st.bg_color = GD.TEAM_COLORS[t].darkened(0.45)
		st.set_corner_radius_all(6)
		b.add_theme_stylebox_override("normal", st)
		var st2 := st.duplicate()
		st2.bg_color = GD.TEAM_COLORS[t]
		b.add_theme_stylebox_override("pressed", st2)
		b.add_theme_stylebox_override("hover", st2)
		th.add_child(b)
		_team_btns.append(b)
	# classes
	v.add_child(_label("2. Pick your soldier (heavier armour = slower)", 18, Color(0.9, 0.9, 0.9)))
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 8)
	v.add_child(ch)
	for id in GD.CLASS_ORDER:
		var c: Dictionary = GD.CLASSES[id]
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(280, 84)
		b.text = "%s\nHealth %d   Armour %d%%   Speed %.1f\n%s" % [c["name"], int(c["hp"]), int(float(c["armor"]) * 100), float(c["speed"]), _wrap(str(c["desc"]), 44)]
		b.add_theme_font_size_override("font_size", 13)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _choice["cls"] = id)
		ch.add_child(b)
		_cls_btns[id] = b
	# vehicles
	v.add_child(_label("3. Pick a vehicle (or go on foot)", 18, Color(0.9, 0.9, 0.9)))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var ids := ["soldier"] + GD.VEHICLE_ORDER
	for id in ids:
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(282, 52)
		b.add_theme_font_size_override("font_size", 13)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _choice["veh"] = id)
		grid.add_child(b)
		_veh_btns[id] = b
	# spawn point
	v.add_child(_label("4. Where (soldiers can start at a flag your team holds)", 18, Color(0.9, 0.9, 0.9)))
	_spawn_box = HBoxContainer.new()
	_spawn_box.add_theme_constant_override("separation", 8)
	v.add_child(_spawn_box)
	_deploy_btn = Button.new()
	_deploy_btn.text = "DEPLOY  (Enter)"
	_deploy_btn.custom_minimum_size = Vector2(0, 56)
	_deploy_btn.clip_text = true
	_deploy_btn.add_theme_font_size_override("font_size", 24)
	_deploy_btn.pressed.connect(_on_deploy)
	outer.add_child(_deploy_btn)
	deploy.visible = false


## Size the deploy screen to the window (see _build_deploy) and keep it in the middle.
func _fit_deploy() -> void:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var cm: Vector2 = _deploy_v.get_combined_minimum_size()
	# DEPLOY_BOTTOM keeps the button clear of the bottom edge: in a Mac's full screen the Dock pops up over it
	# when the mouse reaches the edge, and a window can sit behind the Dock
	var room := vs.y - DEPLOY_TOP - DEPLOY_BOTTOM - 36.0 - 10.0 - _deploy_btn.get_combined_minimum_size().y
	var h := minf(cm.y, maxf(160.0, room))
	var want := Vector2(cm.x + (14.0 if h < cm.y else 0.0), h)      # room for the scroll bar when it shows
	if _deploy_scroll.custom_minimum_size.distance_to(want) > 0.5:
		_deploy_scroll.custom_minimum_size = want
		deploy.reset_size()
	var y := clampf(floorf((vs.y - deploy.size.y) * 0.5), DEPLOY_TOP, maxf(DEPLOY_TOP, vs.y - DEPLOY_BOTTOM - deploy.size.y))
	deploy.position = Vector2(maxf(0.0, floorf((vs.x - deploy.size.x) * 0.5)), y)


func _label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


static func _wrap(t: String, n: int) -> String:
	var out := ""
	var line := ""
	for w in t.split(" "):
		if line.length() + w.length() + 1 > n:
			out += line + "\n"
			line = w
		else:
			line = w if line == "" else line + " " + w
	return out + line


## The Goat War is set up after this screen is built, so every Goat War deploy screen said HOW TO WIN (FORCE ON FORCE):
## no flags... (2.1.6, seen in the owner's photo). battle.gd calls this once the Goat War is there.
func refresh_how_to_win() -> void:
	_win_label.text = _how_to_goat_short() if battle.goat_war else _how_to_win()          # (the long one pushes DEPLOY off the screen)
	if Settings.has_arg("probe-deploy"):
		print("DEPLOYTEXT %d characters: %s" % [_win_label.text.length(), _win_label.text.replace("\n", " / ").substr(0, 900)])


func _how_to_win() -> String:
	if battle.practice:
		return "FLIGHT SCHOOL: no enemies, no clock, nothing to lose. Pick the Fighter Jet, the Attack Jet or a helicopter and practise. The red vehicles are empty targets. Press U if you get stuck; Esc to leave."
	if battle.goat_war:
		return _how_to_goat()
	if battle.monster_stage >= 0:
		return _how_to_beat()
	if battle.assault:
		return _how_to_assault()
	var t := "HOW TO WIN: capture the flags A to E by standing next to them. Holding more flags than the other team drains their tickets, and every soldier or vehicle a team loses costs it one ticket. A team at 0 tickets loses."
	if battle.force:
		t = "HOW TO WIN (FORCE ON FORCE): no flags, a straight fight. Every soldier or vehicle a team loses costs it one ticket (each team has %d). A team at 0 tickets loses. Stay together and destroy the enemy!" % GD.FORCE_TICKETS
	if battle.campaign >= 0:
		t += "\nCAMPAIGN: everyone fights together on Blue against the %s." % GD.faction(battle.campaign)["name"]
	elif battle.together:
		t += "\nTOGETHER: all people are on Blue, against the Red bots."
	else:
		t += "\nFAIR TEAMS: you can't join the team that already has more people."
	t += "\nYour base and the flags your team holds refill ammo. Coins you earn are kept even if you leave."
	return t


func killed_by(who: String, how: String) -> void:
	_killed_by = "Destroyed by %s (%s)" % [who, how] if who != "" else "Destroyed (%s)" % how


func show_deploy() -> void:
	battle.cam_rig.stop_killcam()
	_dead = false
	_killed_label.text = _killed_by
	_killed_label.visible = _killed_by != ""
	_killed_by = ""
	deploy.visible = true
	pause.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _choice["team"] < 0:
		_choice["team"] = 1 if battle.together else battle.my_team()      # everyone together: only one team to pick
	_rebuild_spawns()
	_fit_deploy()


func hide_deploy() -> void:
	deploy.visible = false
	_dead = false
	if not Settings.has_arg("screenshot"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _refresh_deploy() -> void:
	var mt: int = battle.my_team()
	var people := [0, 0]
	var botn := [0, 0]
	if battle.host:
		for pid in battle.players:
			var t := int(battle.players[pid]["team"])
			if t >= 0:
				people[t] += 1
		for b in battle.bots:
			if not b.get("retire", false):
				botn[int(b["team"])] += 1
	else:
		for p in _roster_pl:
			if int(p[1]) >= 0:
				people[int(p[1])] += 1
		for b in _roster_bl:
			botn[int(b[1])] += 1
	for t in range(2):
		var b: Button = _team_btns[t]
		var allowed := true
		if battle.together:
			allowed = t == 1
		elif mt != t:
			allowed = people[t] <= people[1 - t] - (1 if mt == 1 - t else 0)
		b.disabled = not allowed
		b.text = "%s   %d people + %d bots%s" % [battle.team_names[t], people[t], botn[t], "" if allowed else "   (full: too many people)"]
		b.button_pressed = int(_choice["team"]) == t
	if int(_choice["team"]) >= 0 and _team_btns[int(_choice["team"])].disabled:
		_choice["team"] = -1
	for id in _cls_btns:
		_cls_btns[id].button_pressed = _choice["cls"] == id
	for id in _veh_btns:
		var b: Button = _veh_btns[id]
		b.button_pressed = _choice["veh"] == id
		if id == "soldier":
			b.text = "ON FOOT\nCapture flags, climb into empty vehicles (E)"
		else:
			var vd: Dictionary = GD.VEHICLES[id]
			var lv := Profile.upgrades_for(id)
			var stars := "Armour %d  Engine %d  Firepower %d" % [int(lv["armor"]), int(lv["engine"]), int(lv["guns"])]
			var free: bool = battle.air_slot_free(maxi(0, int(_choice["team"])), id, true) if battle.host else true
			b.disabled = not free
			b.text = "%s%s\n%s" % [vd["name"], "" if free else "  (team limit)", stars]
	if _veh_btns.has(_choice["veh"]) and _veh_btns[_choice["veh"]].disabled:
		_choice["veh"] = "soldier"
	var mapname := str(battle.map.get("name", ""))
	_deploy_info.text = "%s   %s vs %s   Tickets %d : %d   Coins %d" % [mapname, battle.team_names[0], battle.team_names[1], int(battle.tickets[0]), int(battle.tickets[1]), Profile.coins()]
	# the button itself says why you can't deploy (messages are drawn behind this screen)
	var quiet: int = battle.host_quiet()
	_deploy_btn.disabled = int(_choice["team"]) < 0 or quiet > 0
	if quiet == 1:
		_deploy_btn.text = "GETTING THE BATTLE READY...   (waiting for the host)"
	elif quiet == 2:
		_deploy_btn.text = "WAITING FOR THE HOST'S COMPUTER..."
	elif int(_choice["team"]) < 0:
		_deploy_btn.text = "PICK YOUR TEAM FIRST  (number 1, at the top)"
	elif _reply_t > 0.0:
		_deploy_btn.text = _reply
	else:
		_deploy_btn.text = "DEPLOY  (Enter)"
	if _spawn_box.get_child_count() != _spawn_count():
		_rebuild_spawns()
	for b in _spawn_box.get_children():
		b.button_pressed = int(b.get_meta("spawn")) == int(_choice["spawn"])
		b.disabled = _choice["veh"] != "soldier" and int(b.get_meta("spawn")) >= 0
	_fit_deploy()
	if Settings.has_arg("probe-deploy") and battle.clock >= _hud_probe_t:
		_hud_probe_t = battle.clock + 2.0
		var br := _deploy_btn.get_global_rect()
		var vr := get_viewport().get_visible_rect()
		print("DEPLOYUI says='%s' window=%s visible=%s panel=%s button=%s button_on_screen=%s content=%.0f scroll=%.0f" % [_deploy_btn.text, str(get_window().size), str(vr.size.round()),
			str(Rect2(deploy.position, deploy.size)), str(Rect2(br.position.round(), br.size.round())), str(vr.encloses(br)), _deploy_v.get_combined_minimum_size().y, _deploy_scroll.size.y])


func _spawn_count() -> int:
	var n := 1
	for i in range(battle.flag_owner.size()):
		if int(battle.flag_owner[i]) == int(_choice["team"]) and int(_choice["team"]) >= 0:
			n += 1
	return n


func _rebuild_spawns() -> void:
	for c in _spawn_box.get_children():
		c.queue_free()
		_spawn_box.remove_child(c)
	var opts := [[-1, "BASE"]]
	for i in range(battle.flag_owner.size()):
		if int(battle.flag_owner[i]) == int(_choice["team"]) and int(_choice["team"]) >= 0:
			opts.append([i, "FLAG " + "ABCDE"[i]])
	for o in opts:
		var b := Button.new()
		b.toggle_mode = true
		b.text = o[1]
		b.custom_minimum_size = Vector2(120, 40)
		b.set_meta("spawn", o[0])
		var idx: int = o[0]
		b.pressed.connect(func() -> void: _choice["spawn"] = idx)
		_spawn_box.add_child(b)
	if int(_choice["spawn"]) >= 0 and int(_choice["spawn"]) < battle.flag_owner.size() and int(battle.flag_owner[int(_choice["spawn"])]) != int(_choice["team"]):
		_choice["spawn"] = -1


func _on_deploy() -> void:
	if int(_choice["team"]) < 0:
		message("Pick a team first.", 2.0)
		return
	Profile.data["class"] = _choice["cls"]
	Profile.data["vehicle"] = _choice["veh"]
	Profile.save()
	Sfx.play2d("ui_click")
	battle.my_slot = 0
	battle.deploy_me(_choice)


func on_my_death(kc: Dictionary = {}) -> void:
	_dead = true
	_dead_t = 0.0
	if not kc.is_empty():
		battle.cam_rig.start_killcam(kc)


# ---------------------------------------------------------------- pause menu
func _build_pause() -> void:
	pause = PanelContainer.new()
	pause.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause.custom_minimum_size = Vector2(420, 0)
	pause.position = Vector2(-210, -170)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.07, 0.92)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	pause.add_theme_stylebox_override("panel", sb)
	add_child(pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pause.add_child(v)
	v.add_child(_label("MENU   (Esc = back to the battle, which goes on)", 22, Color(1, 0.85, 0.4)))
	var resume := Button.new()
	resume.text = "Back to the battle"
	resume.pressed.connect(_toggle_pause)
	if battle.online and battle.host and Net.join_code != "":
		v.add_child(_label("JOIN CODE for friends:  %s" % Net.join_code, 20, Color(1, 0.86, 0.45)))
	v.add_child(resume)
	v.add_child(_label("Mouse speed", 15, Color(0.85, 0.85, 0.85)))
	_sens = HSlider.new()
	_sens.min_value = 0.0006
	_sens.max_value = 0.006
	_sens.step = 0.0001
	_sens.value = Settings.mouse_sensitivity
	_sens.value_changed.connect(func(x: float) -> void:
		Settings.mouse_sensitivity = x
		Settings.save())
	v.add_child(_sens)
	v.add_child(_label("Music", 15, Color(0.85, 0.85, 0.85)))
	var mus := HSlider.new()
	mus.min_value = 0.0
	mus.max_value = 1.0
	mus.step = 0.01
	mus.value = Settings.music_volume
	mus.value_changed.connect(func(x: float) -> void:
		Settings.music_volume = x
		Settings.save()
		if Sfx.has_method("set_music_volume"):
			Sfx.set_music_volume(x))
	v.add_child(mus)
	var help := _label("W A S D drive / walk   Mouse aim   Left click fire   Q or right click: optics on / off   Z zoom\n1 2 3 or mouse wheel weapons   E get in / out   Space / Shift up / down (helicopter)\nF flares   R reload   Tab scores", 13, Color(0.75, 0.8, 0.85))
	v.add_child(help)
	var guide := Button.new()
	guide.text = "Weapons guide: how every weapon works"
	guide.pressed.connect(func() -> void:
		_guide.visible = not _guide.visible)
	v.add_child(guide)
	var leave := Button.new()
	leave.text = "BACK TO THE MAIN MENU (leave the battle)"
	if battle.online and battle.host:
		leave.text = "End the battle: everyone back to the lobby"
	elif battle.online:
		leave.text = "Leave the Wi-Fi game"
	leave.pressed.connect(func() -> void:
		# in a Wi-Fi game, a second click to be sure (kids click everything)
		if battle.online and not leave.has_meta("sure"):
			leave.set_meta("sure", true)
			leave.text = "Sure? Click again" + (": everyone goes back to the lobby" if battle.host else ": you'll have to join again")
			var back := "End the battle: everyone back to the lobby" if battle.host else "Leave the Wi-Fi game"
			get_tree().create_timer(4.0).timeout.connect(func() -> void:      # (touches only the button: the HUD may be gone)
				if is_instance_valid(leave):
					leave.remove_meta("sure")
					leave.text = back)
			return
		battle.leave())
	v.add_child(leave)
	pause.visible = false
	_build_guide()


## The Weapons guide panel (from the Esc menu): the four ways weapons aim, then your weapons right now.
var _guide: PanelContainer
var _guide_text: Label


func _build_guide() -> void:
	_guide = PanelContainer.new()
	_guide.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_guide.custom_minimum_size = Vector2(1100, 700)
	_guide.position = Vector2(-550, -350)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.06, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(20)
	_guide.add_theme_stylebox_override("panel", sb)
	add_child(_guide)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(1060, 610)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_guide.add_child(v)
	v.add_child(_label("WEAPONS GUIDE", 28, Color(1, 0.85, 0.4)))
	v.add_child(scroll)
	_guide_text = Label.new()
	_guide_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_guide_text.custom_minimum_size = Vector2(1040, 0)
	_guide_text.add_theme_font_size_override("font_size", 16)
	scroll.add_child(_guide_text)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func() -> void: _guide.visible = false)
	v.add_child(close)
	_guide.visible = false
	_guide.visibility_changed.connect(func() -> void:
		if _guide.visible:
			_guide_text.text = guide_text(battle.my_unit()))


## The guide's words (the menu's Weapons page uses the same).
static func guide_text(u) -> String:
	var t := ""
	if u and is_instance_valid(u):
		var nm := str(u.data.get("name", "")) if u.is_vehicle else str(GD.CLASSES[u.cls]["name"])
		t += "YOUR WEAPONS NOW (%s)\n" % nm
		for i in range(u.weapons.size()):
			var wid := str(u.weapons[i]["id"])
			t += "  %d  %s: %s  Good against: %s.\n" % [i + 1, str(GD.weapon(wid).get("name", wid)), str(GD.WEAPON_HOW.get(wid, "")), str(GD.WEAPON_GOOD.get(wid, ""))]
		t += "\n"
	for k in GD.WEAPON_KINDS:
		t += "%s\n  %s\n\n" % [k[0], k[1]]
	return t


func _toggle_pause() -> void:
	_guide.visible = false
	pause.visible = not pause.visible
	# 2.1.3 (the owner: "when I hit escape, it just zooms in"): Esc in the gunner's sight opened the menu, and the
	# next Esc threw you straight back into the zoomed sight. Opening the menu now puts the sight away.
	if pause.visible and battle.cam_rig:
		battle.cam_rig.sight_on = false
	# (the end screen and the garage need the mouse too: Esc there used to hide it)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause.visible or end_panel_visible() or deploy.visible else Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------- the end
func show_end(w: int, won: bool, coins: int) -> void:
	battle.cam_rig.end_cut()
	deploy.visible = false
	pause.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	end_panel = PanelContainer.new()
	end_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	end_panel.custom_minimum_size = Vector2(620, 0)
	end_panel.position = Vector2(-310, -180)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.06, 0.94)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(24)
	end_panel.add_theme_stylebox_override("panel", sb)
	add_child(end_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	end_panel.add_child(v)
	v.add_child(_label("VICTORY!" if won else "DEFEAT", 52, Color(1, 0.85, 0.3) if won else Color(0.9, 0.35, 0.3)))
	v.add_child(_label("YOUR KILLS: %d this battle, %d since you started playing" % [battle_kills, Net.session_kills], 20, Color(1.0, 0.82, 0.25)))
	if battle.goat_war:
		var place := str(battle.goat_war.level.get("place", "the valley"))
		if won:
			v.add_child(_label("%s IS FREE! %s" % [place.to_upper(), "The goats are just goats again." if battle.goat_war.level.get("final", false) else "The goats are on the run."], 24, Color(0.55, 1.0, 0.4)))
		else:
			v.add_child(_label("The goats still hold %s... for now. Try again!" % place, 22, Color(1, 0.7, 0.5)))
		v.add_child(_label("Hostages freed: %d of %d" % [battle.goat_war.freed, battle.goat_war.total], 20, Color(0.75, 0.9, 1)))
	elif battle.monster_stage < 0 and not battle.assault:
		v.add_child(_label("%s wins the battle." % battle.team_names[w], 22, GD.TEAM_COLORS[w].lightened(0.3)))
	if battle.assault:
		var at := "You took the town! Every building is clear." if won else "The defenders held the town. Tip: tank shells and rockets bring buildings down on them!"
		v.add_child(_label(at, 20, Color(1, 0.9, 0.6)))
	if battle.monster_stage >= 0:
		var st: Dictionary = GD.monster_stage(battle.monster_stage)
		var mt2 := ""
		if won:
			mt2 = "You beat %s!" % str(st["name"]).to_upper()
			var nx: int = battle.monster_stage + 1
			if nx >= GD.MONSTER_STAGES.size():
				# a small ending for the Monster Hunt (2.1.0)
				mt2 += "\nYOU BEAT EVERY MONSTER! MONSTER HUNTERS!"
				mt2 += "\n\nThunderback, Scorchjaw, the Burrower, Duskwing, Old Granite: every one of the monsters that was\nhurting the world is down. The towns are rebuilding, the roads are open, and nobody\nhas to look at the hills in fear any more. The world thanks its MONSTER HUNTERS!"
			else:
				mt2 += "\nNext monster: %s" % GD.monster_stage(nx)["name"]
		else:
			mt2 = "%s won this time. Try again: read HOW TO BEAT IT on the deploy screen!" % str(st["name"])
		v.add_child(_label(mt2, 20, Color(1, 0.9, 0.6)))
	if battle.campaign >= 0 and won:
		var nxt: int = battle.campaign + 1
		var t := "You beat the %s!" % GD.faction(battle.campaign)["name"]
		if nxt >= GD.FACTIONS.size():
			t += "\nYOU WON THE TOURNAMENT! CHAMPIONS!"
		else:
			t += "\nNext in the tournament: %s" % GD.faction(nxt)["name"]
		v.add_child(_label(t, 20, Color(1, 0.9, 0.6)))
	_coins_line = _label("", 20, Color(1, 0.85, 0.35))
	_coins_got = coins
	v.add_child(_coins_line)
	_refresh_coins()
	if won and battle.goat_war and battle.goat_war.level.get("final", false):
		v.add_child(_label("YOU FREED THE WORLD FROM THE GOAT WORLD ORDER!", 24, Color(0.55, 1.0, 0.4)))
		if not battle.online:
			var eb := Button.new()
			eb.text = "WATCH THE ENDING"
			eb.custom_minimum_size = Vector2(0, 56)
			eb.add_theme_font_size_override("font_size", 24)
			eb.pressed.connect(func() -> void: battle.leave("res://scenes/ending.tscn"))
			v.add_child(eb)
			var bt: Node = battle
			get_tree().create_timer(15.0).timeout.connect(func() -> void:
				if is_instance_valid(bt) and bt.is_inside_tree():
					bt.leave("res://scenes/ending.tscn"))      # it rolls by itself after 15 s
	var b := Button.new()
	b.text = "Continue"
	b.custom_minimum_size = Vector2(0, 50)
	b.add_theme_font_size_override("font_size", 22)
	var final_won: bool = won and battle.goat_war != null and battle.goat_war.level.get("final", false)
	var goat_on: bool = battle.goat_war != null and not final_won
	if battle.online and not battle.host:
		# a friend stays in the Wi-Fi game: the host takes everyone on together (or it happens by itself)
		b.text = ("Next: the host starts the %s for everyone..." % ("NEXT LEVEL" if won else "same level again")) if goat_on else "Waiting for the host... (everyone goes back to the lobby together)"
		b.disabled = true
		if goat_on:
			v.add_child(b)
			var fg := Button.new()
			_garage_btn = fg
			_refresh_coins()
			fg.custom_minimum_size = Vector2(0, 46)
			fg.add_theme_font_size_override("font_size", 18)
			fg.pressed.connect(_open_garage)
			v.add_child(fg)
			return
	elif goat_on:
		# the Wi-Fi Goat War campaign: straight on to the next level (or the same one again) with everyone
		var nx: int = int(battle.goat_level) + (1 if won else 0)
		nx = clampi(nx, 0, GD.GOAT_LEVELS.size() - 1)
		var cfg := {"mode": "goat", "level": nx, "difficulty": str(Net.battle_cfg.get("difficulty", "normal")), "map": "valley"}
		var nm := str(GD.goat_level(nx)["name"]).to_upper()
		_next_label = "NEXT LEVEL: %s" % nm if won else "TRY AGAIN: %s" % nm
		b.text = _next_label + "   (starts by itself in 25 s)"
		b.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4))
		b.pressed.connect(func() -> void:
			_next_cfg = {}
			_play(cfg))
		if battle.online:
			_next_cfg = cfg          # Wi-Fi: it goes on by itself (offline it waits for you)
			_next_left = 25.0
			_next_wait = 0.0
			_next_btn = b
		else:
			b.text = _next_label
		v.add_child(b)
		if Settings.has_arg("next-test"):
			get_tree().create_timer(2.0).timeout.connect(_press_like_a_person.bind(b))     # tests: press NEXT LEVEL
		var gar := Button.new()
		_garage_btn = gar
		_refresh_coins()
		gar.custom_minimum_size = Vector2(0, 46)
		gar.add_theme_font_size_override("font_size", 18)
		gar.pressed.connect(_open_garage)
		v.add_child(gar)
		if Settings.has_arg("garage-test"):
			get_tree().create_timer(3.0).timeout.connect(_garage_test)     # tests: the garage over the end screen
		var lob := Button.new()
		lob.text = "Back to the lobby (everyone)" if battle.online else "Back to the menu"
		lob.custom_minimum_size = Vector2(0, 40)
		lob.pressed.connect(func() -> void: battle.leave())
		v.add_child(lob)
		if Settings.has_arg("menu-test"):
			get_tree().create_timer(2.0).timeout.connect(_press_like_a_person.bind(lob))     # tests: back to the menu
		return
	elif battle.online:
		b.text = ("WATCH THE ENDING (everyone)" if final_won else "BACK TO THE LOBBY (everyone)") + "   (by itself in 30 s)"
		b.pressed.connect(func() -> void: battle.leave("res://scenes/ending.tscn" if final_won else "res://scenes/menu.tscn"))
		var bt2: Node = battle
		get_tree().create_timer(30.0).timeout.connect(func() -> void:
			if is_instance_valid(bt2) and bt2.is_inside_tree():
				bt2.leave("res://scenes/ending.tscn" if final_won else "res://scenes/menu.tscn"))
	else:
		b.pressed.connect(func() -> void: battle.leave())
	v.add_child(b)


# ---------------------------------------------------------------- messages
func message(t: String, secs: float) -> void:
	if t.begins_with("LAST STAND!") or t.begins_with("ATTACK DIVE!"):
		stand_msg = t          # your own: the killcam shows it instead of "destroyed by" yourself
		stand_at = Time.get_ticks_msec()
	_msgs.append([t, secs])
	if _msgs.size() > 4:
		_msgs.pop_front()


## Why the host said no to a deploy: shown on the DEPLOY button for a moment.
var _reply := ""
var _reply_t := 0.0

func deploy_reply(t: String) -> void:
	_reply = t
	_reply_t = 4.0


## YOU got a kill (2.1.6, the owner: "when you get a kill, maybe a text could pop up like, you know, you killed a
## heavy tank": through the smoke you often can't tell). Big, under the crosshair, on top of smoke and optics.
var _my_kills: Array = []           # [text, time left, how many]
var battle_kills := 0               # yours, this battle (Net.session_kills: since the game was opened)

func my_kill(u: Node, how := "") -> void:
	battle_kills += 1
	Net.session_kills += 1
	var t := "ENEMY DOWN"
	if u:
		if u.get("is_monster") == true or u.has_meta("boss"):
			t = "YOU BEAT %s" % str(u.pname).to_upper()
		elif u.is_vehicle:
			t = "YOU DESTROYED: %s" % str(u.data.get("name", "VEHICLE")).to_upper()
		else:
			t = "YOU GOT: %s" % str(GD.CLASSES.get(u.cls, {}).get("name", "SOLDIER")).to_upper()
	if how == "ammo":
		t += "  (AMMO RACK!)"
	if Settings.has_arg("probe"):
		print("MYKILL %s  battle=%d session=%d" % [t, battle_kills, Net.session_kills])
	for k in _my_kills:
		if str(k[0]) == t and float(k[1]) > 0.0:          # the same again: x2, x3
			k[1] = 3.5
			k[2] = int(k[2]) + 1
			return
	_my_kills.append([t, 3.5, 1])
	if _my_kills.size() > 3:
		_my_kills.pop_front()


func _draw_my_kills(sz: Vector2) -> void:
	var y := sz.y * 0.585          # (just above the radio box, under RELOADING)
	for i in range(_my_kills.size() - 1, -1, -1):          # the newest on top
		var k: Array = _my_kills[i]
		var age := 3.5 - float(k[1])
		var a := clampf(float(k[1]) * 2.0, 0.0, 1.0)
		var newest := i == _my_kills.size() - 1
		var fs := (30 if newest else 20) + (int(10.0 * maxf(0.0, 1.0 - age / 0.18)) if newest else 0)          # (it pops)
		var t := str(k[0]) + ("   x%d" % int(k[2]) if int(k[2]) > 1 else "")
		_text_c(t, Vector2(sz.x * 0.5, y), fs, Color(1.0, 0.82, 0.25, a) if newest else Color(1, 0.92, 0.7, a * 0.8))
		y += 28.0


func kill_feed(entry: Array) -> void:
	_feed.append([entry, 7.0])
	if _feed.size() > 6:
		_feed.pop_front()


func hit_marker(damaged: bool) -> void:
	_hit_t = 0.25
	_hit_kill = damaged
	Sfx.play2d("hit_marker", -6.0)
	if not damaged:
		tip("noarmor", "NO DAMAGE! The front armour is thickest. Hit the sides, the back or the ROOF (from above), or use a guided missile.", 4.5, 25.0)


## A hit on a monster's glowing weak spot: a bigger marker, "WEAK SPOT x3" by the crosshair, a higher ping.
func weak_hit() -> void:
	_hit_t = 0.35
	_hit_kill = true
	_weak_t = 0.7
	Sfx.play2d("hit_marker", -3.0, 1.45)
	tip("weakspot", "WEAK SPOT! That's triple damage. Keep hitting the glowing spot!", 4.0, 90.0)


var _weak_t := 0.0


## Show a short tip (once per `again` seconds for the same key). Hidden with H.
## The picture has been jerky for a while: say once what helps.
var _slow_for := 0.0
static var _slow_told := false      # once each time the game is opened

func _update_slow(dt: float) -> void:
	if _slow_told or Engine.time_scale < 0.99 or Settings.fps_limit == 30 or not DisplayServer.window_is_focused():
		return
	# dt can hide a long frame, so count the frames themselves
	_slow_for = _slow_for + dt if Engine.get_frames_per_second() < SLOW_FPS else 0.0
	if _slow_for > 15.0:
		_slow_told = true
		var lower := "" if Settings.quality <= 0 else " Or pick a lower GRAPHICS setting: main menu, SETTINGS (it never changes what you can see)."
		tip("slow", "Is the picture jerky? Close your browser and video calls." + lower, 9.0, 1e9)


func tip(key: String, text: String, secs := 5.0, again := 45.0) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < float(_tip_seen.get(key, 0.0)):
		return
	_tip_seen[key] = now + again
	if _tip_t > 1.0 and _tip != text:
		if _tip_queue.size() < 3:
			_tip_queue.append([text, secs])     # one at a time: this one comes next
		return
	_tip = text
	_tip_t = secs


func damaged(share: float) -> void:
	_dmg_t = clampf(_dmg_t + share * 4.0, 0.3, 1.2)


func set_roster(pl: Array, bl: Array) -> void:
	_roster_pl = pl
	_roster_bl = bl


func _lock_sounds(dt: float) -> void:
	_lock_snd_t -= dt
	_warn_snd_t -= dt
	var u = battle.my_unit()
	if u == null or not u.is_vehicle:
		return
	var ls: int = u.lock_state() if battle.host else u.remote_lock_state()
	if ls == 1 and _lock_snd_t <= 0.0:
		_lock_snd_t = 0.25
		Sfx.play2d("locking", -8.0)
	elif ls == 2 and _lock_snd_t <= 0.0:
		_lock_snd_t = 0.6
		Sfx.play2d("lock_tone", -6.0)
	if float(u.armed) > 0.0 and ls == 0 and _lock_snd_t <= 0.0:
		_lock_snd_t = 0.25
		Sfx.play2d("locking", -10.0)          # armed (B), or a jet's autopilot is off
	if u.missile_warn > 0.0 and _warn_snd_t <= 0.0:
		_warn_snd_t = 0.18
		Sfx.play2d("missile_warning", -4.0)


# ---------------------------------------------------------------- drawing
func _draw_hud() -> void:
	var sz := draw.size
	var c := sz * 0.5
	if battle.cam_rig.cut_on:
		_draw_cut(sz)
		return
	if flash_t > 0.0:
		draw.draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 0.97, 0.85, clampf(flash_t, 0.0, 1.0)))
	_draw_top(sz)
	_draw_feed(sz)
	_draw_radio(sz)
	if _dead and not deploy.visible and not battle.cam_rig.kc.is_empty():
		_draw_killcam(sz)
		return
	if not deploy.visible:
		_draw_minimap(sz)
	var u = battle.my_unit()
	if u and u.alive and not deploy.visible:
		_draw_unit(u, sz, c)
	if _dmg_t > 0.0:
		var a := clampf(_dmg_t, 0.0, 1.0) * 0.45
		for i in range(6):
			var w := 30.0 + i * 22.0
			var col := Color(0.8, 0.05, 0.02, a * (1.0 - i / 6.0) * 0.5)
			draw.draw_rect(Rect2(0, 0, w, sz.y), col)
			draw.draw_rect(Rect2(sz.x - w, 0, w, sz.y), col)
	if battle.host_quiet() == 2 and not deploy.visible:
		_text_c("Waiting for the host's computer...", Vector2(c.x, sz.y * 0.22), 24, Color(1, 0.8, 0.5))
	var y := sz.y * 0.28
	for m in _msgs:
		_text_c(str(m[0]), Vector2(c.x, y), 28, Color(1, 0.92, 0.6, minf(1.0, float(m[1]) * 2.0)))
		y += 38.0
	if not deploy.visible:
		_draw_my_kills(sz)
	if Input.is_action_pressed("scoreboard") or battle.state == "ended":
		_draw_scores(sz)
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not deploy.visible and not pause.visible and not end_panel_visible():
		_text_c("Click to play", Vector2(c.x, sz.y * 0.62), 22, Color(1, 1, 1, 0.8))
	if u and u.alive and not deploy.visible:
		if not battle.cam_rig.zoomed or not u.is_vehicle:
			_draw_iff(u, sz)
		else:
			# through the gunner's sight too (2.0.13, the owner: zoomed in "it's not really clear if it's red or blue"):
			# the same red diamonds and blue arrows, inside the lens
			_draw_iff(u, sz, sz.y * 0.44 - 16.0)
		_draw_flag_markers(u, sz)
		_draw_ammo_markers(u, sz)
		if battle.monster_stage >= 0 or not battle.monsters.is_empty():
			_draw_danger(u, sz)          # (a Goat War boss too)
		_draw_mission(u, sz)
		_draw_capture(u, sz)
		if Settings.show_help:
			if not (battle.cam_rig.zoomed and u.is_vehicle):
				_draw_tip(sz)
			_draw_controls_box(u, sz)
		else:
			_text("H: show help", Vector2(sz.x - 130, sz.y - 10), 13, Color(1, 1, 1, 0.5))


## A cutscene (the Goat War finale): black bars, the caption, SPACE to skip, and the comet's white flash.
var cut_caption := ""
var cut_sub := ""
var cut_picture: Texture2D = null      # shown over the whole screen (the flash back to the farm), with white edges like an old memory
var cut_pops: Array = []               # [text, where in the world, seconds since] (BONK!)
var _memory_edge: GradientTexture2D = null
var flash_t := 0.0


func _draw_cut(sz: Vector2) -> void:
	var bar := sz.y * 0.11
	if cut_picture:
		draw.draw_texture_rect(cut_picture, Rect2(Vector2.ZERO, sz), false, Color(1.0, 0.93, 0.8))
		if _memory_edge == null:
			var gr := Gradient.new()
			gr.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
			gr.colors = PackedColorArray([Color(1, 0.97, 0.88, 0.0), Color(1, 0.97, 0.88, 0.0), Color(1, 0.97, 0.88, 0.95)])
			_memory_edge = GradientTexture2D.new()
			_memory_edge.gradient = gr
			_memory_edge.fill = GradientTexture2D.FILL_RADIAL
			_memory_edge.fill_from = Vector2(0.5, 0.5)
			_memory_edge.fill_to = Vector2(1.12, 0.5)
		draw.draw_texture_rect(_memory_edge, Rect2(Vector2.ZERO, sz), false)
	else:
		for p: Array in cut_pops:
			var a: float = p[2]
			if a < 1.1 and battle.cam_rig.in_front(p[1]):
				var k := 1.0 + 0.7 * exp(-a * 9.0) * cos(a * 24.0)
				var at: Vector2 = battle.cam_rig.to_screen(p[1]) - Vector2(0, a * 40.0)
				_text_c(str(p[0]), Vector2(at.x, maxf(at.y, bar + 96.0)), int(clampf(104.0 * k, 20.0, 200.0)), Color(1, 0.9, 0.2, clampf((1.1 - a) * 4.0, 0.0, 1.0)))
	draw.draw_rect(Rect2(0, 0, sz.x, bar), Color(0, 0, 0))
	draw.draw_rect(Rect2(0, sz.y - bar, sz.x, bar), Color(0, 0, 0))
	if cut_caption != "":
		_text_c(cut_caption, Vector2(sz.x * 0.5, sz.y - bar * 0.52), 34, Color(1, 0.86, 0.4))
	if cut_sub != "":
		_text_c(cut_sub, Vector2(sz.x * 0.5, sz.y - bar * 0.16), 18, Color(0.9, 0.93, 1.0))
	_text("SPACE: skip", Vector2(sz.x - 140, bar * 0.6), 14, Color(1, 1, 1, 0.45))
	if flash_t > 0.0:
		draw.draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 0.97, 0.85, clampf(flash_t, 0.0, 1.0)))


func _text(t: String, p: Vector2, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw.draw_string_outline(font, p, t, align, w, size, 4, Color(0, 0, 0, col.a * 0.7))
	draw.draw_string(font, p, t, align, w, size, col)


func _text_c(t: String, p: Vector2, size: int, col: Color) -> void:
	_text(t, Vector2(p.x - 600.0, p.y), size, col, HORIZONTAL_ALIGNMENT_CENTER, 1200.0)


func _draw_top(sz: Vector2) -> void:
	if battle.goat_war:
		_draw_goat_top(sz)
		return
	if battle.monster_stage >= 0:
		_draw_monster_top(sz)
		return
	if battle.assault:
		_draw_assault_top(sz)
		return
	var cx := sz.x * 0.5
	var w := 520.0
	var x0 := cx - w * 0.5
	draw.draw_rect(Rect2(x0 - 6, 8, w + 12, 66), Color(0, 0, 0, 0.35))
	for t in range(2):
		var frac := clampf(float(battle.tickets[t]) / float(GD.TICKETS), 0.0, 1.0)
		var bw := (w * 0.5 - 50.0) * frac
		var col: Color = GD.TEAM_COLORS[t]
		if t == 0:
			draw.draw_rect(Rect2(cx - 50.0 - bw, 16, bw, 14), col)
			_text("%s %d" % [battle.team_names[0], int(battle.tickets[0])], Vector2(x0, 48), 16, col.lightened(0.3))
		else:
			draw.draw_rect(Rect2(cx + 50.0, 16, bw, 14), col)
			_text("%d %s" % [int(battle.tickets[1]), battle.team_names[1]], Vector2(cx, 48), 16, col.lightened(0.3), HORIZONTAL_ALIGNMENT_RIGHT, w * 0.5)
	var mins := int(maxf(0.0, battle.time_limit - battle.clock)) / 60
	var secs := int(maxf(0.0, battle.time_limit - battle.clock)) % 60
	_text_c("%d:%02d" % [mins, secs], Vector2(cx, 30), 16, Color(1, 1, 1))
	var n: int = 0 if battle.force else battle.flag_owner.size()
	if battle.force:
		_text_c("FORCE ON FORCE", Vector2(cx, 72), 15, Color(1, 0.85, 0.4))
	for i in range(n):
		var fx := cx + (i - (n - 1) * 0.5) * 34.0
		var o := int(battle.flag_owner[i])
		var col: Color = Color(0.85, 0.85, 0.85) if o < 0 else GD.TEAM_COLORS[o]
		var p := float(battle.flag_prog[i])
		draw.draw_rect(Rect2(fx - 13, 56, 26, 22), Color(0, 0, 0, 0.5))
		draw.draw_rect(Rect2(fx - 13, 56, 26, 22), col, false, 2.0)
		if absf(p) > 0.02 and absf(p) < 0.999:
			var pc: Color = GD.TEAM_COLORS[1 if p > 0 else 0]
			draw.draw_rect(Rect2(fx - 13, 76, 26.0 * absf(p), 3), pc)
		_text_c("ABCDE"[i], Vector2(fx, 73), 17, col)


func _draw_feed(sz: Vector2) -> void:
	var y := 30.0
	for f in _feed:
		var e: Array = f[0]
		var a := minf(1.0, float(f[1]))
		var killer := str(e[0])
		var kt := int(e[1])
		var txt := "%s  [%s]  %s%s" % [killer if killer != "" else "", str(e[2]), str(e[3]), "  AMMO RACK!" if e[5] else ""]
		var col: Color = GD.TEAM_COLORS[kt].lightened(0.35) if kt >= 0 else Color(0.9, 0.9, 0.9)
		col.a = a
		_text(txt, Vector2(sz.x - 520.0, y), 15, col, HORIZONTAL_ALIGNMENT_RIGHT, 500.0)
		y += 22.0


func _draw_unit(u: Node, sz: Vector2, c: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var zoomed: bool = cr.zoomed
	# where you aim (red-ish on an enemy, a FRIEND label on your own team)
	var col := Color(1, 1, 1, 0.9)
	var au = cr.aim_unit
	if au and is_instance_valid(au) and au.alive and au != u and not (zoomed and u.is_vehicle):
		var friend := int(au.team) == int(u.team)
		var what := str(au.data.get("name", "")) if au.is_vehicle else str(GD.CLASSES[au.cls]["name"])
		if friend:
			col = GD.TEAM_COLORS[int(au.team)].lightened(0.45)
			_text_c("FRIEND: %s (%s): don't shoot" % [str(au.pname), what], Vector2(c.x, c.y - 34), 17, col)
		else:
			col = Color(1, 0.3, 0.25)
			_text_c("ENEMY %s   %d m" % [what.to_upper(), int(cr.aim_dist)], Vector2(c.x, c.y - 34), 18, col)
	var gap := 6.0
	draw.draw_line(c + Vector2(-gap - 10, 0), c + Vector2(-gap, 0), col, 2.0)
	draw.draw_line(c + Vector2(gap, 0), c + Vector2(gap + 10, 0), col, 2.0)
	draw.draw_line(c + Vector2(0, gap), c + Vector2(0, gap + 10), col, 2.0)
	draw.draw_line(c + Vector2(0, -gap - 10), c + Vector2(0, -gap), col, 2.0)
	# where the round would land now (vehicles with a turret), or where the gun points (aircraft guns)
	if u.is_vehicle:
		var gp: Vector3 = u.hit_point(cr.aim)
		if cr.in_front(gp):
			var sp: Vector2 = cr.to_screen(gp)
			var off := sp.distance_to(c)
			var gcol := Color(0.4, 1.0, 0.5, 0.9) if off < 12.0 else Color(1.0, 0.6, 0.2, 0.9)
			draw.draw_arc(sp, 14.0, 0, TAU, 28, gcol, 2.0)
			draw.draw_circle(sp, 2.0, gcol)
		if zoomed and (str(u.data["kind"]) != "jet" or u.data.get("orbit", false)):
			_draw_sight(u, sz, c)
	elif zoomed:
		var w: Dictionary = u.weapons[u.slot]["w"] if u.slot < u.weapons.size() else {}
		if float(w.get("zoom", 0.0)) >= 3.0:
			var r := sz.y * 0.42
			draw.draw_arc(c, r, 0, TAU, 96, Color(0, 0, 0, 1), 6.0)
			draw.draw_rect(Rect2(0, 0, c.x - r, sz.y), Color(0, 0, 0, 0.96))
			draw.draw_rect(Rect2(c.x + r, 0, sz.x - c.x - r, sz.y), Color(0, 0, 0, 0.96))
			draw.draw_line(Vector2(c.x - r, c.y), Vector2(c.x + r, c.y), Color(0, 0, 0, 0.9), 1.5)
			draw.draw_line(Vector2(c.x, c.y - r), Vector2(c.x, c.y + r), Color(0, 0, 0, 0.9), 1.5)
	# a hit
	if _hit_t > 0.0:
		var hc := Color(1, 0.25, 0.2) if _hit_kill else Color(1, 1, 1)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw.draw_line(c + d * 8.0, c + d * 16.0, hc, 2.5)
	if _weak_t > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw.draw_line(c + d * 12.0, c + d * 24.0, Color(1, 0.6, 0.1, minf(1.0, _weak_t * 2.0)), 3.5)
		_text_c("WEAK SPOT x3!", c + Vector2(0, -38), 20, Color(1, 0.65, 0.15, minf(1.0, _weak_t * 2.0)))
	# missile lock
	if u.is_vehicle:
		var ls: int = u.lock_state() if battle.host else u.remote_lock_state()
		if ls > 0:
			var tu = battle.units.get(u.lock_target) if battle.host else null
			var lcol := Color(1, 0.85, 0.2) if ls == 1 else Color(1, 0.2, 0.15)
			if tu and is_instance_valid(tu) and cr.in_front(tu.global_position):
				var tp: Vector2 = cr.to_screen(tu.global_position)
				draw.draw_rect(Rect2(tp - Vector2(22, 22), Vector2(44, 44)), lcol, false, 2.0)
			_text_c("LOCKING..." if ls == 1 else "LOCKED - FIRE!", Vector2(c.x, c.y + 70), 20, lcol)
		if u.missile_warn > 0.0 and fmod(Time.get_ticks_msec() / 1000.0, 0.4) < 0.25:
			_text_c("MISSILE!  PRESS F FOR FLARES", Vector2(c.x, c.y - 90), 30, Color(1, 0.15, 0.1))
	_draw_deep_water(u, c)
	_draw_stuck(u, c)
	_draw_last_stand(u, sz, c)
	_draw_reach(u, c)
	_draw_satchel(u, sz, c)
	_draw_laser(u, c)
	if u.get("oob_t") and float(u.oob_t) > 0.0:
		if u.air:
			_text_c("EDGE OF THE MAP: TURNING BACK TO THE BATTLE", Vector2(c.x, sz.y * 0.36), 30, Color(1, 0.55, 0.2))
		else:
			_text_c("RETURN TO THE BATTLE  %d" % ceili(10.0 - float(u.oob_t)), Vector2(c.x, sz.y * 0.36), 32, Color(1, 0.3, 0.2))
	_draw_bomb_mark(u)
	# the panel at the bottom
	var px := c.x - 280.0
	var py := sz.y - PANEL_H - 12.0
	draw.draw_rect(Rect2(px, py, 560, PANEL_H), Color(0, 0, 0, 0.42))
	var nm := str(u.data.get("name", "")) if u.is_vehicle else str(GD.CLASSES[u.cls]["name"])
	_text(nm, Vector2(px + 12, py + 24), 18, Color(1, 1, 1))
	var hpf: float = clampf(u.hp / u.max_hp, 0.0, 1.0)
	draw.draw_rect(Rect2(px + 12, py + 32, 240, 12), Color(0.2, 0.2, 0.2, 0.8))
	draw.draw_rect(Rect2(px + 12, py + 32, 240 * hpf, 12), Color(0.3, 0.9, 0.35) if hpf > 0.5 else (Color(1, 0.75, 0.2) if hpf > 0.25 else Color(1, 0.25, 0.2)))
	_text("%d" % int(u.hp), Vector2(px + 258, py + 44), 14, Color(1, 1, 1))
	_text("YOUR KILLS: %d" % battle_kills + ("   (session %d)" % Net.session_kills if Net.session_kills > battle_kills else ""), Vector2(px + 308, py + 45), 15, Color(1.0, 0.82, 0.25), HORIZONTAL_ALIGNMENT_RIGHT, 240.0)
	if u.is_vehicle:
		var spd := absf(float(u.speed)) * 3.6
		var line := "%d km/h" % int(spd)
		if u.air:
			var gh: float = battle.terrain.height_at(u.global_position.x, u.global_position.z)
			line += "    height %d m" % int(u.global_position.y - maxf(gh, battle.terrain.water_level))
		if str(u.data["kind"]) == "jet" and not u.data.get("orbit", false):
			line += "    throttle %d%%" % int(100.0 * (u.jet_set - float(u.data["min_speed"])) / (float(u.data["max_speed"]) - float(u.data["min_speed"])))
		_text(line, Vector2(px + 300, py + 24), 15, Color(0.85, 0.9, 1))
	# weapons
	var wy := py + 66.0
	for i in range(u.weapons.size()):
		var s: Dictionary = u.weapons[i]
		var w: Dictionary = s["w"]
		var sel: bool = i == u.slot if not battle.host else i == battle.my_slot
		var ammo := ""
		if str(w.get("kind", "")) == "repair":
			ammo = ""
		elif int(s["reserve"]) < 0:
			ammo = "%d" % int(s["mag"])
		else:
			ammo = "%d / %d" % [int(s["mag"]), int(s["reserve"])]
		var t := "%d  %s  %s" % [i + 1, str(w.get("name", "")), ammo]
		var wc := Color(1, 0.9, 0.4) if sel else Color(0.75, 0.75, 0.75)
		_text(t, Vector2(px + 12, wy + i * 18), 15 if sel else 13, wc)
		if sel and float(s["reload"]) > 0.0:
			var rl := float(w.get("reload", 1.0)) * float(s["reload_mul"])
			var f := 1.0 - float(s["reload"]) / maxf(0.01, rl)
			draw.draw_rect(Rect2(c.x - 40, c.y + 24, 80, 5), Color(0, 0, 0, 0.6))
			draw.draw_rect(Rect2(c.x - 40, c.y + 24, 80 * f, 5), Color(1, 0.85, 0.3))
			_text_c("RELOADING", Vector2(c.x, c.y + 46), 14, Color(1, 0.85, 0.3))
		elif sel and w.has("burst"):
			# the 40 mm's hopper: a pip for every shell in it
			var full_n := int(w.get("mag", 8))
			for k in full_n:
				draw.draw_rect(Rect2(c.x - full_n * 5.0 + k * 10.0 + 2.0, c.y + 24, 6, 12), Color(1, 0.85, 0.3, 0.95) if k < int(s["mag"]) else Color(0, 0, 0, 0.5))
	# how the selected weapon works, always shown (H hides it with the rest of the help)
	if Settings.show_help:
		var sel_w: Dictionary = u.weapons[clampi(u.slot if not battle.host else battle.my_slot, 0, u.weapons.size() - 1)]
		var wid := str(sel_w["id"])
		var how := str(GD.WEAPON_HOW.get(wid, ""))
		var hy: float = py + 66.0 + u.weapons.size() * 18.0 + 6.0
		if how != "":
			var how_lines := _wrap_px("HOW IT WORKS: " + how, 530.0, 14)
			for k in range(mini(2, how_lines.size())):
				_text(str(how_lines[k]), Vector2(px + 12, hy + k * 18.0), 14, Color(0.6, 1.0, 0.65))
			hy += mini(2, how_lines.size()) * 18.0
		if GD.WEAPON_GOOD.has(wid):
			_text("Good against: " + str(GD.WEAPON_GOOD[wid]), Vector2(px + 12, hy), 13, Color(0.75, 0.8, 0.85))
	if float(u.spawn_safe) > 0.0:
		_text_c("PROTECTED: nothing can hurt you until you leave your base or shoot", Vector2(c.x, c.y + 176), 17, Color(0.6, 0.9, 1.0))
	# ammunition: refilling, running low, or empty (and where to get more)
	var sw: Dictionary = u.weapons[clampi(u.slot if not battle.host else battle.my_slot, 0, u.weapons.size() - 1)]
	_ammo_state = ""
	if battle.in_resupply(u):
		for s in u.weapons:
			if int(s.get("full", -1)) > int(s["reserve"]):
				var src: String = battle.resupply.source_for(u) if battle.resupply else ""
				_text_c("RESUPPLYING AMMO" + (" from " + src if src != "" else ""), Vector2(c.x, c.y + 150), 18, Color(0.5, 1, 0.6))
				break
	elif battle.out_of_ammo(sw):
		_ammo_state = "out"
		var ref: Array = battle.resupply.nearest_refill(u)
		var drop := _drop_word(u)
		var go_to := "go to the green %s marker (%d m)" % [str(ref[1]), int(u.global_position.distance_to(ref[0]))]
		_text_c("OUT OF AMMO! " + (drop + "or " + go_to if drop != "" else "G" + go_to.substr(1)), Vector2(c.x, c.y + 150), 20, Color(1, 0.7, 0.3))
		tip("out_of_ammo", "OUT OF AMMO: press G to call an ammo airdrop, or drive to your base, a sector you hold, or one of your armoured cars (they carry ammo).", 6.0, 90.0)
	elif _low_ammo(u):
		_ammo_state = "low"
		var dw := _drop_word(u)
		_text_c("LOW AMMO: " + (dw + "or reload at the green AMMO marker" if dw != "" else "reload at the green AMMO marker"), Vector2(c.x, c.y + 150), 17, Color(1, 0.85, 0.45))
	# a vehicle nobody is in, close by: tell them about E
	if not u.is_vehicle:
		for v in battle.units_near(u.global_position, 12.0):
			if v.is_vehicle and v.alive and v.empty and int(v.team) == int(u.team):
				_text_c("Press E to get in the %s" % v.data["name"], Vector2(c.x, c.y + 120), 20, Color(1, 1, 1))
				break


func _make_minimap() -> void:
	var t: Node = battle.terrain
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var biome := str(t.biome)
	var base := Color(0.33, 0.42, 0.24)
	match biome:
		"desert": base = Color(0.72, 0.6, 0.4)
		"snow": base = Color(0.86, 0.88, 0.92)
		"jungle": base = Color(0.22, 0.36, 0.18)
		"mountains": base = Color(0.4, 0.44, 0.32)
	for zi in range(n):
		for xi in range(n):
			var x := -1024.0 + (xi + 0.5) * 8.0
			var z := -1024.0 + (zi + 0.5) * 8.0
			var h: float = t.height_at(x, z)
			var col := base
			if t.water_level > -50.0 and h < t.water_level:
				col = Color(0.15, 0.3, 0.45).darkened(clampf((t.water_level - h) / 6.0, 0.0, 0.5))
			else:
				var nrm: Vector3 = t.normal_at(x, z)
				var shade := clampf(0.75 + nrm.dot(Vector3(-0.5, 0.7, -0.5).normalized()) * 0.45, 0.4, 1.25)
				col = col.lightened(clampf((h - 40.0) / 400.0, 0.0, 0.4)) * shade
				var sp: Color = t.splat_img.get_pixel(clampi(int((x + 1024.0) / 4.0), 0, 511), clampi(int((z + 1024.0) / 4.0), 0, 511))
				if sp.g > 0.4:
					col = Color(0.55, 0.47, 0.35)
				elif sp.a > 0.5:
					col = col.darkened(0.25)
			img.set_pixel(xi, zi, col)
	_minimap = ImageTexture.create_from_image(img)


func _map_pt(p: Vector3, r: Rect2) -> Vector2:
	var view := 1500.0
	return r.position + Vector2((p.x + view * 0.5) / view, (p.z + view * 0.5) / view) * r.size


func _draw_minimap(sz: Vector2) -> void:
	var r := Rect2(16, sz.y - 300, 284, 284)
	var big := Input.is_action_pressed("map")
	if big:
		r = Rect2(sz.x * 0.5 - 380, sz.y * 0.5 - 380, 760, 760)
	draw.draw_rect(Rect2(r.position.x - 3, r.position.y - 26, r.size.x + 6, r.size.y + 29), Color(0, 0, 0, 0.6))
	_text("MAP" + ("" if big else "   (hold M for a big one)"), r.position + Vector2(4, -8), 15, Color(1, 0.9, 0.6))
	# the minimap shows the middle 1500 m (the battle area)
	var src := Rect2(256.0 * (1.0 - 1500.0 / 2048.0) * 0.5, 256.0 * (1.0 - 1500.0 / 2048.0) * 0.5, 256.0 * 1500.0 / 2048.0, 256.0 * 1500.0 / 2048.0)
	draw.draw_texture_rect_region(_minimap, r, src)
	_text_c("N", Vector2(r.position.x + r.size.x * 0.5, r.position.y + 15), 14, Color(1, 1, 1, 0.85))      # north is up: the radio calls "from the north"
	var mt: int = battle.my_team()
	for i in range(0 if battle.force else battle.terrain.flags.size()):
		var fp := _map_pt(battle.terrain.flags[i], r)
		var o := int(battle.flag_owner[i])
		var col: Color = Color(0.95, 0.95, 0.95) if o < 0 else GD.TEAM_COLORS[o]
		draw.draw_circle(fp, 7.0 if not big else 11.0, Color(0, 0, 0, 0.6))
		_text_c("ABCDE"[i], fp + Vector2(0, 6), 14 if not big else 20, col)
	if battle.assault:
		for bid in battle._blds:
			var bn: Node3D = battle._blds[bid]["node"]
			var bp := _map_pt(bn.global_position, r)
			var held: int = int(battle.town_hold.get(bid, 0))
			var bc := Color(0.95, 0.3, 0.2) if held > 0 else Color(0.35, 0.9, 0.4, 0.8)
			var hs := (3.5 if not big else 6.0) + (1.5 if held > 0 else 0.0)
			draw.draw_rect(Rect2(bp - Vector2(hs, hs), Vector2(hs * 2.0, hs * 2.0)), bc)
	for t in range(2):
		draw.draw_rect(Rect2(_map_pt(battle.terrain.bases[t], r) - Vector2(5, 5), Vector2(10, 10)), GD.TEAM_COLORS[t])
	var me = battle.my_unit()
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive:
			continue
		var friend := int(u.team) == mt
		if u.get("is_monster") == true:
			var mp := _map_pt(u.global_position, r)
			var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0)
			draw.draw_circle(mp, 9.0 if not big else 14.0, Color(0.9, 0.15, 0.1, 0.5 * pulse))
			draw.draw_circle(mp, 5.0 if not big else 8.0, Color(1, 0.3, 0.15))
			_text_c(str(u.pname).to_upper(), mp + Vector2(0, -12), 12 if not big else 16, Color(1, 0.6, 0.4))
			continue
		var seen: bool = friend or _spotted.has(int(u.uid))
		if not seen:
			continue
		var p := _map_pt(u.global_position, r)
		if not r.has_point(p):
			continue
		var col: Color = GD.TEAM_COLORS[int(u.team)].lightened(0.25)
		if u == me:
			continue
		if u.is_vehicle:
			draw.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), col)
		else:
			draw.draw_circle(p, 2.2, col)
	if me:
		var p := _map_pt(me.global_position, r)
		var of: int = battle.objective_flag(int(me.team), me.global_position)
		if of >= 0 or battle.force:
			var tp := _map_pt(battle.terrain.flags[of] if of >= 0 else battle.front_goal(int(me.team), me.global_position), r)
			var seg := tp - p
			var n := int(seg.length() / 8.0)
			for k in range(n):
				if k % 2 == 0:
					draw.draw_line(p + seg * (float(k) / n), p + seg * (float(k + 1) / n), Color(1, 0.9, 0.3, 0.9), 2.0)
			draw.draw_arc(tp, 12.0 if not big else 18.0, 0, TAU, 24, Color(1, 0.9, 0.3, 0.6 + 0.4 * sin(Time.get_ticks_msec() / 200.0)), 2.5)
		var yaw: float = battle.cam_rig.yaw
		var f := Vector2(-sin(yaw), -cos(yaw))
		var s := Vector2(f.y, -f.x)
		draw.draw_colored_polygon(PackedVector2Array([p + f * 9.0, p - f * 5.0 + s * 5.0, p - f * 5.0 - s * 5.0]), Color(1, 1, 0.3))


func _draw_scores(sz: Vector2) -> void:
	var rows := [[], []]
	if battle.host:
		for pid in battle.players:
			var p: Dictionary = battle.players[pid]
			if int(p["team"]) >= 0:
				rows[int(p["team"])].append([str(p["name"]), int(p["kills"]), int(p["deaths"]), int(p["score"]), false])
		for b in battle.bots:
			rows[int(b["team"])].append([str(b["name"]), int(b["kills"]), int(b["deaths"]), int(b["score"]), true])
	else:
		for p in _roster_pl:
			if int(p[1]) >= 0:
				rows[int(p[1])].append([str(p[0]), int(p[2]), int(p[3]), int(p[4]), false])
		for b in _roster_bl:
			rows[int(b[1])].append([str(b[0]), int(b[2]), int(b[3]), int(b[4]), true])
	var w := 460.0
	var x0 := sz.x * 0.5 - w - 10.0
	for t in range(2):
		var x := x0 + t * (w + 20.0)
		var list: Array = rows[t]
		list.sort_custom(func(a, b): return a[3] > b[3])
		draw.draw_rect(Rect2(x, 110, w, 40 + list.size() * 22), Color(0, 0, 0, 0.6))
		_text("%s    kills  deaths  score" % battle.team_names[t], Vector2(x + 12, 136), 17, GD.TEAM_COLORS[t].lightened(0.3))
		var y := 160.0
		for r in list:
			var col := Color(1, 1, 1) if not r[4] else Color(0.7, 0.7, 0.7)
			_text("%s%s" % [r[0], "  [bot]" if r[4] else ""], Vector2(x + 12, y), 15, col)
			_text("%d      %d      %d" % [r[1], r[2], r[3]], Vector2(x + 250, y), 15, col)
			y += 22.0


# ---------------------------------------------------------------- help for new players
func _bar_h() -> float:
	return 0.0     # (the old controls strip along the bottom is now the box at the bottom right)


## The keys for what you're in right now, along the bottom of the screen.
func _controls_for(u: Node) -> Array:
	var wnames := []
	for s in u.weapons:
		wnames.append(str(s["w"].get("name", "")).split(" (")[0])
	var weap := "Change weapon"
	if u.weapons.size() > 1:
		weap = "Weapons"
	var nums := "1 2" + (" 3" if u.weapons.size() > 2 else "") + (" 4" if u.weapons.size() > 3 else "")
	if not u.is_vehicle:
		var rows := [["W A S D", "Walk (forward, left, back, right)"], ["SHIFT", "Run"], ["SPACE", "Jump"], ["MOUSE", "Look and aim"],
			["LEFT CLICK", "Shoot"], ["Q", "Scope / zoom on and off"], [nums, "Pick a weapon"], ["R", "Reload"], ["E", "Get into an empty vehicle"]]
		if battle.has_satchel(int(u.uid)):
			rows.append(["B", "BOOM: set off your satchel charge"])
		return rows
	match str(u.data["kind"]):
		"heli":
			return [["SPACE", "Go up (hold to take off)"], ["SHIFT", "Go down / land"], ["W", "Fly forward"], ["S", "Fly backward"],
				["A D", "Slide left / right"], ["MOUSE", "Turn and aim"], ["LEFT CLICK", "Fire"], ["Q", "Gunner's sight on / off"],
				["Z", "Sight zoom x3 / x6 / x10"], [nums, "Pick a weapon"], ["F", "Flares (missile coming)"], ["B  B", "Press twice: BLOW UP (get close)"], ["E", "Get out (after landing)"]]
		"jet" when u.data.get("orbit", false):
			return [["MOUSE", "Aim: the view stays on that spot"], ["HOLD W", "Move the circle to where you aim"], ["LEFT CLICK", "Fire"],
				["1", "105mm: one huge blast"], ["2", "40mm: 8 quick shells"], ["3", "30mm: fast, soldiers"],
				["Q", "Gunner's sight on / off"], ["Z", "Sight zoom x3 / x6 / x10"], ["F", "Flares (missile coming)"]]
		"jet":
			return [["MOUSE", "Steer: the jet flies where you look"], ["UP arrow", "Nose up (climb)"], ["DOWN arrow", "Nose down (dive)"],
				["W", "Faster"], ["S", "Brake: a slow jet turns best"], ["LEFT RIGHT", "Arrows: hard turn (or A D)"],
				["LEFT CLICK", "Fire"], [nums, "Pick a weapon"], ["F", "Flares (missile coming)"], ["Q", "Look straight ahead"], ["B", "Autopilot off: ATTACK DIVE"]]
	var drive := [["W", "Drive forward"], ["S", "Reverse"], ["A D", "Turn left / right"], ["MOUSE", "Aim the turret"], ["LEFT CLICK", "Fire"],
		["Q", "Gunner's sight on / off"], ["Z", "Sight zoom x3 / x6 / x10"], [nums, "Pick a weapon"], ["R", "Reload"], ["E", "Get out"]]
	drive.append(["B  B", "Press twice: BLOW UP (get close)"])
	return drive


## 2.0.8 (the owner: "the tank dying in water makes little sense"): warn BEFORE the engine floods. Looks a few metres
## ahead of a ground vehicle that can't swim; your own snorkel (garage) lets it go 4.5 m deep.
func _draw_deep_water(u: Node, c: Vector2) -> void:
	if not u.is_vehicle or str(u.data["kind"]) != "ground" or u.data.get("amphibious", false):
		return
	var t: Node = battle.terrain
	if t.water_level < -50.0:
		return
	var snorkel := Profile.upgrade_level(str(u.kind), "snorkel") > 0
	var limit := GD.SNORKEL_DEPTH if snorkel else GD.FLOOD_DEPTH
	var fwd: Vector3 = -u.global_basis.z * (1.0 if float(u.speed) >= -0.5 else -1.0)
	var here: float = t.water_level - t.height_at(u.global_position.x, u.global_position.z)
	var ahead_p: Vector3 = u.global_position + fwd * 9.0
	var ahead: float = t.water_level - t.height_at(ahead_p.x, ahead_p.z)
	var flashing := fmod(Time.get_ticks_msec() / 1000.0, 0.6) < 0.4
	if here > limit:
		if flashing:
			_text_c("TOO DEEP! ENGINE FLOODING: BACK OUT (S)", Vector2(c.x, c.y + 130), 28, Color(1, 0.3, 0.15))
	elif ahead > limit - 0.2:
		if flashing:
			_text_c("DEEP WATER AHEAD! %s" % ("Your snorkel can't go this deep." if snorkel else "Turn back, or buy a SNORKEL in the garage."), Vector2(c.x, c.y + 130), 24, Color(1, 0.65, 0.15))
	elif here > 0.4 and snorkel:
		_text_c("SNORKEL ON: wading %.1f m deep" % here, Vector2(c.x, c.y + 130), 18, Color(0.55, 0.85, 1.0))


var _ammo_state := ""        # "", "low" or "out" (the selected weapon): shows the green AMMO marker


## Any weapon that uses ammo down to a quarter or less.
func _low_ammo(u: Node) -> bool:
	for s in u.weapons:
		var full := int(s.get("full", -1))
		if full > 0 and float(int(s["reserve"]) + int(s["mag"])) <= 0.25 * float(full + int(s["w"].get("mag", 1))):
			return true
	return false


## "press G for an airdrop, " or how long until the next one.
func _drop_word(u: Node) -> String:
	if u.air or battle.resupply == null:
		return ""
	var left: float = battle.resupply.cool_left(battle.me)
	return "Press G for an airdrop, " if left <= 0.0 else "Airdrop ready in %d s, " % int(ceilf(left))


## Green markers: airdrops your team has called (always), and the nearest place to reload when you're low.
func _draw_ammo_markers(u: Node, sz: Vector2) -> void:
	if battle.resupply == null:
		return
	var cr: Node = battle.cam_rig
	var green := Color(0.45, 1.0, 0.5)
	for id in battle.resupply.drops:
		var d: Dictionary = battle.resupply.drops[id]
		if int(d["team"]) != int(u.team):
			continue
		var wp: Vector3 = (d["node"] as Node3D).global_position + Vector3(0, 3.0, 0)
		var dist := int(u.global_position.distance_to(wp))
		if dist > 900 or not cr.in_front(wp):
			continue
		var sp: Vector2 = cr.to_screen(wp)
		draw.draw_rect(Rect2(sp - Vector2(9, 9), Vector2(18, 18)), Color(0, 0, 0, 0.55))
		draw.draw_rect(Rect2(sp - Vector2(9, 9), Vector2(18, 18)), green, false, 2.0)
		_text_c("AMMO DROP" if float(d["landed_t"]) >= 0.0 else "AMMO DROP (falling)", sp + Vector2(0, -16), 14, green)
		_text_c("%d m" % dist, sp + Vector2(0, 26), 12, Color(1, 1, 1, 0.85))
	if _ammo_state == "":
		return
	var ref: Array = battle.resupply.nearest_refill(u)
	var wp2: Vector3 = (ref[0] as Vector3) + Vector3(0, 6.0, 0)
	if u.global_position.distance_to(ref[0]) < 15.0:
		return
	if not cr.in_front(wp2):
		_edge_arrow(cr, wp2, sz, str(ref[1]), green)
		return
	var sp2: Vector2 = cr.to_screen(wp2)
	if sp2.x < -40 or sp2.x > sz.x + 40 or sp2.y < -40 or sp2.y > sz.y + 40:
		_edge_arrow(cr, wp2, sz, str(ref[1]), green)
		return
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0)
	draw.draw_circle(sp2, 10.0, Color(green.r, green.g, green.b, pulse))
	_text_c(str(ref[1]), sp2 + Vector2(0, -16), 15, green)
	_text_c("%d m" % int(u.global_position.distance_to(ref[0])), sp2 + Vector2(0, 28), 13, Color(1, 1, 1, 0.85))


func _draw_controls(u: Node, sz: Vector2) -> void:
	var items := _controls_for(u)
	items.append(["TAB", "Scores"])
	items.append(["M", "Map"])
	items.append(["H", "Hide help"])
	var fs := 15
	var gap := 18.0
	var widths := []
	var total := 0.0
	for it in items:
		var kw := font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 14.0
		var lw := font.get_string_size(it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		widths.append([kw, lw])
		total += kw + 6.0 + lw + gap
	var scale := minf(1.0, (sz.x - 20.0) / total)
	if scale < 1.0:
		fs = int(15 * scale)
		total = 0.0
		widths = []
		for it in items:
			var kw := font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12.0
			var lw := font.get_string_size(it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			widths.append([kw, lw])
			total += kw + 6.0 + lw + gap * scale
	var y := sz.y - 34.0
	draw.draw_rect(Rect2(0, y - 4, sz.x, 38), Color(0, 0, 0, 0.55))
	var x := (sz.x - total) * 0.5
	for i in range(items.size()):
		var kw: float = widths[i][0]
		var lw: float = widths[i][1]
		var key := Rect2(x, y + 2, kw, 24)
		draw.draw_rect(key, Color(0.92, 0.88, 0.75))
		draw.draw_rect(key, Color(0.35, 0.3, 0.2), false, 1.5)
		draw.draw_string(font, Vector2(x + 7.0, y + 20), items[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.1, 0.1, 0.1))
		draw.draw_string(font, Vector2(x + kw + 6.0, y + 20), items[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))
		x += kw + 6.0 + lw + gap * scale


func _draw_tip(sz: Vector2) -> void:
	if _tip_t <= 0.0 or _tip == "":
		return
	var a := clampf(_tip_t * 2.0, 0.0, 1.0)
	# between the map (left) and the controls box (right), wrapped onto up to three lines
	var left := 312.0
	var right := sz.x - 396.0
	var max_w := right - left
	var fs := 18
	var lines := _wrap_px(_tip, max_w - 90.0, fs)
	var tw := 0.0
	for l in lines:
		tw = maxf(tw, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var w := tw + 86.0
	var h := 16.0 + lines.size() * 24.0
	var y := sz.y - PANEL_H - 12.0 - 10.0 - h
	var r := Rect2(left + (max_w - w) * 0.5, y, w, h)
	draw.draw_rect(r, Color(0.05, 0.05, 0.03, 0.8 * a))
	draw.draw_rect(r, Color(1, 0.8, 0.25, 0.9 * a), false, 2.0)
	draw.draw_rect(Rect2(r.position + Vector2(6, 7), Vector2(48, 26)), Color(1, 0.8, 0.25, a))
	draw.draw_string(font, r.position + Vector2(14, 26), "TIP", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.1, 0.08, 0.02, a))
	for i in range(lines.size()):
		draw.draw_string(font, r.position + Vector2(66, 26 + i * 24), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.96, 0.85, a))


## Split text into lines no wider than `px` pixels.
func _wrap_px(t: String, px: float, fs: int) -> Array:
	var out := []
	var line := ""
	for w in t.split(" "):
		var test := w if line == "" else line + " " + w
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > px and line != "":
			out.append(line)
			line = w
		else:
			line = test
	if line != "":
		out.append(line)
	return out


## "CAPTURING FLAG B" with a bar while you stand at a flag your team doesn't hold.
func _draw_capture(u: Node, sz: Vector2) -> void:
	if battle.goat_war:
		_draw_pen_bar(u, sz)
		return
	if u.air or battle.force:
		return
	var p: Vector3 = u.global_position
	for i in range(battle.terrain.flags.size()):
		var f: Vector3 = battle.terrain.flags[i]
		if Vector2(p.x - f.x, p.z - f.z).length() > GD.FLAG_RADIUS or absf(p.y - f.y) > 15.0:
			continue
		var team := int(u.team)
		var prog := float(battle.flag_prog[i]) * (1.0 if team == 1 else -1.0)    # +1 = ours
		var owner := int(battle.flag_owner[i])
		var letter := "ABCDE"[i]
		var text := ""
		var col := Color(1, 1, 1)
		if owner == team:
			text = "FLAG %s IS YOURS: stay to defend it" % letter
			col = GD.TEAM_COLORS[team].lightened(0.35)
		elif prog < 0.0:
			text = "TAKING DOWN THE ENEMY FLAG %s... stay close!" % letter
			col = Color(1, 0.85, 0.4)
		else:
			text = "CAPTURING FLAG %s... stay close!" % letter
			col = Color(1, 0.85, 0.4)
		_text_c(text, Vector2(sz.x * 0.5, 112), 20, col)
		var bw := 300.0
		var x0 := sz.x * 0.5 - bw * 0.5
		draw.draw_rect(Rect2(x0, 120, bw, 10), Color(0, 0, 0, 0.6))
		var f01 := absf(prog)
		var bar_col: Color = GD.TEAM_COLORS[team] if prog >= 0.0 else GD.TEAM_COLORS[1 - team]
		draw.draw_rect(Rect2(x0, 120, bw * f01, 10), bar_col)
		return


## Tips about what's happening right now (each one shows now and then, not all the time).
func _check_tips() -> void:
	if deploy.visible or not Settings.show_help:
		return
	var u = battle.my_unit()
	if u == null or not u.alive:
		return
	if int(u.uid) != _last_uid:
		_last_uid = int(u.uid)
		_last_slot = -1
		_intro_tip(u)
		if battle.radio:
			battle.radio.start()
		return
	var slot: int = battle.my_slot if battle.host else int(u.slot)
	if slot != _last_slot:
		_last_slot = slot
		_weapon_tip(u, slot)
	if u.hp < u.max_hp * 0.3:
		if u.is_vehicle:
			if u.can_boom() and not u.is_jet():
				tip("lowhp_v", "BADLY DAMAGED! Back off and find cover: an Engineer can fix you. Surrounded? Press B, then B again: LAST STAND.", 6.0, 60.0)
			else:
				tip("lowhp_v", "BADLY DAMAGED! Back off and find cover. An Engineer's repair torch can fix you.", 5.0, 60.0)
		else:
			tip("lowhp_s", "LOW HEALTH! Get behind cover. Heavy Troopers have the most armour.", 5.0, 60.0)
	if u.is_vehicle and u.get("_flood_t") != null and float(u._flood_t) > 0.5:
		tip("flood", "ENGINE FLOODING! Back out of the deep water now. A SNORKEL from the garage lets tanks drive through deep rivers.", 5.0, 20.0)
	if u.is_vehicle and str(u.data["kind"]) == "heli":
		var gh: float = battle.terrain.height_at(u.global_position.x, u.global_position.z)
		if u.global_position.y - gh < 3.0 and u.linear_velocity.length() < 2.0:
			tip("takeoff", "Hold SPACE to take off. SHIFT takes you down, and the helicopter turns where you look.", 6.0, 40.0)
	if not u.is_vehicle and int(u.team) >= 0:
		for v in battle.units_near(u.global_position, 25.0):
			if v.is_vehicle and v.alive and v.empty and int(v.team) == int(u.team):
				tip("empty", "There's an empty vehicle near you: walk up to it and press E to get in.", 5.0, 90.0)
				break


func _intro_tip(u: Node) -> void:
	if not _tip_seen.has("goal"):
		if battle.force:
			tip("goal", "GOAL: destroy the enemy! Follow the yellow arrow to the fight. Every kill takes one of their tickets.", 7.0, 9999.0)
		else:
			tip("goal", "GOAL: capture the flags A to E (stand next to them). The team holding more flags wins!", 7.0, 9999.0)
	if not u.is_vehicle:
		match str(u.cls):
			"heavy": tip("i_heavy", "HEAVY TROOPER: tough but slow. Press 2 for rockets: they wreck tanks from the side or back.", 7.0, 600.0)
			"assault": tip("i_assault", "RIFLEMAN: press 2 for the grenade launcher. Grenades fly in an arc: aim a little high.", 7.0, 600.0)
			"scout": tip("i_scout", "SCOUT SNIPER: press Q (or right click) for the scope. Far away, bullets drop: aim a little high.", 7.0, 600.0)
			"engineer": tip("i_engineer", "ENGINEER: 2 = repair torch (hold fire next to a damaged friendly vehicle), 3 = guided missile, 4 = satchel charge.", 7.0, 600.0)
		return
	match str(u.data["kind"]):
		"heli": tip("i_heli", "HELICOPTER: hold SPACE to take off, W to fly forward. It turns where you look with the mouse.", 7.0, 600.0)
		"jet" when u.data.get("orbit", false): tip("i_gunship", "GUNSHIP: it flies itself in a circle and your view stays on the spot you look at. Q looks through the sight, 1 2 3 picks the gun. Hold W to move the circle to where you aim.", 9.0, 600.0)
		"jet": tip("i_jet", "JET: steer with the mouse. The UP and DOWN ARROW keys swing the nose up and down: hold DOWN to dive. LEFT and RIGHT make a hard turn. S brakes, and a slow jet turns fastest. The autopilot pulls up 30 m above the ground; B switches it off for an ATTACK DIVE. F drops flares when a missile chases you.", 8.0, 600.0)
		_:
			if str(u.data.get("role", "")) == "aa":
				tip("i_aa", "ANTI-AIR TANK: shoot down helicopters and jets. Press 2 for missiles: keep a plane in your sights to lock on.", 7.0, 600.0)
			else:
				tip("i_tank", "Your turret turns towards the mouse. Fire when the green circle is on the crosshair. Q = gunner's sight.", 7.0, 600.0)


func _weapon_tip(u: Node, slot: int) -> void:
	if slot < 0 or slot >= u.weapons.size():
		return
	var w: Dictionary = u.weapons[slot]["w"]
	match str(w.get("kind", "")):
		"atgm": tip("w_atgm", "GUIDED MISSILE: keep your crosshair on the target until the missile hits it.", 5.0, 120.0)
		"ir_missile": tip("w_ir", "LOCK-ON MISSILES: keep an enemy aircraft in your crosshair until it says LOCKED, then fire.", 5.0, 120.0)
		"bomb": tip("w_bomb", "BOMBS fall forward from the jet: let go a little before you fly over the target.", 5.0, 120.0)
		"laser": tip("w_laser", "LASER DESIGNATOR: HOLD fire on a goat tank, statue or barn. Your team's jets drop guided bombs onto the red dot.", 6.0, 120.0)
		"repair": tip("w_repair", "REPAIR TORCH: stand right next to a damaged friendly vehicle and hold fire.", 5.0, 120.0)
		"satchel": tip("w_satchel", "SATCHEL CHARGE: click to throw it onto a tank or a wall (it sticks). Run back 9 m, then click again or press B. BOOM!", 7.0, 120.0)
		"shell":
			if float(w.get("blast_r", 0.0)) >= 6.0:
				tip("w_he", "HIGH EXPLOSIVE: big blast against soldiers and light vehicles, weak against tank armour.", 5.0, 120.0)


## Trying to move but not moving (or lying on your side) for a couple of seconds: a big box says how to get out.
## Worked out here from your own keys and speed, so it works for Wi-Fi friends too.
func _update_stuck(u: Node, dt: float) -> void:
	var trying: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and (Input.is_action_pressed("forward") or Input.is_action_pressed("back") \
		or (not u.is_vehicle and (Input.is_action_pressed("left") or Input.is_action_pressed("right"))))
	var tipped: bool = u.is_vehicle and not u.air and u.global_basis.y.y < 0.45
	if u.is_vehicle and str(u.data["kind"]) == "jet":
		_stuck_for = 0.0
		return
	if u.is_vehicle and str(u.data["kind"]) == "heli":
		trying = trying and u.global_position.y - battle.terrain.height_at(u.global_position.x, u.global_position.z) < 3.0 and Input.is_action_pressed("up")
	var slow: bool = absf(float(u.speed)) < 0.8 if u.is_vehicle else Vector2(u.linear_velocity.x, u.linear_velocity.z).length() < 0.4
	if (trying and slow) or tipped:
		_stuck_for += dt
	else:
		_stuck_for = maxf(0.0, _stuck_for - dt * 3.0)


func _draw_stuck(u: Node, c: Vector2) -> void:
	if _stuck_for < 2.5:
		return
	var w := 620.0
	var r := Rect2(c.x - w * 0.5, c.y + 60.0, w, 74)
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 160.0)
	draw.draw_rect(r, Color(0.08, 0.06, 0.02, 0.88))
	draw.draw_rect(r, Color(1, 0.8, 0.2, pulse), false, 3.0)
	_text_c("STUCK?", Vector2(c.x, r.position.y + 30), 26, Color(1, 0.85, 0.3))
	var how := "Press U to get unstuck" if not (u.is_vehicle and u.global_basis.y.y < 0.45) else "Tipped over! Press U to put it back on its tracks"
	_text_c(how, Vector2(c.x, r.position.y + 60), 22, Color(1, 1, 1))


# ---------------------------------------------------------------- mission, flag markers and the controls box
func _team_word(t: int) -> String:
	return "your team" if t == int(battle.my_team()) else "the enemy"


## Top left: what to do right now, in plain words.
func _draw_mission(u: Node, sz: Vector2) -> void:
	var team := int(u.team)
	var held := [0, 0]
	for o in battle.flag_owner:
		if int(o) >= 0:
			held[int(o)] += 1
	var of: int = battle.objective_flag(team, u.global_position)
	var lines := []
	if battle.practice:
		_draw_mission_box(["FLIGHT SCHOOL: nobody here can hurt you.", "Practise flying. Red TARGETS are empty: shoot them, bomb them!",
			"They come back after a few seconds.", "Try a jet, then a helicopter (Esc, then leave, to pick again)", "Esc: back to the menu when you've had enough"])
		return
	if battle.goat_war:
		_draw_mission_box(_goat_mission(u))
		return
	if battle.monster_stage >= 0:
		_draw_mission_box(_monster_mission(u))
		return
	if battle.assault:
		_draw_mission_box(_assault_mission(u))
		return
	lines.append("TEAM")
	var goal := ""
	if battle.force:
		var eb: Vector3 = battle.terrain.bases[1 - team]
		lines.append("DESTROY THE ENEMY: follow the yellow arrow to the fight")
		lines.append("Every enemy you destroy takes one of their tickets")
		var mine_t := int(battle.tickets[team])
		var their_t := int(battle.tickets[1 - team])
		var how_f := "you're winning!" if mine_t > their_t else ("it's a tie" if mine_t == their_t else "you're losing: stay together!")
		lines.append("Tickets: your team %d, enemy %d   (%s)" % [mine_t, their_t, how_f])
		var _d := int(u.global_position.distance_to(eb))
		_draw_mission_box(lines)
		return
	if of >= 0:
		var d := int(u.global_position.distance_to(battle.terrain.flags[of]))
		var verb := "TAKE" if int(battle.flag_owner[of]) != team else "DEFEND"
		goal = "%s FLAG %s   (%d m away, follow the yellow arrow)" % [verb, "ABCDE"[of], d]
	else:
		goal = "Your team holds every flag: hunt enemy vehicles!"
	lines.append(goal)
	lines.append("Flags: your team %d, enemy %d" % [held[team], held[1 - team]])
	var mine := int(battle.tickets[team])
	var theirs := int(battle.tickets[1 - team])
	var how := "you're winning!" if mine > theirs else ("it's a tie" if mine == theirs else "you're losing: take more flags!")
	lines.append("Tickets: your team %d, enemy %d   (%s)" % [mine, theirs, how])
	_draw_mission_box(lines)


func _draw_mission_box(lines: Array) -> void:
	var u = battle.my_unit()
	var team := int(u.team)
	var full := Settings.show_help
	var n := lines.size() if full else 2
	var h := 30.0 + n * 22.0
	var w := 470.0
	draw.draw_rect(Rect2(12, 12, w, h), Color(0, 0, 0, 0.5))
	draw.draw_rect(Rect2(12, 12, 5, h), Color(1, 0.85, 0.3, 0.9))
	_text("YOUR MISSION", Vector2(26, 32), 16, Color(1, 0.85, 0.35))
	for i in range(n):
		if str(lines[i]) == "TEAM":
			# which side you're on, in its colour, and who to shoot
			var mine_col: Color = GD.TEAM_COLORS[team].lightened(0.35)
			var foe_col: Color = GD.TEAM_COLORS[1 - team].lightened(0.35)
			_text("You are %s." % battle.team_names[team], Vector2(26, 56 + i * 22), 16, mine_col)
			var off := font.get_string_size("You are %s.  " % battle.team_names[team], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			_text("Shoot %s!" % battle.team_names[1 - team], Vector2(26 + off, 56 + i * 22), 16, foe_col)
			continue
		_text(str(lines[i]), Vector2(26, 56 + i * 22), 15 if i > 1 else 16, Color(1, 1, 1) if i == 1 else Color(0.82, 0.86, 0.9))


## Each flag shows in the world as a letter with its distance; the one to go for says GO HERE, and an arrow
## at the edge of the screen points to it when it's behind you.
func _draw_flag_markers(u: Node, sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var team := int(u.team)
	if battle.goat_war:
		_draw_goat_markers(u, sz)
		return
	if battle.monster_stage >= 0:
		_draw_monster_markers(u, sz)
		return
	if battle.assault:
		_draw_building_markers(u, sz)
		return
	if battle.force:
		_draw_front_marker(u, sz)
		return
	var of: int = battle.objective_flag(team, u.global_position)
	for i in range(battle.terrain.flags.size()):
		var fp: Vector3 = battle.terrain.flags[i] + Vector3(0, 13.0, 0)
		var o := int(battle.flag_owner[i])
		var col: Color = Color(0.95, 0.95, 0.95) if o < 0 else GD.TEAM_COLORS[o].lightened(0.25)
		var d := int(u.global_position.distance_to(battle.terrain.flags[i]))
		if d < 26:
			continue
		if not cr.in_front(fp):
			if i == of:
				_edge_arrow(cr, fp, sz, "FLAG " + "ABCDE"[i])
			continue
		var sp: Vector2 = cr.to_screen(fp)
		if sp.x < -40 or sp.x > sz.x + 40 or sp.y < -40 or sp.y > sz.y + 40:
			if i == of:
				_edge_arrow(cr, fp, sz, "FLAG " + "ABCDE"[i])
			continue
		var r := 13.0
		var pts := PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0)])
		draw.draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
		pts.append(pts[0])
		draw.draw_polyline(pts, col, 2.0)
		_text_c("ABCDE"[i], sp + Vector2(0, 6), 16, col)
		_text_c("%d m" % d, sp + Vector2(0, r + 16), 13, Color(1, 1, 1, 0.85))
		if i == of:
			var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 180.0)
			draw.draw_arc(sp, r + 7.0, 0, TAU, 24, Color(1, 0.9, 0.3, pulse), 2.5)
			_text_c("GO HERE", sp + Vector2(0, -r - 10), 14, Color(1, 0.9, 0.3))


func _edge_arrow(cr: Node, wp: Vector3, sz: Vector2, label: String, col := Color(1, 0.88, 0.25)) -> void:
	var cam: Camera3D = cr.cam
	var local := cam.global_transform.affine_inverse() * wp
	var dir := Vector2(local.x, -local.y)
	if local.z > 0.0:
		dir = Vector2(local.x, 0.0) if absf(local.x) > 0.01 else Vector2(0, 1)
	dir = dir.normalized()
	var c := sz * 0.5
	var edge := Vector2(sz.x * 0.5 - 90.0, sz.y * 0.5 - 120.0)
	var t := minf(edge.x / maxf(0.001, absf(dir.x)), edge.y / maxf(0.001, absf(dir.y)))
	var p := c + dir * t
	var side := Vector2(-dir.y, dir.x)
	draw.draw_colored_polygon(PackedVector2Array([p + dir * 22.0, p - dir * 10.0 + side * 14.0, p - dir * 10.0 - side * 14.0]), Color(col.r, col.g, col.b, 0.95))
	_text_c(label, p - dir * 34.0 + Vector2(0, 5), 15, col.lightened(0.1))


## Bottom right: the keys for whatever you're in, one per line.
func _draw_controls_box(u: Node, sz: Vector2) -> void:
	var title := "ON FOOT: %s" % str(GD.CLASSES[u.cls]["name"])
	if u.is_vehicle:
		var verb := "HOW TO DRIVE"
		match str(u.data["kind"]):
			"heli", "jet": verb = "HOW TO FLY"
		title = "%s: %s" % [verb, str(u.data["name"])]
	else:
		title = "HOW TO MOVE: " + str(GD.CLASSES[u.cls]["name"])
	var rows := _controls_for(u)
	if not u.air:
		var left: float = battle.resupply.cool_left(battle.me) if battle.resupply else 0.0
		rows.append(["G", "Ammo airdrop" + (" (ready)" if left <= 0.0 else " (in %d s)" % int(ceilf(left)))])
	rows.append(["U", "Stuck? Get unstuck"])
	var extra := "TAB scores   M big map   H hide help   Esc menu"
	var w := 390.0
	var rh := 23.0
	var h := 40.0 + rows.size() * rh + 24.0
	var x := sz.x - w - 12.0
	var y := sz.y - h - 12.0
	draw.draw_rect(Rect2(x, y, w, h), Color(0, 0, 0, 0.5))
	draw.draw_rect(Rect2(x, y, w, 4), Color(1, 0.85, 0.3, 0.9))
	_text(title, Vector2(x + 12, y + 27), 16, Color(1, 0.85, 0.35))
	var fs := 15
	for i in range(rows.size()):
		var ry := y + 38.0 + i * rh
		var key: String = rows[i][0]
		var kw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 14.0
		draw.draw_rect(Rect2(x + 12, ry + 1, kw, 20), Color(0.92, 0.88, 0.75))
		draw.draw_string(font, Vector2(x + 19, ry + 16), key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.1, 0.1, 0.1))
		draw.draw_string(font, Vector2(x + 12 + maxf(kw, 118.0) + 10.0, ry + 16), str(rows[i][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))
	_text(extra, Vector2(x + 12, y + h - 10), 13, Color(0.75, 0.8, 0.85))


# ---------------------------------------------------------------- identify friend or foe
## Enemies your team can see: near any of your teammates, or in plain sight of you.
func _update_spotted() -> void:
	_spotted.clear()
	var me = battle.my_unit()
	var mt: int = battle.my_team()
	if mt < 0:
		return
	var cam: Camera3D = battle.cam_rig.cam
	var friends := []
	for uid in battle.units:
		var f = battle.units[uid]
		if is_instance_valid(f) and f.alive and int(f.team) == mt:
			friends.append(f)
	var space := cam.get_world_3d().direct_space_state
	_iff_q.collision_mask = 1 | 8
	for uid in battle.units:
		var e = battle.units[uid]
		if not is_instance_valid(e) or not e.alive or int(e.team) == mt or (e.is_vehicle and e.empty):
			continue
		var ep: Vector3 = e.global_position
		var seen := false
		for f in friends:
			if f != me and f.global_position.distance_to(ep) < 400.0:
				seen = true
				break
		if not seen and cam.global_position.distance_to(ep) < 1600.0:
			_iff_q.from = cam.global_position
			_iff_q.to = ep + Vector3(0, 1.5, 0)
			_iff_q.exclude = [e.get_rid()] + ([me.get_rid()] if me else [])
			seen = space.intersect_ray(_iff_q).is_empty()
		if seen:
			_spotted[int(uid)] = true


## A marker over every teammate (with a name when close) and over every enemy your team can see.
func _draw_iff(me: Node, sz: Vector2, lens_r := 0.0) -> void:
	var cr: Node = battle.cam_rig
	var cam_p: Vector3 = cr.cam.global_position
	var mt := int(me.team)
	var foes := []            # enemy markers: [where on screen, metres, how many, vehicle, size, colour, the one unit]
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive or u == me or (u.is_vehicle and u.empty):
			continue
		var friend := int(u.team) == mt
		var d := cam_p.distance_to(u.global_position)
		if friend and d > 700.0:
			continue
		if not friend and (d > 1600.0 or not _spotted.has(int(uid))):
			continue
		if not friend and (battle.assault or battle.goat_war) and u.has_meta("post") and d > 160.0:
			continue      # defenders still at their posts: the building markers show them (no wall of diamonds)
		if not friend and battle.goat_war and not u.is_vehicle and d > 450.0:
			continue      # goats on foot far away: no diamonds (the screen stays readable)
		var top := 2.3
		if u.is_vehicle:
			top = float(u.data["box_y"]) + (u.data["box"] as Vector3).y * 0.5 + 2.2
		var wp: Vector3 = u.global_position + Vector3(0, top, 0)
		if not cr.in_front(wp):
			continue
		var sp: Vector2 = cr.to_screen(wp)
		if sp.x < 0 or sp.x > sz.x or sp.y < 0 or sp.y > sz.y:
			continue
		if lens_r > 0.0 and sp.distance_to(sz * 0.5) > lens_r:
			continue          # outside the sight's round lens
		var col: Color = GD.TEAM_COLORS[int(u.team)].lightened(0.25)
		var s := clampf(12.0 - d / 140.0, 6.0, 12.0)
		if lens_r > 0.0:
			s = 11.0          # magnified: always full size
		if friend:
			# a down arrow: "one of ours"
			var pts := PackedVector2Array([sp + Vector2(-s, -s), sp + Vector2(s, -s), sp + Vector2(0, s * 0.4)])
			draw.draw_colored_polygon(pts, col)
			pts.append(pts[0])
			draw.draw_polyline(pts, Color(0, 0, 0, 0.7), 1.5)
			if d < 220.0:
				_text_c(str(u.pname), sp + Vector2(0, -s - 6), 13, col)
		else:
			# enemies on foot far away that overlap on screen share one marker with a count (nobody is left out)
			var joined := false
			if not u.is_vehicle and d > MERGE_FROM:
				for f in foes:
					if not f[3] and float(f[1]) > MERGE_FROM and sp.distance_to(f[0]) < MERGE_PX:
						f[2] = int(f[2]) + 1
						f[1] = minf(float(f[1]), d)
						f[6] = null
						joined = true
						break
			if not joined:
				foes.append([sp, d, 1, u.is_vehicle, s, col, u])
	# the word ENEMY only over the nearest one (it used to be over every one); the crosshair names what you aim at
	var near = null
	for f in foes:
		if float(f[1]) < (200.0 if battle.goat_war else 450.0) and (near == null or float(f[1]) < float(near[1])):
			near = f
	for f in foes:
		var sp: Vector2 = f[0]
		var s: float = f[4]
		var col: Color = f[5]
		# a diamond with ! : "enemy"
		var pts := PackedVector2Array([sp + Vector2(0, -s - 3), sp + Vector2(s + 3, 0), sp + Vector2(0, s + 3), sp + Vector2(-s - 3, 0)])
		draw.draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
		pts.append(pts[0])
		draw.draw_polyline(pts, col, 2.5)
		_text_c("!", sp + Vector2(0, 5), 14, col)
		if int(f[2]) > 1:
			_text("x%d" % int(f[2]), sp + Vector2(s + 6, 5), 13, col)
		if near != null and is_same(f, near) and (f[6] == null or f[6] != cr.aim_unit):
			_text_c("ENEMY", sp + Vector2(0, -s - 8), 12, col)


## Looking through the gunner's sight (right mouse): a periscope view with a reticle, the magnification,
## a rangefinder and who's in the crosshair.
func _draw_sight(u: Node, sz: Vector2, c: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var r := sz.y * 0.44
	var ink := Color(0.04, 0.04, 0.04, 0.97)
	# everything outside the round lens is dark: one quad per slice, from the lens edge out past the screen
	var n := 72
	var far := sz.length()
	for k in range(n):
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		draw.draw_colored_polygon(PackedVector2Array([c + d0 * r, c + d0 * far, c + d1 * far, c + d1 * r]), ink)
	draw.draw_arc(c, r, 0, TAU, 96, Color(0, 0, 0, 1), 6.0)
	var green := Color(0.55, 1.0, 0.55, 0.9)
	# reticle: broken cross hairs, a chevron in the middle, range ticks below
	draw.draw_line(Vector2(c.x - r, c.y), Vector2(c.x - 40, c.y), green, 1.5)
	draw.draw_line(Vector2(c.x + 40, c.y), Vector2(c.x + r, c.y), green, 1.5)
	draw.draw_line(Vector2(c.x, c.y + 40), Vector2(c.x, c.y + r), green, 1.5)
	draw.draw_polyline(PackedVector2Array([Vector2(c.x - 16, c.y + 14), c, Vector2(c.x + 16, c.y + 14)]), green, 2.0)
	for k in range(1, 9):
		var x := 40.0 + k * 30.0
		var hgt := 10.0 if k % 2 == 0 else 5.0
		draw.draw_line(Vector2(c.x - x, c.y - hgt), Vector2(c.x - x, c.y + hgt), green, 1.0)
		draw.draw_line(Vector2(c.x + x, c.y - hgt), Vector2(c.x + x, c.y + hgt), green, 1.0)
	# readouts
	var rng := "RANGE %d m" % int(cr.aim_dist) if cr.aim_hit else "RANGE ---"
	_text("x%d  (Z = zoom, Q = leave)" % int(cr.sight_mag()), Vector2(c.x - r + 40, c.y - 14), 18, green)
	_text(rng, Vector2(c.x + r - 210, c.y - 14), 18, green)
	var s: Dictionary = u.weapons[clampi(u.slot if not battle.host else battle.my_slot, 0, u.weapons.size() - 1)]
	_text_c("%s   %s" % [str(s["w"].get("name", "")), "RELOADING" if float(s["reload"]) > 0.0 else "READY TO FIRE"], Vector2(c.x, c.y + r * 0.62), 17,
		green if float(s["reload"]) <= 0.0 else Color(1, 0.8, 0.3))
	var au = cr.aim_unit
	if au and is_instance_valid(au) and au.alive and au != u:
		var friend := int(au.team) == int(u.team)
		var what := str(au.data.get("name", "")) if au.is_vehicle else str(GD.CLASSES[au.cls]["name"])
		var tc: Color = GD.TEAM_COLORS[int(au.team)].lightened(0.4) if friend else Color(1, 0.35, 0.3)
		_text_c(("FRIEND: %s: hold fire" % what) if friend else ("TARGET: ENEMY %s" % what.to_upper()), Vector2(c.x, c.y - r * 0.55), 22, tc)
		if not friend and au.is_vehicle and not au.air:
			_text_c("The sides and back have thinner armour", Vector2(c.x, c.y - r * 0.55 + 24), 14, Color(0.8, 0.9, 0.8, 0.8))


## The radio feed: what your team is saying, just above the map.
func _draw_radio(sz: Vector2) -> void:
	if battle.radio == null or deploy.visible:
		return
	var lines: Array = battle.radio.lines
	if lines.is_empty():
		return
	var x := 14.0
	var y := sz.y - 300.0 - 34.0 - lines.size() * 22.0 - 8.0
	var w := 560.0
	draw.draw_rect(Rect2(x - 2, y - 22, w, lines.size() * 22.0 + 30.0), Color(0, 0, 0, 0.42))
	_text("RADIO", Vector2(x + 6, y - 4), 14, Color(0.6, 1.0, 0.6))
	for i in range(lines.size()):
		var l: Array = lines[i]
		var a := clampf(float(l[3]), 0.0, 1.0)
		var team := int(l[2])
		var who_col: Color = Color(1, 0.85, 0.35, a) if team < 0 else GD.TEAM_COLORS[team].lightened(0.4)
		who_col.a = a
		var who := "[%s] " % str(l[0])
		var ly := y + 20.0 + i * 22.0
		_text(who, Vector2(x + 6, ly), 15, who_col)
		var off := font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_text(str(l[1]), Vector2(x + 6 + off, ly), 15, Color(0.95, 0.97, 1.0, a))


## You just blew yourself up (B, B, or an attack dive).
func own_stand() -> bool:
	return stand_msg != "" and Time.get_ticks_msec() - stand_at < 8000


## The killcam's words: REPLAY (slow motion), then who got you, with what, from how far.
func _draw_killcam(sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var kc: Dictionary = cr.kc
	var c := sz * 0.5
	# cinema bars
	draw.draw_rect(Rect2(0, 0, sz.x, 70), Color(0, 0, 0, 0.85))
	draw.draw_rect(Rect2(0, sz.y - 150, sz.x, 150), Color(0, 0, 0, 0.85))
	if cr.in_replay():
		var blink := fmod(Time.get_ticks_msec() / 1000.0, 1.0) < 0.6
		if blink:
			draw.draw_circle(Vector2(40, 36), 9.0, Color(1, 0.15, 0.1))
		_text("REPLAY   SLOW MOTION", Vector2(60, 44), 24, Color(1, 1, 1))
		_text("the shot that got you", Vector2(sz.x - 320, 44), 18, Color(0.8, 0.8, 0.8))
	else:
		_text("KILLCAM", Vector2(30, 44), 24, Color(1, 1, 1))
	var k: Node = cr.killer()
	var me_team: int = battle.my_team()
	var title := "DESTROYED"
	var sub := ""
	if own_stand():
		var cut := stand_msg.find("! ")
		_text_c(stand_msg.substr(0, cut + 1), Vector2(c.x, sz.y - 102), 34, Color(1, 0.75, 0.3))
		sub = stand_msg.substr(cut + 2)
		k = null
	elif k:
		var friend: bool = int(k.team) == me_team
		var what := str(k.data.get("name", "")) if k.is_vehicle else str(GD.CLASSES[k.cls]["name"])
		if k.get("is_monster") == true:
			what = str(GD.MONSTERS[str(k.kind)]["title"]).to_upper()
		title = "DESTROYED BY %s" % str(k.pname)
		var parts := ["%s %s" % ["FRIENDLY" if friend else "ENEMY", what]]
		if str(kc.get("wid", "")) != "":
			parts.append(str(GD.weapon(str(kc["wid"])).get("name", "")))
		if kc.get("has_shot", false):
			parts.append("from %d m" % int((kc["from"] as Vector3).distance_to(kc["to"])))
		sub = "   ".join(parts)
		var col: Color = GD.TEAM_COLORS[int(k.team)].lightened(0.3)
		_text_c(title, Vector2(c.x, sz.y - 102), 34, col)
	else:
		_text_c(_killed_by if _killed_by != "" else title, Vector2(c.x, sz.y - 102), 30, Color(1, 0.6, 0.45))
	if sub != "":
		_text_c(sub, Vector2(c.x, sz.y - 66), 20, Color(0.92, 0.92, 0.92))
	_text_c("SPACE or click to skip", Vector2(c.x, sz.y - 30), 15, Color(0.7, 0.7, 0.7))
	# a red frame round the killer once the camera finds them
	if k and not cr.in_replay() and cr.in_front(k.global_position):
		var sp: Vector2 = cr.to_screen(k.center() if k.get("is_monster") == true else k.global_position + Vector3(0, 1.5, 0))
		var s := 46.0 if k.get("is_monster") != true else 120.0
		var col2: Color = GD.TEAM_COLORS[int(k.team)].lightened(0.2)
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var p: Vector2 = sp + corner * s
			draw.draw_line(p, p - Vector2(corner.x * 16, 0), col2, 3.0)
			draw.draw_line(p, p - Vector2(0, corner.y * 16), col2, 3.0)


## Force on Force: one marker where the fight is (the nearest enemy on the ground, or their base).
func _draw_front_marker(u: Node, sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var team := int(u.team)
	var goal: Vector3 = battle.front_goal(team, u.global_position)
	var base: Vector3 = battle.terrain.bases[1 - team]
	var label := "ENEMY BASE" if goal.distance_to(base) < 1.0 else "THE FIGHT"
	var wp := goal + Vector3(0, 14.0, 0)
	var d := int(u.global_position.distance_to(goal))
	if d < 60:
		return
	if not cr.in_front(wp):
		_edge_arrow(cr, wp, sz, label)
		return
	var sp: Vector2 = cr.to_screen(wp)
	if sp.x < -40 or sp.x > sz.x + 40 or sp.y < -40 or sp.y > sz.y + 40:
		_edge_arrow(cr, wp, sz, label)
		return
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 180.0)
	draw.draw_arc(sp, 18.0, 0, TAU, 24, Color(1, 0.9, 0.3, pulse), 3.0)
	_text_c(label, sp + Vector2(0, -26), 15, Color(1, 0.9, 0.3))
	_text_c("%d m" % d, sp + Vector2(0, 34), 13, Color(1, 1, 1, 0.85))


# ---------------------------------------------------------------- last-ditch moves
## The gunship's guns stick out of its left side: say so when the spot you're holding is out of their reach (2.1.8).
var _reach_t := 0
func _draw_reach(u: Node, c: Vector2) -> void:
	if not u.is_vehicle or not u.has_fire_computer() or not u.gun or u.slot >= u.weapons.size() \
			or str(u.weapons[u.slot]["w"].get("kind", "")) in ["atgm", "ir_missile"]:          # (missiles steer themselves)
		return
	var cr: Node = battle.cam_rig
	var pivot: Vector3 = u.gun.global_position
	var off: float = (u.hit_point(cr.aim) - pivot).angle_to(cr.aim - pivot)
	if off < deg_to_rad(1.5) or not cr.aim_hit:
		_reach_t = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - _reach_t > 1500:
		_text_c("THE GUN CAN'T REACH THAT FROM HERE", Vector2(c.x, c.y + 134), 22, Color(1, 0.7, 0.25))
		_text_c("HOLD W: the plane's circle comes over to where you aim" if u.data.get("orbit", false) else ("Turn the nose towards it" if u.air else "It can't tilt that far: move to flatter ground"),
			Vector2(c.x, c.y + 156), 16, Color(1, 0.93, 0.8))


## B, then B again (2.1.8, the owner: "the suicide function to blow up is not clear"): a hint while enemies are close
## enough (or you're nearly done for), then ARMED! with the ring of the blast on the ground and how many are in it.
## A jet: the autopilot pulls it up; B switches that off (an attack dive), B again switches it back on.
func _draw_last_stand(u: Node, sz: Vector2, c: Vector2) -> void:
	if not u.is_vehicle or not u.can_boom():
		return
	var flash := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 90.0)
	var big := Color(1.0, 0.95, 0.5).lerp(Color(1, 1, 1), flash)          # (always readable: only its colour flickers)
	if u.is_jet():
		if float(u.armed) > 0.0:
			draw.draw_rect(Rect2(c.x - 330, c.y + 74, 660, 84), Color(0.6, 0.02, 0.0, 0.72))
			_text_c("ATTACK DIVE!  AUTOPILOT OFF", Vector2(c.x, c.y + 104), 30, big)
			_text_c("Fly into the target: you blow up together. It costs your team 1 life.", Vector2(c.x, c.y + 126), 17, Color(1, 0.93, 0.88))
			_text_c("Changed your mind? B = autopilot back on", Vector2(c.x, c.y + 148), 16, Color(1, 0.85, 0.4))
			tip("dive", "ATTACK DIVE: point the crosshair at a tank, a barn or a statue and fly into it.", 4.0, 120.0)
		elif battle.cam_rig.jet_low:
			_text_c("AUTOPILOT: PULLING UP", Vector2(c.x, c.y + 112), 26, Color(1, 0.65, 0.2))
			_text_c("B = switch it off and dive into the target", Vector2(c.x, c.y + 134), 16, Color(1, 0.9, 0.7, 0.9))
		return
	var r := float(GD.last_stand_blast(float(u.mass), u.air)[0])
	var n := 0
	for e in battle.units_near(u.global_position, r + 3.0):
		if e.alive and int(e.team) != int(u.team):
			n += 1
	var who := "%d %s close enough" % [n, "enemy" if n == 1 else "enemies"]
	if float(u.armed) <= 0.0:
		if Settings.show_help and (n > 0 or float(u.hp) <= float(u.max_hp) * GD.LAST_STAND_HP):
			var a := 0.65 + 0.35 * sin(Time.get_ticks_msec() / 260.0)
			_text_c("LAST STAND: press B, then B again to blow up" + ("   (%s)" % who if n > 0 else "   (get close to them first)"), Vector2(c.x, sz.y - PANEL_H - 22.0), 17, Color(1, 0.5, 0.3, a))
		return
	_ground_ring(battle.cam_rig, u.global_position, r, Color(1, 0.2, 0.1, flash), sz)
	draw.draw_rect(Rect2(c.x - 330, c.y + 74, 660, 84), Color(0.6, 0.02, 0.0, 0.72))
	_text_c("ARMED!  PRESS B AGAIN TO BLOW UP", Vector2(c.x, c.y + 104), 30, big)
	_text_c((who + ". " if n > 0 else "Nobody is close enough yet: get closer! ") + "It costs your vehicle and 1 life.", Vector2(c.x, c.y + 126), 17, Color(1, 0.93, 0.88))
	_text_c("Changed your mind? Wait %d s" % ceili(float(u.armed)), Vector2(c.x, c.y + 148), 16, Color(1, 0.85, 0.4))


## Your satchel charge: a marker on it, how far away you are, and whether that's far enough.
## The laser designator (2.0.8): the team's red LASER dot (everyone on the team sees it), the beam from you while
## you hold it, and for a jet with guided bombs, how far the dot is and when to let go.
## Where your bombs would land if you let go now (2.0.12): a ring on the ground. Drop when it's on the target.
func _draw_bomb_mark(u: Node) -> void:
	if not u.is_vehicle or not u.air or u.slot >= u.weapons.size():
		return
	var w: Dictionary = u.weapons[u.slot]["w"]
	if str(w.get("kind", "")) != "bomb":
		return
	var p: Vector3 = u.global_position
	var v: Vector3 = u.linear_velocity + Vector3(0, -2.0, 0)
	var g := 9.8 * float(w.get("grav", 1.0))
	var dragk := float(w.get("drag", 0.0))
	var t: Node = battle.terrain
	for i in range(240):
		v.y -= g * 0.1
		v -= v * dragk * 0.1
		p += v * 0.1
		if p.y <= maxf(t.height_at(p.x, p.z), t.water_level):
			break
	var cr: Node = battle.cam_rig
	if not cr.in_front(p):
		return
	var sp: Vector2 = cr.to_screen(p)
	var col := Color(1, 0.75, 0.2, 0.95)
	draw.draw_arc(sp, 16.0, 0, TAU, 28, col, 2.5)
	draw.draw_line(sp - Vector2(24, 0), sp + Vector2(24, 0), col, 1.5)
	draw.draw_line(sp - Vector2(0, 24), sp + Vector2(0, 24), col, 1.5)
	_text_c("BOMBS LAND HERE", sp + Vector2(0, 30), 14, col)


func _draw_laser(u: Node, c: Vector2) -> void:
	var sp: Vector3 = battle.laser_spot(int(u.team))
	var cr: Node = battle.cam_rig
	var lasing: bool = not u.is_vehicle and u.slot < u.weapons.size() and str(u.weapons[u.slot]["w"].get("kind", "")) == "laser"
	if lasing:
		_text_c("LASER: hold fire on a tank, statue or barn. Your jets' guided bombs fly onto the dot.", Vector2(c.x, c.y + 64), 16, Color(1, 0.45, 0.35))
	if sp == Vector3.INF:
		return
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 90.0)
	if cr.in_front(sp):
		var p: Vector2 = cr.to_screen(sp)
		draw.draw_circle(p, 4.0, Color(1, 0.1, 0.05, pulse))
		draw.draw_arc(p, 11.0, 0, TAU, 20, Color(1, 0.15, 0.1, pulse), 2.0)
		_text_c("LASER  %d m" % int(u.global_position.distance_to(sp)), p + Vector2(0, -20), 15, Color(1, 0.35, 0.3))
		if lasing and Input.is_action_pressed("fire"):
			var from: Vector3 = u.global_position + Vector3(0, 1.45, 0)
			if cr.in_front(from):
				draw.draw_line(cr.to_screen(from), p, Color(1, 0.15, 0.1, 0.5), 1.5)
	if u.is_vehicle and str(u.data["kind"]) == "jet":
		var has_lgb := false
		for w in u.weapons:
			if str(w["id"]) == "lgb":
				has_lgb = true
		if has_lgb:
			var flat := Vector2(sp.x - u.global_position.x, sp.z - u.global_position.z).length()
			var ok: bool = flat < 1300.0 and u.global_position.y > sp.y + 60.0
			_text_c(("TARGET MARKED %d m: drop the GUIDED BOMBS now!" if ok else "TARGET MARKED %d m: fly towards the red dot") % int(flat),
				Vector2(c.x, c.y - 120), 22, Color(1, 0.4, 0.3) if ok else Color(1, 0.75, 0.4))


func _draw_satchel(u: Node, sz: Vector2, c: Vector2) -> void:
	if u.is_vehicle:
		return
	var sp3: Vector3 = battle.satchel_pos(int(u.uid))
	if sp3 == Vector3.INF:
		return
	var cr: Node = battle.cam_rig
	var r := float(GD.weapon("satchel")["blast_r"])
	var d: float = u.global_position.distance_to(sp3)
	var safe := d >= r + 1.0
	var col := Color(0.45, 1.0, 0.5) if safe else Color(1, 0.3, 0.2)
	if cr.in_front(sp3):
		var p: Vector2 = cr.to_screen(sp3 + Vector3(0, 0.4, 0))
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 120.0)
		draw.draw_arc(p, 12.0, 0, TAU, 20, Color(col, pulse), 3.0)
		_text_c("YOUR CHARGE  %d m" % int(d), p + Vector2(0, -20), 15, col)
	var line := "SAFE: click (with 4) or press B to set it off!" if safe else "TOO CLOSE! Get %d m away before you set it off" % int(ceil(r + 1.0))
	_text_c(line, Vector2(c.x, c.y + 96), 20, col)


# ---------------------------------------------------------------- Monster Campaign
## The monsters' health bars across the top (instead of Red's tickets), and our lives and the time under them.
func _draw_monster_top(sz: Vector2) -> void:
	if Settings.has_arg("probe-hud") and battle.clock >= _hud_probe_t:
		_hud_probe_t = battle.clock + 4.0
		var mu = battle.my_unit()
		print("HUD monster_top drawn; mission=%s danger=%s" % [str(_monster_mission(mu)) if mu else "-", str(battle.monsters[0].danger_zone()) if not battle.monsters.is_empty() else "-"])
	var cx := sz.x * 0.5
	var w := 560.0
	var y := 8.0
	for m in battle.monsters:
		if not is_instance_valid(m):
			continue
		var info: Dictionary = GD.MONSTERS[str(m.kind)]
		var frac := clampf(float(m.hp) / maxf(1.0, float(m.max_hp)), 0.0, 1.0)
		draw.draw_rect(Rect2(cx - w * 0.5 - 8, y, w + 16, 46), Color(0, 0, 0, 0.5))
		var state := ""
		if not m.alive:
			state = "   BEATEN!"
		elif m.under:
			state = "   UNDERGROUND: can't be hurt"
		elif m.flyer and m.resting:
			state = "   RESTING: SHOOT IT NOW!"
		elif m.flyer:
			state = "   FLYING"
		elif m.rage > 0.5:
			state = "   ANGRY!"
		_text_c("%s %s%s" % [str(info["name"]).to_upper(), str(info["title"]), state], Vector2(cx, y + 18), 17, Color(1, 0.82, 0.5))
		var bar := Rect2(cx - w * 0.5, y + 26, w, 14)
		draw.draw_rect(bar, Color(0.12, 0.03, 0.03, 0.95))
		var col := Color(0.95, 0.18, 0.1).lerp(Color(1.0, 0.62, 0.1), 1.0 - frac)
		if m.hurt_t < 0.15:
			col = col.lightened(0.5)
		draw.draw_rect(Rect2(bar.position, Vector2(w * frac, bar.size.y)), col)
		for k in range(1, 4):
			draw.draw_line(bar.position + Vector2(w * k * 0.25, 0), bar.position + Vector2(w * k * 0.25, bar.size.y), Color(0, 0, 0, 0.5), 1.0)
		draw.draw_rect(bar, Color(1, 1, 1, 0.55), false, 1.5)
		y += 52.0
	var left := int(maxf(0.0, battle.time_limit - battle.clock))
	_text_c("YOUR ARMY: %d lives left     time %d:%02d" % [int(battle.tickets[1]), left / 60, left % 60], Vector2(cx, y + 14), 16, GD.TEAM_COLORS[1].lightened(0.45))


## YOUR MISSION in a monster battle: who to beat, where its weak spot is, and what it's doing right now.
func _monster_mission(u: Node) -> Array:
	var names := []
	var main = null
	var bd := 1e9
	for m in battle.monsters:
		if is_instance_valid(m) and m.alive:
			names.append(str(m.pname).to_upper())
			var d: float = m.global_position.distance_to(u.global_position)
			if d < bd:
				bd = d
				main = m
	var lines := []
	if main == null:
		lines.append("THE MONSTERS ARE BEATEN!")
		return lines
	var info: Dictionary = GD.MONSTERS[str(main.kind)]
	lines.append("BEAT %s!   (follow the red marker, %d m away)" % [" AND ".join(names), int(bd)])
	lines.append("Shoot %s: triple damage!" % str(info["weak_name"]))
	lines.append(_monster_hint(main))
	lines.append("Lives: %d left. If they run out, the monster wins." % int(battle.tickets[1]))
	return lines


func _monster_hint(m: Node) -> String:
	match str(m.kind):
		"ape":
			return "When it lifts a boulder over its head, drive sideways!"
		"lizard":
			return "Never stay in front of it (FIRE!). Go round and hit its back."
		"worm":
			if m.under:
				return "It's UNDERGROUND. If the ground shakes around you, drive away fast!"
			return "It's UP! Shoot its glowing mouth before it digs back down!"
		"moth":
			if m.resting:
				return "It LANDED to rest: everybody shoot it now!"
			return "It flies: anti-air tanks, fighter jets and lock-on missiles. Stay out of its dust."
		"golem":
			return "Bullets bounce off rock: use tank shells, rockets, missiles and bombs."
		"billy":
			return "When it rears up or lowers its horns, get out of the way! Shoot the green stone on its forehead."
	return ""


## The deploy screen's text: how to win, and HOW TO BEAT IT for each monster in this battle.
func _how_to_beat() -> String:
	var st: Dictionary = GD.monster_stage(battle.monster_stage)
	var t := "HOW TO WIN (MONSTER HUNT): everybody is on Blue. Bring the monster's health bar (top of the screen) to 0. Every soldier or vehicle we lose costs a life (we have %d). If the lives or the time run out, the monster wins." % int(st["tickets"])
	for id in st["monsters"]:
		var info: Dictionary = GD.MONSTERS[str(id)]
		t += "\nHOW TO BEAT %s: %s  GOOD AGAINST IT: %s" % [str(info["name"]).to_upper(), str(info["how"]), str(info["good"])]
	t += "\nRed circles on the ground show where an attack is about to land: get out of them! Your base refills ammo."
	return t


## A marker over each monster (name, distance, health), and an arrow at the screen edge when it's behind you.
func _draw_monster_markers(u: Node, sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	for m in battle.monsters:
		if not is_instance_valid(m) or not m.alive:
			continue
		var top: Vector3 = m.global_position + Vector3.UP * (float(GD.MONSTERS[str(m.kind)]["height"]) * 1.05 if not m.flyer else 14.0)
		if m.under:
			top = m.global_position + Vector3.UP * 6.0
		var d := int(u.global_position.distance_to(m.global_position))
		var label := str(m.pname).to_upper() + (" (UNDERGROUND)" if m.under else "")
		if not cr.in_front(top):
			_edge_arrow(cr, top, sz, label)
			continue
		var sp: Vector2 = cr.to_screen(top)
		if sp.x < -40 or sp.x > sz.x + 40 or sp.y < -40 or sp.y > sz.y + 40:
			_edge_arrow(cr, top, sz, label)
			continue
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 170.0)
		draw.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, 12), sp + Vector2(-11, -4), sp + Vector2(11, -4)]), Color(1, 0.25, 0.15, pulse))
		_text_c(label, sp + Vector2(0, -14), 15, Color(1, 0.55, 0.4))
		_text_c("%d m" % d, sp + Vector2(0, 30), 13, Color(1, 1, 1, 0.85))
		var frac := clampf(float(m.hp) / maxf(1.0, float(m.max_hp)), 0.0, 1.0)
		draw.draw_rect(Rect2(sp + Vector2(-40, -36), Vector2(80, 6)), Color(0, 0, 0, 0.6))
		draw.draw_rect(Rect2(sp + Vector2(-40, -36), Vector2(80 * frac, 6)), Color(1, 0.3, 0.15))


var _danger_beeped := {}
var _hud_probe_t := 0.0


## Red circles on the ground where an attack is about to land, and DODGE! when you're inside one.
func _draw_danger(u: Node, sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var p: Vector3 = u.global_position
	var warn := ""
	for m in battle.monsters:
		if not is_instance_valid(m) or not m.alive:
			continue
		# the moth's glowing dust stays a while
		for c in m.clouds:
			var cp: Vector3 = c["p"]
			_ground_ring(cr, cp, float(c["r"]), Color(0.75, 0.5, 1.0, 0.55), sz)
			if Vector2(p.x - cp.x, p.z - cp.z).length() < float(c["r"]) and p.y - cp.y < 25.0:
				tip("dust", "You're in the GLOWING DUST: it hurts! Get out of the purple circle.", 4.0, 20.0)
		if m.action == "" or m.act_t >= m.act_wind:
			continue
		var z: Array = m.danger_zone()
		if z.is_empty():
			continue
		var zc: Vector3 = z[0]
		var zr: float = z[1]
		if zc.distance_to(p) > 600.0:
			continue
		var flash := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 70.0)
		_ground_ring(cr, zc, zr, Color(1, 0.15, 0.1, flash), sz)
		var inside := Vector2(p.x - zc.x, p.z - zc.z).length() < zr + 6.0 and p.y - zc.y < 40.0
		if inside:
			warn = _danger_words(str(m.action))
			var key := "%d:%s:%d" % [int(m.uid), str(m.action), int(battle.clock / 4.0)]
			if not _danger_beeped.has(key):
				_danger_beeped[key] = true
				Sfx.play2d("hit_marker", 0.0, 0.6)
	if warn != "":
		var c := sz * 0.5
		var a := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 60.0)
		draw.draw_rect(Rect2(c.x - 330, c.y - 170, 660, 64), Color(0.5, 0.0, 0.0, 0.45 * a))
		_text_c("DODGE! " + warn, Vector2(c.x, c.y - 140), 28, Color(1, 0.35, 0.25, a))
		_text_c("Get out of the red circle!", Vector2(c.x, c.y - 114), 17, Color(1, 0.9, 0.85, a))


func _danger_words(a: String) -> String:
	match a:
		"swat": return "IT'S ABOUT TO SWAT YOU!"
		"pound", "stomp", "slam", "quake": return "IT'S ABOUT TO SMASH THE GROUND!"
		"tail": return "TAIL SWIPE!"
		"leap": return "IT'S JUMPING AT YOU!"
		"throw": return "BOULDER COMING!"
		"spit": return "SPIT COMING!"
		"fireball": return "FIREBALL COMING!"
		"breath": return "FIRE! GET OUT OF THE WAY!"
		"burst": return "THE GROUND IS SHAKING: DRIVE AWAY!"
		"gust": return "WING GUST!"
		"dive": return "IT'S DIVING AT YOU!"
		"dust": return "GLOWING DUST COMING!"
	return "MOVE!"


## A circle lying on the ground (drawn on screen through the camera).
func _ground_ring(cr: Node, c: Vector3, r: float, col: Color, sz: Vector2) -> void:
	var pts := PackedVector2Array()
	var n := 36
	for i in range(n + 1):
		var a := TAU * float(i) / float(n)
		var wp := c + Vector3(cos(a) * r, 0.0, sin(a) * r)
		wp.y = battle.terrain.height_at(wp.x, wp.z) + 0.6
		if not cr.in_front(wp):
			if pts.size() >= 2:
				draw.draw_polyline(pts, col, 4.0)
			pts = PackedVector2Array()
			continue
		var sp: Vector2 = cr.to_screen(wp)
		if sp.x < -2000 or sp.x > sz.x + 2000 or sp.y < -2000 or sp.y > sz.y + 2000:
			continue
		pts.append(sp)
	if pts.size() >= 2:
		draw.draw_polyline(pts, col, 4.0)


# ---------------------------------------------------------------- City Assault
var _cleared := {}                # building id -> seconds to keep showing CLEAR


func _draw_assault_top(sz: Vector2) -> void:
	var cx := sz.x * 0.5
	var w := 560.0
	draw.draw_rect(Rect2(cx - w * 0.5 - 8, 8, w + 16, 64), Color(0, 0, 0, 0.45))
	var held: int = battle.held_count()
	var total: int = battle._blds.size()
	_text_c("CITY ASSAULT   buildings held by the enemy: %d of %d   enemies left: %d" % [held, total, int(battle.tickets[0])], Vector2(cx, 28), 17, Color(1, 0.82, 0.5))
	var frac := 1.0 - (float(held) / maxf(1.0, float(total)))
	var bar := Rect2(cx - w * 0.5, 36, w, 10)
	draw.draw_rect(bar, Color(0.12, 0.03, 0.03, 0.9))
	draw.draw_rect(Rect2(bar.position, Vector2(w * frac, bar.size.y)), Color(0.35, 0.85, 0.4))
	draw.draw_rect(bar, Color(1, 1, 1, 0.5), false, 1.5)
	var left := int(maxf(0.0, battle.time_limit - battle.clock))
	_text_c("YOUR ARMY: %d lives left     time %d:%02d" % [int(battle.tickets[1]), left / 60, left % 60], Vector2(cx, 66), 16, GD.TEAM_COLORS[1].lightened(0.45))


## A red marker over every building with defenders inside (how many, how far; the nearest says NEXT), a green
## CLEAR over one just cleared, and an arrow at the edge of the screen to the next one when it's behind you.
func _draw_building_markers(u: Node, sz: Vector2) -> void:
	var cr: Node = battle.cam_rig
	var next: Dictionary = battle.nearest_held(u.global_position)
	var next_id := int(next.get("id", -1))
	for bid in battle._blds:
		var e: Dictionary = battle._blds[bid]
		var node: Node3D = e["node"]
		var held: int = int(battle.town_hold.get(bid, 0))
		var clear_t: float = float(_cleared.get(bid, 0.0))
		if held <= 0 and clear_t <= 0.0:
			continue
		var top := node.global_position + Vector3.UP * (float(node.get_meta("floors", 2)) * 3.6 + 5.0)
		var d := int(u.global_position.distance_to(node.global_position))
		if int(bid) == next_id and not cr.in_front(top):
			_edge_arrow(cr, top, sz, "NEXT BUILDING")
			continue
		if d > 900 or not cr.in_front(top):
			continue
		var sp: Vector2 = cr.to_screen(top)
		if sp.x < -40 or sp.x > sz.x + 40 or sp.y < -40 or sp.y > sz.y + 40:
			continue
		if held <= 0:
			_text_c("CLEAR", sp, 16, Color(0.4, 1.0, 0.5, minf(1.0, clear_t)))
			continue
		var nxt := int(bid) == next_id
		if not nxt and d > 130:
			# far away and not next: just a small red dot (keeps the screen readable)
			draw.draw_circle(sp, 4.0, Color(1, 0.3, 0.2, 0.8))
			continue
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 180.0) if nxt else 0.85
		var col := Color(1, 0.3, 0.2, pulse)
		draw.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, 11), sp + Vector2(-10, -3), sp + Vector2(10, -3)]), col)
		_text_c(("NEXT: %d inside" if nxt else "%d inside") % held, sp + Vector2(0, -12), 14 if not nxt else 16, Color(1, 0.6, 0.45))
		if nxt:
			_text_c("%d m" % d, sp + Vector2(0, 28), 12, Color(1, 1, 1, 0.8))


func _assault_mission(u: Node) -> Array:
	var lines := []
	var next: Dictionary = battle.nearest_held(u.global_position)
	if next.is_empty():
		lines.append("THE TOWN IS CLEAR!")
		return lines
	var d := int(u.global_position.distance_to((next["node"] as Node3D).global_position))
	lines.append("CLEAR THE TOWN: destroy every enemy in every building!")
	lines.append("NEXT building: %d m away, %d enemies inside (red marker)" % [d, int(battle.town_hold.get(int(next["id"]), 0))])
	lines.append("Tank shells, rockets and bombs knock walls down: bring it down on them!")
	lines.append("Enemies left: %d in %d buildings. Lives: %d." % [int(battle.tickets[0]), battle.held_count(), int(battle.tickets[1])])
	return lines


func _how_to_assault() -> String:
	var t := "HOW TO WIN (CITY ASSAULT): everybody is on Blue. The enemy is hiding in the town's buildings: at the windows, on the roofs, and with tanks in the streets. Destroy EVERY enemy to win. They don't come back, but every soldier or vehicle we lose costs a life (we have %d)." % GD.ASSAULT_LIVES
	t += "\nRED MARKERS show the buildings with enemies inside (and how many). Shoot through the windows, or knock the walls down: tank shells, rockets, missiles and bombs blow holes in buildings, and a floor that loses its walls comes crashing down with the enemies inside!"
	t += "\nThe animals in the town just run away from the fighting: don't worry about them. Your base refills ammo."
	return t


func building_cleared(bid: int) -> void:
	_cleared[bid] = 6.0
	message("BUILDING CLEAR!  %d to go" % battle.held_count() if battle.held_count() > 0 else "THE TOWN IS CLEAR!", 3.0)
	Sfx.play2d("capture", -4.0)


# ---------------------------------------------------------------- Goat War Front
const GOAT_GREEN := Color(0.5, 1.0, 0.3)


## Top: the level's name, a box per sector (blue = liberated, yellow = the one to take now, red = the goats'),
## the EVOLUTION meter, lives, time and hostages freed.
func _draw_goat_top(sz: Vector2) -> void:
	var gw: Node = battle.goat_war
	var cx := sz.x * 0.5
	var w := 600.0
	draw.draw_rect(Rect2(cx - w * 0.5 - 8, 8, w + 16, 114), Color(0, 0, 0, 0.45))
	var n: int = gw.sectors.size()
	var bx := 50.0
	var title := str(gw.level.get("name", "")).to_upper()
	var tfs := 16 if title.length() <= 20 else 13
	var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
	# the sector boxes sit right of the title (centred if there's room), never on top of it
	var x0 := maxf(cx - (n * bx) * 0.5, cx - w * 0.5 + tw + 12.0)
	_text(title, Vector2(cx - w * 0.5, 30), tfs, Color(1, 0.85, 0.45))
	_text(str(gw.level.get("type", "")), Vector2(cx - w * 0.5, 90), 12, Color(0.8, 0.8, 0.7))
	for i in n:
		var s: Dictionary = gw.sectors[i]
		var r := Rect2(x0 + i * bx + 4, 14, bx - 8, 24)
		var col := Color(0.85, 0.25, 0.2)
		if s["liberated"]:
			col = GD.TEAM_COLORS[1].lightened(0.2)
		elif i == gw.current:
			col = Color(1, 0.85, 0.3, 0.6 + 0.4 * sin(Time.get_ticks_msec() / 200.0))
		draw.draw_rect(r, Color(0, 0, 0, 0.55))
		draw.draw_rect(r, col, false, 2.0)
		if s["up"]:
			draw.draw_rect(Rect2(r.position.x + 3, r.end.y - 5, (r.size.x - 6) * float(s["hp"]) / float(s["max"]), 3), Color(0.85, 0.25, 0.2))
		_text_c("HQ" if s["hq"] else str(i + 1), r.get_center() + Vector2(0, 6), 15, col)
	var left := int(maxf(0.0, battle.time_limit - battle.clock))
	_text("%d:%02d" % [left / 60, left % 60], Vector2(cx + w * 0.5 - 50, 30), 16, Color(1, 1, 1))
	# the evolution meter: three levels
	var bar := Rect2(cx - 160, 50, 320, 12)
	var e: float = gw.evo / gw.EVO_MAX
	draw.draw_rect(bar, Color(0.05, 0.1, 0.03, 0.9))
	var lv: int = gw.level_now()
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 150.0) if lv > 0 else 1.0
	draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * e, bar.size.y)), Color(GOAT_GREEN.r, GOAT_GREEN.g, GOAT_GREEN.b, pulse))
	for k in range(1, 3):
		var nx := bar.position.x + bar.size.x * k / 3.0
		draw.draw_line(Vector2(nx, bar.position.y), Vector2(nx, bar.end.y), Color(0, 0, 0, 0.8), 2.0)
	draw.draw_rect(bar, Color(1, 1, 1, 0.5), false, 1.5)
	_text("EVOLUTION %d" % lv, Vector2(bar.position.x - 118, 61), 14, GOAT_GREEN)
	_text("TOUGHER!" if lv > 0 else "", Vector2(bar.end.x + 10, 61), 13, GOAT_GREEN)
	_text_c("YOUR ARMY: %d lives     hostages freed: %d of %d" % [int(battle.tickets[1]), gw.freed, gw.total], Vector2(cx, 90), 15, GD.TEAM_COLORS[1].lightened(0.45))
	# the goats still to come for the sector they guard (they stop: barn smashed, ran out, the HQ's statue down)
	var g: Dictionary = gw.guard()
	var gtxt := ""
	var gcol := Color(1, 0.6, 0.35)
	if not g.is_empty() and not gw.finale:
		if g["hq"] and not g["up"]:
			gtxt = "NO MORE GOATS ARE COMING: they lost heart!"
			gcol = GOAT_GREEN
		elif not g["barn_up"]:
			gtxt = "BARN SMASHED: no more goats are coming here!"
			gcol = GOAT_GREEN
		elif int(g["reserve"]) <= 0:
			gtxt = "THE GOATS RAN OUT: no more are coming here!"
			gcol = GOAT_GREEN
		else:
			gtxt = "GOATS STILL COMING: %d   (smash the RED BARN to stop them)" % int(g["reserve"])
	_text("BEATEN: %d" % gw.beaten, Vector2(cx - w * 0.5, 112), 14, Color(1, 0.85, 0.45))
	_text_c(gtxt, Vector2(cx + 50, 112), 14, gcol)
	# the Grand Billy's health bar (the finale)
	if gw.finale and gw.king and is_instance_valid(gw.king):
		var kf := clampf(float(gw.king.hp) / maxf(1.0, float(gw.king.max_hp)), 0.0, 1.0)
		var kb := Rect2(cx - 280.0, 134.0, 560.0, 14.0)
		draw.draw_rect(Rect2(kb.position - Vector2(8, 24), kb.size + Vector2(16, 30)), Color(0, 0, 0, 0.5))
		_text_c("THE GRAND BILLY, Leader of the Goat World Order%s" % ("   BEATEN!" if not gw.king.alive else ("   WOBBLING: HEADBUTT HIM!" if gw.king.hp <= 1.5 else ("   SINGLE COMBAT!" if gw._phase in ["challenge", "duel"] else ""))), Vector2(cx, 128), 16, Color(1, 0.82, 0.5))
		draw.draw_rect(kb, Color(0.12, 0.03, 0.03, 0.95))
		draw.draw_rect(Rect2(kb.position, Vector2(kb.size.x * kf, kb.size.y)), Color(0.95, 0.18, 0.1).lerp(Color(1.0, 0.62, 0.1), 1.0 - kf))
		if gw._phase == "guard":
			draw.draw_line(kb.position + Vector2(kb.size.x * 0.5, -3), kb.position + Vector2(kb.size.x * 0.5, kb.size.y + 3), Color(1, 1, 1, 0.9), 2.0)
		draw.draw_rect(kb, Color(1, 1, 1, 0.55), false, 1.5)
	# the boss's health bar under the top box
	var bu = gw.boss_unit()
	if bu:
		var info: Dictionary = gw.boss_info()
		var frac := clampf(float(bu.hp) / maxf(1.0, float(bu.max_hp)), 0.0, 1.0)
		var bb := Rect2(cx - 280.0, 152.0, 560.0, 14.0)      # (below the top box's third row)
		draw.draw_rect(Rect2(bb.position - Vector2(8, 24), bb.size + Vector2(16, 30)), Color(0, 0, 0, 0.5))
		_text_c("%s %s%s" % [str(info["name"]).to_upper(), str(info["title"]), "   BEATEN!" if not bu.alive else ("   ANGRY!" if float(bu.get("rage") if bu.get("rage") != null else 0.0) > 0.5 else "")], Vector2(cx, 146), 16, Color(1, 0.82, 0.5))
		draw.draw_rect(bb, Color(0.12, 0.03, 0.03, 0.95))
		draw.draw_rect(Rect2(bb.position, Vector2(bb.size.x * frac, bb.size.y)), Color(0.95, 0.18, 0.1).lerp(Color(1.0, 0.62, 0.1), 1.0 - frac))
		draw.draw_rect(bb, Color(1, 1, 1, 0.55), false, 1.5)


func _goat_mission(u: Node) -> Array:
	var gw: Node = battle.goat_war
	var lines := ["TEAM"]
	if gw.finale and not gw.won:
		if gw.king and is_instance_valid(gw.king) and gw.king.alive and gw._phase == "guard":
			lines.append("SHOOT THE GRAND BILLY!  (%d m)" % int(u.global_position.distance_to(gw.king.global_position)))
			lines.append("He's by the comet with his Royal Guard and two goat tanks.")
			lines.append("Tanks, jets, rifles: everything you've got!")
			lines.append("Knock him down to HALF and see what he does...")
		elif gw.king and is_instance_valid(gw.king) and gw.king.alive and not gw._phase in ["counter", "strike"]:
			lines.append("BEAT THE GRAND BILLY, HAND TO HAND!  (%d m)" % int(u.global_position.distance_to(gw.king.global_position)))
			lines.append("Guns are jammed. 1 = KNIFE (quick), 2 = HEADBUTT (strong).")
			lines.append("Only a HEADBUTT can finish him off!" if gw.king.hp > 1.5 else "HE'S WOBBLING! HEADBUTT HIM NOW (2)!")
		elif gw._phase in ["counter", "strike"]:
			lines.append("HOLD ON! The Horde is coming over the hill!")
			lines.append("Help is on the way...")
		else:
			lines.append("THE GRAND BILLY IS DOWN!")
		return lines
	if gw.boss_alive():
		var bu = gw.boss_unit()
		var info: Dictionary = gw.boss_info()
		lines.append("BEAT %s!  (%d m)" % [str(info["name"]).to_upper(), int(u.global_position.distance_to(bu.global_position))])
		if bu.get("is_monster") != true:
			lines.append("Hit %s!" % str(info.get("weak_name", "it")))
			lines.append(str(info.get("how", "")) + ".")
			lines.append("It's very tough: everybody on it, keep shooting!")
			return lines
		lines.append("Shoot %s: triple damage!" % str(info.get("weak_name", "its weak spot")))
		lines.append("A RED CIRCLE on the ground = get out of there!")
		lines.append(_monster_hint(bu) if _monster_hint(bu) != "" else "Keep moving and keep shooting!")
		return lines
	var s: Dictionary = gw.cur()
	if s.is_empty():
		lines.append("%s IS FREE! %s" % [str(gw.level.get("place", "THE VALLEY")).to_upper(), "The goats are just goats again." if gw.level.get("final", false) else "The goats are beaten here."])
		return lines
	var where := "THE GOAT HQ" if s["hq"] else "SECTOR %d" % (gw.current + 1)
	if s["up"]:
		var d := int(u.global_position.distance_to(s["pos"]))
		lines.append("%s: SMASH THE GOAT STATUE  (%d m)" % [where, d])
		lines.append("Statue %d%%: use tank shells, rockets, missiles, bombs" % int(ceilf(100.0 * float(s["hp"]) / float(s["max"]))))
		lines.append("(bullets bounce off). Follow the yellow arrow.")
	else:
		var d := int(u.global_position.distance_to(s["pen_pos"]))
		lines.append("%s: FREE THE HOSTAGES  (%d m)" % [where, d])
		lines.append("Stand right next to the pen (on foot or in a vehicle).")
		lines.append("Clear the goats away from it first!")
	var gs: Dictionary = gw.guard()
	if not gs.is_empty() and not gw.goats_stopped():
		lines.append("Goats keep coming from their RED BARN (%d m):" % int(u.global_position.distance_to(gw.barn_center(gs))))
		lines.append("smash it, or beat %d more, and they stop!" % int(gs["reserve"]))
	if gw.level_now() > 0:
		lines.append("EVOLUTION %d: the goats are tougher now. Hurry!" % gw.level_now())
	else:
		lines.append("While a statue stands, the goats EVOLVE (green bar).")
	lines.append("Statue down + hostages free = sector liberated!")
	return lines


## Markers over the statues and pens: what's left of each statue, how many hostages wait, GO HERE on the one to
## do now (and an arrow at the edge of the screen when it's behind you).
func _draw_goat_markers(u: Node, sz: Vector2) -> void:
	var gw: Node = battle.goat_war
	var cr: Node = battle.cam_rig
	var s_now: Dictionary = gw.cur()
	for i in gw.sectors.size():
		var s: Dictionary = gw.sectors[i]
		var is_now: bool = i == gw.current and not gw.boss_alive()
		if s["liberated"] or not is_now:
			continue          # only the sector to take now (the top bar shows the others)
		var k := float(s["k"])
		if s["up"]:
			var top: Vector3 = (s["pos"] as Vector3) + Vector3(0, 18.0 * k, 0)
			_goat_marker(u, cr, sz, top, "STATUE %d%%" % int(ceilf(100.0 * float(s["hp"]) / float(s["max"]))), Color(1, 0.4, 0.3),
				is_now, float(s["hp"]) / float(s["max"]), "SMASH THE STATUE")
		if not s["open"]:
			var pp: Vector3 = (s["pen_pos"] as Vector3) + Vector3(0, 5.0, 0)
			_goat_marker(u, cr, sz, pp, "HOSTAGES: %d" % int(s["n"]), Color(0.55, 0.85, 1.0), is_now and not s["up"], -1.0, "FREE THE HOSTAGES")
	# the barn the goats come from (no GO HERE: the statue and the pen are the main jobs)
	var g: Dictionary = gw.guard()
	if not g.is_empty() and not gw.goats_stopped() and not gw.boss_alive() and not gw.finale:
		_goat_marker(u, cr, sz, (g["barn_pos"] as Vector3) + Vector3(0, 13.0, 0), "GOAT BARN %d%%" % int(ceilf(100.0 * float(g["barn_hp"]) / float(g["barn_max"]))),
			Color(1, 0.6, 0.3), false, float(g["barn_hp"]) / float(g["barn_max"]), "")
	if gw.boss_alive() and gw.boss_unit().get("is_monster") != true:
		# a boss in a vehicle: its name over it, and an arrow to it when it's behind you
		var bv: Node = gw.boss_unit()
		var btop: Vector3 = bv.global_position + Vector3.UP * 9.0
		var blabel := "%s  %d m" % [str(bv.pname).to_upper(), int(u.global_position.distance_to(bv.global_position))]
		if battle.cam_rig.in_front(btop):
			_text_c(blabel, battle.cam_rig.to_screen(btop), 18, Color(1, 0.45, 0.25))
		else:
			_edge_arrow(battle.cam_rig, btop, sz, blabel)
	elif gw.boss_alive():
		_draw_monster_markers(u, sz)        # the boss: its marker, and an arrow to it when it's behind you
	if gw.finale and gw._phase == "guard" and gw.king and is_instance_valid(gw.king) and gw.king.alive:
		_goat_marker(u, cr, sz, (gw.king.global_position as Vector3) + Vector3(0, 4.0, 0), "THE GRAND BILLY",
			Color(1, 0.75, 0.3), true, float(gw.king.hp) / maxf(1.0, float(gw.king.max_hp)), "THE GRAND BILLY")


func _goat_marker(u: Node, cr: Node, sz: Vector2, wp: Vector3, label: String, col: Color, go: bool, frac: float, arrow: String) -> void:
	var d := int(u.global_position.distance_to(wp))
	if not cr.in_front(wp):
		if go:
			_edge_arrow(cr, wp, sz, arrow)
		return
	var sp: Vector2 = cr.to_screen(wp)
	if sp.x < -40 or sp.x > sz.x + 40 or sp.y < -40 or sp.y > sz.y + 40:
		if go:
			_edge_arrow(cr, wp, sz, arrow)
		return
	if not go and d > 700:
		draw.draw_circle(sp, 4.0, col)
		return
	var r := 12.0
	var pts := PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0)])
	draw.draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
	pts.append(pts[0])
	draw.draw_polyline(pts, col, 2.0)
	_text_c(label, sp + Vector2(0, -r - 6), 15, col)
	_text_c("%d m" % d, sp + Vector2(0, r + 16), 13, Color(1, 1, 1, 0.85))
	if frac >= 0.0:
		draw.draw_rect(Rect2(sp.x - 30, sp.y + r + 22, 60, 5), Color(0, 0, 0, 0.6))
		draw.draw_rect(Rect2(sp.x - 30, sp.y + r + 22, 60 * frac, 5), col)
	if go:
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 180.0)
		draw.draw_arc(sp, r + 7.0, 0, TAU, 24, Color(1, 0.9, 0.3, pulse), 2.5)
		_text_c("GO HERE", sp + Vector2(0, -r - 26), 14, Color(1, 0.9, 0.3))


## Standing by a pen: how the freeing is going (or why it isn't).
func _draw_pen_bar(u: Node, sz: Vector2) -> void:
	var gw: Node = battle.goat_war
	for s in gw.sectors:
		if s["open"]:
			continue
		var pp: Vector3 = s["pen_pos"]
		var reach: float = gw.PEN_R_VEHICLE if u.is_vehicle else gw.PEN_R
		if u.global_position.distance_to(pp) > reach + 6.0 or u.air:
			continue
		var goats := 0
		for e in battle.units_near(pp, gw.PEN_GOAT_R):
			if e.alive and int(e.team) == int(battle.goats_team):
				goats += 1
		var text := "FREEING THE HOSTAGES... stay close!"
		var col := Color(1, 0.85, 0.4)
		if goats > 0:
			text = "GOATS TOO CLOSE! Clear them away from the pen (%d)" % goats
			col = Color(1, 0.45, 0.35)
		elif u.global_position.distance_to(pp) > reach:
			text = "Closer! Stand right next to the pen"
		_text_c(text, Vector2(sz.x * 0.5, 150), 20, col)
		var bw := 300.0
		var x0 := sz.x * 0.5 - bw * 0.5
		draw.draw_rect(Rect2(x0, 158, bw, 10), Color(0, 0, 0, 0.6))
		draw.draw_rect(Rect2(x0, 158, bw * float(s["prog"]), 10), Color(0.55, 0.85, 1.0))
		return


func _how_to_goat_short() -> String:
	var gw: Node = battle.goat_war
	return "%s\nHOW TO WIN: %d sectors, then their HQ. In each one SMASH THE GOAT STATUE (shells, rockets, missiles, bombs) and stand by the pen to FREE THE HOSTAGES.\nGoats keep coming from the RED BARN until you smash it. You lose if your army runs out of lives (%d now). Coins are kept even if you leave." % [
		str(gw.level.get("brief", "")), gw.sectors.size() - 1, int(battle.tickets[1])]


func _how_to_goat() -> String:
	var gw: Node = battle.goat_war
	return "%s\n\n%s\n\nHOW TO WIN: the goats hold %d sectors and their HQ. In each one, SMASH THE GOAT STATUE (tank shells, rockets, missiles, bombs: bullets bounce off) and FREE THE HOSTAGES (stand next to their pen with no goat close by). Then the sector is LIBERATED: you can deploy there, and the goats fall back to the next one.\nWhile a statue stands the goats EVOLVE: every level makes them tougher. Smashing a statue knocks their evolution back down and gives your army %d more lives; every freed hostage joins your army (+%d lives).\nTHE GOATS KEEP COMING BACK from a big RED BARN behind each sector. Smash the barn (shells, rockets, bombs) or beat the number of goats shown at the top, and no more come to that sector. At the HQ they give up once its statue is down.\nEverybody is on Blue against the goats. You have %d lives." % [
		str(gw.level.get("story", gw.level.get("desc", ""))), str(gw.level.get("brief", "")), gw.sectors.size() - 1, gw.STATUE_LIVES, gw.HOSTAGE_LIVES, int(battle.tickets[1])]
