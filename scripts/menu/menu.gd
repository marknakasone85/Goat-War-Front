extends Control
## The main menu: Campaign (the tournament: beat all six factions), Quick Battle, Play on Wi-Fi
## (host or join, then the lobby), Garage (spend coins on upgrades), Settings.

const GD := preload("res://scripts/data/game_data.gd")

var _content: Control
var _coins: Label
var _status: Label
var _sel_faction := 0
var _sel_monster := -1         # Monster Hunt stage picked on its page (-1 = the next one)
var _sel_map := "valley"
var _sel_diff := "normal"
var _sel_vehicle := "mbt"
var _hosts_box: VBoxContainer
var _lobby_box: VBoxContainer
var _page := "main"
var _sel_type := "versus"      # Wi-Fi battle type: versus, together, campaign, monster
var _sel_fight := "force"      # flags (capture) or force (Force on Force: a straight fight)


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Sfx.has_method("music_play"):
		Sfx.music_play("menu")
	_sel_faction = mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1)
	_build()
	Net.roster_changed.connect(func() -> void:
		if _page == "lobby" or _page == "wifi":
			_show(_page))
	Net.hosts_changed.connect(func() -> void:
		if _page == "wifi":
			_fill_hosts())
	Net.status.connect(func(t: String) -> void:
		_status.text = t
		if Net.is_online():
			_show("lobby"))
	if Net.last_status != "":
		_status.text = Net.last_status
	if Net.is_online():
		_show("lobby")
	else:
		_show("main")
	# test flags: go straight into a battle
	if Settings.has_arg("solo") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "quick", "map": Settings.arg("map", "valley"), "difficulty": Settings.arg("difficulty", "normal"), "fight": Settings.arg("fight", "flags")})
	elif Settings.has_arg("monster") and not Settings.has_arg("host") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "monster", "stage": int(Settings.arg("monster", "0"))})
	elif Settings.has_arg("campaign") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "campaign", "faction": int(Settings.arg("campaign", "0"))})
	elif Settings.has_arg("host"):
		var why := Net.host_game()
		if why == "":
			_sel_map = Settings.arg("map", "valley")
			_sel_type = "monster" if Settings.has_arg("hunt") else ("together" if Settings.has_arg("together") else "versus")
			_sel_fight = Settings.arg("fight", "force")
			Net.lobby_cfg = _lobby_cfg()
			_show("lobby")
			if Settings.has_arg("autostart"):
				get_tree().create_timer(float(Settings.arg("autostart", "3"))).timeout.connect(Net.start_battle)
	elif Settings.has_arg("join"):
		Net.join_game(Settings.arg("join"))
	if Settings.has_arg("probe-menu"):
		_probe_menu.call_deferred()
	if Settings.has_arg("screenshot") and not Settings.has_arg("solo") and not Settings.has_arg("campaign"):
		get_tree().create_timer(float(Settings.arg("shot-delay", "2"))).timeout.connect(func() -> void:
			if Settings.has_arg("page"):
				_show(Settings.arg("page"))
				await get_tree().create_timer(0.5).timeout
			get_viewport().get_texture().get_image().save_png(Settings.arg("screenshot"))
			if Settings.has_arg("quit-after-shot"):
				Settings.quit_game())


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sh := ShaderMaterial.new()
	var s := Shader.new()
	s.code = """shader_type canvas_item;
void fragment() {
	vec2 uv = UV;
	vec3 top = vec3(0.10, 0.12, 0.14);
	vec3 bot = vec3(0.30, 0.20, 0.12);
	vec3 c = mix(top, bot, smoothstep(0.0, 1.0, uv.y));
	float hills = 0.72 + 0.05 * sin(uv.x * 9.0) + 0.03 * sin(uv.x * 23.0 + 1.0);
	if (uv.y > hills) c = mix(c, vec3(0.07, 0.08, 0.06), 0.85);
	float glow = exp(-pow((uv.y - hills) * 12.0, 2.0)) * 0.35;
	c += vec3(0.9, 0.45, 0.15) * glow;
	COLOR = vec4(c, 1.0);
}"""
	sh.shader = s
	bg.material = sh
	add_child(bg)
	var title := Label.new()
	title.text = "JACOB'S WAR FRONT"
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(1, 0.86, 0.45))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	title.add_theme_constant_override("outline_size", 10)
	title.position = Vector2(60, 40)
	add_child(title)
	var sub := Label.new()
	sub.text = "Tanks, helicopters, jets and soldiers. Red against Blue.   v" + GD.GAME_VERSION
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	sub.position = Vector2(64, 120)
	add_child(sub)
	var left := VBoxContainer.new()
	left.position = Vector2(60, 190)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 12)
	add_child(left)
	for item in [["CAMPAIGN", "campaign"], ["MONSTER HUNT", "monsters"], ["QUICK BATTLE", "quick"], ["PLAY ON WI-FI", "wifi"], ["GARAGE", "garage"], ["WEAPONS GUIDE", "weapons"], ["SETTINGS", "settings"], ["QUIT", "quit"]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(300, 54)
		b.add_theme_font_size_override("font_size", 24)
		var page: String = item[1]
		b.pressed.connect(func() -> void:
			Sfx.play2d("ui_click")
			if page == "quit":
				Settings.quit_game()
			else:
				_show(page))
		left.add_child(b)
	_coins = Label.new()
	_coins.add_theme_font_size_override("font_size", 22)
	_coins.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	_coins.position = Vector2(64, 722)
	add_child(_coins)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.add_theme_color_override("font_color", Color(1, 0.7, 0.5))
	_status.position = Vector2(64, 760)
	_status.custom_minimum_size = Vector2(360, 0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(_status)
	var panel := PanelContainer.new()
	panel.position = Vector2(430, 190)
	panel.custom_minimum_size = Vector2(1080, 640)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.06, 0.82)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(1036, 596)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED     # long text wraps instead
	panel.add_child(scroll)
	_scroll = scroll
	_content = VBoxContainer.new()
	_content.custom_minimum_size = Vector2(1020, 0)
	_content.add_theme_constant_override("separation", 10)
	scroll.add_child(_content)


var _scroll: ScrollContainer


## --probe-menu: open every page and list the buttons you'd have to scroll (or that are off the window) to reach.
func _probe_menu() -> void:
	var pages := ["main", "campaign", "monsters", "quick", "quick:flags", "quick:assault", "wifi", "garage", "weapons", "settings"]
	if Net.is_online():
		pages = ["lobby:versus:force", "lobby:versus:flags", "lobby:versus:assault", "lobby:together:force", "lobby:campaign:force", "lobby:monster:force"]
	for pg in pages:
		var bits: PackedStringArray = str(pg).split(":")
		if bits[0] == "quick" and bits.size() > 1:
			_sel_fight = bits[1]
			if bits[1] == "assault":
				_sel_map = "dunetown"
		if bits[0] == "lobby":
			_sel_type = bits[1]
			_sel_fight = bits[2]
			_sel_map = "dunetown" if bits[2] == "assault" else "valley"
		_show(bits[0])
		for k in range(3):
			await get_tree().process_frame
		var vr := get_viewport().get_visible_rect()
		var sr := _scroll.get_global_rect()
		var hidden := []
		for b in _content.find_children("*", "BaseButton", true, false):
			var r: Rect2 = (b as Control).get_global_rect()
			if not sr.encloses(r) or not vr.encloses(r):
				hidden.append("%s %s" % [str(b.get("text")).replace("\n", " ").substr(0, 24), str(Rect2(r.position.round(), r.size.round()))])
		print("MENUPAGE %s content=%d visible=%s buttons=%d need_scroll=%d %s" % [pg, int(_content.get_combined_minimum_size().y), str(Rect2(sr.position.round(), sr.size.round())),
			_content.find_children("*", "BaseButton", true, false).size(), hidden.size(), str(hidden)])
	Settings.quit_game()


func _process(_dt: float) -> void:
	_coins.text = "Coins: %d" % Profile.coins()


func _clear() -> void:
	for c in _content.get_children():
		c.queue_free()


func _h(t: String, size := 26, col := Color(1, 0.85, 0.4)) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	_content.add_child(l)
	return l


func _btn(t: String, cb: Callable, parent: Node = null, w := 240.0) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(w, 46)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(func() -> void:
		Sfx.play2d("ui_click")
		cb.call())
	(parent if parent else _content).add_child(b)
	return b


func _show(page: String) -> void:
	_page = page
	_clear()
	if page != "wifi":
		Net.stop_listening()
	match page:
		"main": _page_main()
		"campaign": _page_campaign()
		"monsters": _page_monsters()
		"quick": _page_quick()
		"wifi": _page_wifi()
		"lobby": _page_lobby()
		"garage": _page_garage()
		"weapons": _page_weapons()
		"settings": _page_settings()


func _page_main() -> void:
	_h("Welcome, %s!" % Profile.player_name())
	_h("Pick a team, a soldier and almost any military vehicle: main battle tanks, light tanks, infantry fighting vehicles, armoured cars, jeeps, anti-air tanks, attack and scout helicopters, fighter jets and ground-attack jets.\n\nCapture the flags (A to E) to drain the other team's tickets. Bots fill every empty seat, so a battle is always 16 against 16.\n\nWin coins in battle and spend them in the Garage. Beat all six factions in the Campaign to win the tournament.", 18, Color(0.88, 0.9, 0.92))
	var st := Profile.data
	_h("Battles %d   Wins %d   Tournament: %d of %d factions beaten%s   Monsters: %d of %d beaten%s" % [int(st.get("battles", 0)), int(st.get("wins", 0)), Profile.campaign_stage(), GD.FACTIONS.size(), "   CHAMPION!" if st.get("champion", false) else "",
		Profile.monster_stage(), GD.MONSTER_STAGES.size(), "   MONSTER HUNTERS!" if st.get("monster_hunter", false) else ""], 18, Color(0.7, 0.85, 1))
	_h("NEW: CITY ASSAULT (in Quick Battle): storm a town, buildings crumble! And MONSTER HUNT: everybody together against giant monsters.", 18, Color(1, 0.7, 0.45))
	_h("Controls: W A S D drive or walk, the mouse aims (the turret follows), left click fires, Q (or right click) switches the gunner's sight or scope on and off and Z zooms it, 1 2 3 or the mouse wheel change weapon, E gets in and out of vehicles, Space and Shift fly a helicopter up and down, F fires flares, Tab shows the scores, M the big map, Esc the menu.", 15, Color(0.7, 0.72, 0.75))


func _page_campaign() -> void:
	_h("THE TOURNAMENT")
	_h("Your army fights the six factions one by one, each on its home ground: Force on Force, a straight fight with no flags. Beat them all to become champions. The first factions are the easiest.", 17, Color(0.85, 0.85, 0.85))
	var stage := Profile.campaign_stage()
	# the big button first, so it's always on screen (the list below picks who it fights)
	var fb := _btn("FIGHT %s" % str(GD.FACTIONS[_sel_faction]["name"]).to_upper(), func() -> void:
		Net.start_offline({"mode": "campaign", "faction": _sel_faction}), null, 500.0)
	fb.custom_minimum_size = Vector2(500, 56)
	for i in range(GD.FACTIONS.size()):
		var f: Dictionary = GD.FACTIONS[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		_content.add_child(row)
		var state := "BEATEN" if i < stage else ("NEXT" if i == stage else "LOCKED")
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = i == _sel_faction
		b.disabled = i > stage
		b.custom_minimum_size = Vector2(780, 60)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 16)
		b.text = "%d. %s   (%s, bots skill %d%%)   %s\n     %s" % [i + 1, f["name"], str(f["biome"]).capitalize(), int(float(f["skill"]) * 100), state, f["desc"]]
		var idx := i
		b.pressed.connect(func() -> void:
			_sel_faction = idx
			_show("campaign"))
		row.add_child(b)
	if Profile.data.get("champion", false):
		_h("YOU ARE THE TOURNAMENT CHAMPIONS! Replay any faction for coins.", 20, Color(1, 0.9, 0.4))


func _page_monsters() -> void:
	_h("MONSTER HUNT")
	_h("Your whole army (people and bots, all on Blue) against giant monsters. Each has ONE big health bar, a GLOWING WEAK SPOT that takes triple damage, and attacks you can see coming: a red circle on the ground means GET OUT! Beat them in order.", 17, Color(0.85, 0.85, 0.85))
	var stage := Profile.monster_stage()
	var top := mini(stage, GD.MONSTER_STAGES.size() - 1)
	if _sel_monster < 0 or _sel_monster > top:
		_sel_monster = top
	var sel: Dictionary = GD.MONSTER_STAGES[_sel_monster]
	# the big button first, so it's always on screen (the list below picks the stage)
	var fb := _btn("HUNT %s" % str(sel["name"]).to_upper(), func() -> void:
		Net.start_offline({"mode": "monster", "stage": _sel_monster}), null, 500.0)
	fb.custom_minimum_size = Vector2(500, 56)
	for i in range(GD.MONSTER_STAGES.size()):
		var st: Dictionary = GD.MONSTER_STAGES[i]
		var state := "BEATEN" if i < stage else ("NEXT" if i == stage else "LOCKED")
		var first: Dictionary = GD.MONSTERS[str(st["monsters"][0])]
		var desc := str(st.get("desc", first["desc"]))
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = i == _sel_monster
		b.disabled = i > stage
		b.custom_minimum_size = Vector2(860, 54)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 16)
		b.text = "%d. %s   (%s)   %s\n     %s" % [i + 1, str(st["name"]), str(GD.map_by_id(str(st["map"]))["name"]), state, desc]
		var idx := i
		b.pressed.connect(func() -> void:
			_sel_monster = idx
			_show("monsters"))
		_content.add_child(b)
	for id in sel["monsters"]:
		var info: Dictionary = GD.MONSTERS[str(id)]
		_h("HOW TO BEAT %s: %s" % [str(info["name"]).to_upper(), str(info["how"])], 16, Color(1, 0.8, 0.55))
		_h("Good against it: %s" % str(info["good"]), 15, Color(0.75, 0.9, 1))
	_h("To hunt together with friends, choose PLAY ON WI-FI > HOST A GAME > MONSTER HUNT TOGETHER.", 15, Color(0.7, 0.72, 0.75))
	if Profile.data.get("monster_hunter", false):
		_h("YOU BEAT EVERY MONSTER! MONSTER HUNTERS! Hunt any of them again for coins.", 20, Color(1, 0.9, 0.4))


func _page_quick() -> void:
	_h("QUICK BATTLE")
	_h("Pick the kind of battle and a map. You choose your team when the battle starts.", 17, Color(0.85, 0.85, 0.85))
	_fight_row()
	if _sel_fight == "assault":
		_h("CITY ASSAULT: everybody on Blue storms a town. The enemy hides in the buildings (windows, roofs) and has tanks in the streets: destroy every one of them. Shells and rockets knock walls down and whole floors come crashing down! The animals just run away.", 15, Color(1, 0.8, 0.55))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_content.add_child(grid)
	for m in (GD.TOWNS if _sel_fight == "assault" else GD.MAPS):
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = m["id"] == _sel_map
		b.custom_minimum_size = Vector2(500, 62)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART      # a long description wraps (it used to push off the panel)
		b.add_theme_font_size_override("font_size", 16)
		b.text = "%s\n%s" % [m["name"], m["desc"]]
		var id: String = m["id"]
		b.pressed.connect(func() -> void:
			_sel_map = id
			_show("quick"))
		grid.add_child(b)
	_diff_row()
	_btn("START BATTLE", func() -> void:
		Net.start_offline({"mode": "quick", "map": _sel_map, "difficulty": _sel_diff, "fight": _sel_fight}), null, 500.0)


func _fight_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_content.add_child(row)
	var l := Label.new()
	l.text = "Battle:"
	l.add_theme_font_size_override("font_size", 18)
	row.add_child(l)
	for f in [["force", "FORCE ON FORCE\n(a straight fight, no flags)"], ["flags", "CAPTURE THE FLAGS\n(A to E)"], ["assault", "CITY ASSAULT\n(storm a town together)"]]:
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = f[0] == _sel_fight
		b.text = f[1]
		b.custom_minimum_size = Vector2(270, 56)
		var ff: String = f[0]
		b.pressed.connect(func() -> void:
			_sel_fight = ff
			# a town for City Assault, an open map for the others
			var is_town := false
			for tw in GD.TOWNS:
				if tw["id"] == _sel_map:
					is_town = true
			if ff == "assault" and not is_town:
				_sel_map = str(GD.TOWNS[0]["id"])
			elif ff != "assault" and is_town:
				_sel_map = "valley"
			if _page == "lobby" and Net.is_host():
				Net.set_lobby(_lobby_cfg())
			_show(_page))
		row.add_child(b)


func _diff_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_content.add_child(row)
	var l := Label.new()
	l.text = "Bots:"
	l.add_theme_font_size_override("font_size", 18)
	row.add_child(l)
	for d in ["easy", "normal", "hard"]:
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = d == _sel_diff
		b.text = d.capitalize()
		b.custom_minimum_size = Vector2(140, 42)
		var dd: String = d
		b.pressed.connect(func() -> void:
			_sel_diff = dd
			if _page == "lobby" and Net.is_host():
				Net.set_lobby(_lobby_cfg())
			_show(_page))
		row.add_child(b)


func _page_wifi() -> void:
	if Net.is_online():
		_show("lobby")
		return
	_h("PLAY ON WI-FI")
	_h("Everyone on the same home Wi-Fi, each with the game on their own computer. One person hosts; the others join. Up to %d people; bots fill the other seats." % GD.MAX_PLAYERS, 17, Color(0.85, 0.85, 0.85))
	_btn("HOST A GAME", func() -> void:
		var why := Net.host_game()
		if why != "":
			_status.text = why
		else:
			Net.lobby_cfg = {"mode": "wifi", "map": _sel_map, "difficulty": _sel_diff}
			_show("lobby"), null, 400.0)
	_h("Games on your Wi-Fi:", 20)
	_hosts_box = VBoxContainer.new()
	_content.add_child(_hosts_box)
	if not Net.start_listening():
		_h("(Can't look for games: is the game open twice on this computer?)", 15, Color(1, 0.6, 0.5))
	_fill_hosts()
	var row := HBoxContainer.new()
	_content.add_child(row)
	var ip := LineEdit.new()
	ip.placeholder_text = "or type the host's address, e.g. 192.168.1.20"
	ip.custom_minimum_size = Vector2(460, 44)
	row.add_child(ip)
	_btn("JOIN", func() -> void:
		var why := Net.join_game(ip.text)
		if why != "":
			_status.text = why, row, 160.0)


func _fill_hosts() -> void:
	if _hosts_box == null or not is_instance_valid(_hosts_box):
		return
	for c in _hosts_box.get_children():
		c.queue_free()
	if Net.found_hosts.is_empty():
		var l := Label.new()
		l.text = "Looking... (the host must press HOST A GAME)"
		l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
		_hosts_box.add_child(l)
	for sid in Net.found_hosts:
		var h: Dictionary = Net.found_hosts[sid]
		var ipaddr: String = h["ip"]
		_btn("JOIN %s's game   (%d people, %s%s)" % [h["host"], int(h["players"]), h["map"], ", battle on" if h["in_game"] else ""], func() -> void:
			var why := Net.join_game(ipaddr)
			if why != "":
				_status.text = why, _hosts_box, 700.0)


func _page_lobby() -> void:
	if not Net.is_online():
		_show("wifi")
		return
	var host := Net.is_host()
	_h("WI-FI LOBBY")
	if host:
		var addrs := Net.local_addresses()
		_h("You're hosting. Friends see this game under PLAY ON WI-FI, or type %s" % (" or ".join(addrs) if not addrs.is_empty() else "this computer's address"), 17, Color(0.8, 0.9, 1))
	# START and LEAVE first, side by side, so they're always on screen (the rest of the page can be long)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 14)
	_content.add_child(acts)
	if host:
		_btn("START THE BATTLE", func() -> void:
			Net.set_lobby(_lobby_cfg())
			Net.start_battle(), acts, 500.0)
	else:
		var wl := Label.new()
		wl.text = "Waiting for the host to start the battle..."
		wl.add_theme_font_size_override("font_size", 18)
		wl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
		acts.add_child(wl)
	_btn("LEAVE", func() -> void:
		Net.leave(false)
		_show("wifi"), acts, 200.0)
	var names := []
	for pid in Net.players:
		names.append("%s%s" % [Net.player_name(int(pid)), " (host)" if int(pid) == 1 else ""])
	_h("People here (%d): %s" % [names.size(), ", ".join(names)], 18, Color(0.9, 0.9, 0.9))
	var cfg: Dictionary = Net.lobby_cfg
	_h(_lobby_line(cfg), 20, Color(0.85, 1, 0.85))
	if host:
		_h("Battle type:", 18)
		var tr := HBoxContainer.new()
		tr.add_theme_constant_override("separation", 10)
		_content.add_child(tr)
		var nxt := mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1)
		var nxm := mini(Profile.monster_stage(), GD.MONSTER_STAGES.size() - 1)
		for t in [["versus", "RED vs BLUE\n(fair teams)"], ["together", "TOGETHER\nvs THE BOTS"],
				["campaign", "CAMPAIGN TOGETHER\n(next: %s)" % GD.FACTIONS[nxt]["name"]],
				["monster", "MONSTER HUNT TOGETHER\n(next: %s)" % GD.MONSTER_STAGES[nxm]["name"]]]:
			var b := Button.new()
			b.toggle_mode = true
			b.button_pressed = _sel_type == t[0]
			b.text = t[1]
			b.custom_minimum_size = Vector2(250, 60)
			var tt: String = t[0]
			b.pressed.connect(func() -> void:
				_sel_type = tt
				Net.set_lobby(_lobby_cfg())
				_show("lobby"))
			tr.add_child(b)
		if _sel_type == "monster":
			var mst: Dictionary = GD.MONSTER_STAGES[nxm]
			for id in mst["monsters"]:
				var info: Dictionary = GD.MONSTERS[str(id)]
				_h("HOW TO BEAT %s: %s" % [str(info["name"]).to_upper(), str(info["how"])], 15, Color(1, 0.8, 0.55))
		if _sel_type != "campaign" and _sel_type != "monster":
			var grid := GridContainer.new()
			grid.columns = 3
			_content.add_child(grid)
			for m in (GD.TOWNS if _sel_fight == "assault" else GD.MAPS):
				var id: String = m["id"]
				var mb := _btn(str(m["name"]), func() -> void:
					_sel_map = id
					Net.set_lobby(_lobby_cfg())
					_show("lobby"), grid, 320.0)
				mb.toggle_mode = true
				mb.button_pressed = id == _sel_map
			_fight_row()
			_diff_row()
		Net.lobby_cfg = _lobby_cfg()


func _lobby_cfg() -> Dictionary:
	if _sel_type == "monster":
		return {"mode": "monster", "stage": mini(Profile.monster_stage(), GD.MONSTER_STAGES.size() - 1), "difficulty": _sel_diff, "map": _sel_map}
	if _sel_type == "campaign":
		return {"mode": "campaign", "faction": mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1), "difficulty": _sel_diff, "map": _sel_map}
	return {"mode": "wifi", "map": _sel_map, "difficulty": _sel_diff, "together": _sel_type == "together", "fight": _sel_fight}


static func _lobby_line(cfg: Dictionary) -> String:
	if str(cfg.get("mode", "")) == "monster":
		var st: Dictionary = GD.monster_stage(int(cfg.get("stage", 0)))
		return "Monster hunt together: everyone against %s (%s)" % [str(st["name"]), str(GD.map_by_id(str(st["map"]))["name"])]
	if str(cfg.get("mode", "")) == "campaign":
		var f: Dictionary = GD.faction(int(cfg.get("faction", 0)))
		return "Campaign together: everyone against the %s (%s)" % [f["name"], str(f["biome"]).capitalize()]
	if str(cfg.get("fight", "")) == "assault":
		return "City Assault together: everyone storms %s   Defenders: %s" % [GD.town_by_id(str(cfg.get("map", "dunetown")))["name"], str(cfg.get("difficulty", "normal")).capitalize()]
	var kind := "Together vs the bots (all people on Blue)" if cfg.get("together", false) else "Red vs Blue (people split into fair teams)"
	kind += ",  " + ("Force on Force" if str(cfg.get("fight", "flags")) == "force" else "Capture the flags")
	return "%s   Map: %s   Bots: %s" % [kind, GD.map_by_id(str(cfg.get("map", "valley")))["name"], str(cfg.get("difficulty", "normal")).capitalize()]


func _page_garage() -> void:
	_h("GARAGE")
	_h("Upgrade each vehicle with coins from battles. Upgrades work in every battle, Wi-Fi ones too.", 17, Color(0.85, 0.85, 0.85))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_content.add_child(row)
	var list := VBoxContainer.new()
	row.add_child(list)
	for id in GD.VEHICLE_ORDER:
		var vid: String = id
		var b := _btn(str(GD.VEHICLES[id]["name"]), func() -> void:
			_sel_vehicle = vid
			_show("garage"), list, 300.0)
		b.toggle_mode = true
		b.button_pressed = id == _sel_vehicle
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	row.add_child(info)
	var v: Dictionary = GD.VEHICLES[_sel_vehicle]
	var name_l := Label.new()
	name_l.text = str(v["name"])
	name_l.add_theme_font_size_override("font_size", 26)
	info.add_child(name_l)
	var d := Label.new()
	d.text = str(v["desc"])
	d.autowrap_mode = TextServer.AUTOWRAP_WORD
	d.custom_minimum_size = Vector2(640, 0)
	d.add_theme_font_size_override("font_size", 16)
	info.add_child(d)
	var stats := Label.new()
	var wnames := []
	for w in v["weapons"]:
		wnames.append(GD.WEAPONS[w]["name"])
	stats.text = "Health %d   Top speed %d km/h   Armour (front) %d mm\nWeapons: %s" % [int(v["hp"]), int(float(v["max_speed"]) * 3.6), int(v["armor"][0]), ", ".join(wnames)]
	stats.add_theme_font_size_override("font_size", 15)
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats.custom_minimum_size = Vector2(640, 0)
	info.add_child(stats)
	for k in GD.UPGRADES:
		var lv := Profile.upgrade_level(_sel_vehicle, k)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 12)
		info.add_child(r)
		var l := Label.new()
		l.text = "%s  %s  (%s)" % [GD.UPGRADES[k]["name"], "*".repeat(lv) + "-".repeat(GD.UPGRADE_PRICES.size() - lv), GD.UPGRADES[k]["desc"]]
		l.custom_minimum_size = Vector2(420, 0)
		l.add_theme_font_size_override("font_size", 16)
		r.add_child(l)
		var kk: String = k
		if lv >= GD.UPGRADE_PRICES.size():
			var m := Label.new()
			m.text = "MAX"
			r.add_child(m)
		else:
			var price: int = GD.UPGRADE_PRICES[lv]
			var b := _btn("BUY  %d coins" % price, func() -> void:
				if Profile.buy_upgrade(_sel_vehicle, kk):
					Sfx.play2d("ui_buy")
				else:
					_status.text = "Not enough coins yet."
				_show("garage"), r, 200.0)
			b.disabled = Profile.coins() < price


## How every weapon works: the four ways weapons aim, then each vehicle and soldier with its weapons.
func _page_weapons() -> void:
	_h("WEAPONS GUIDE")
	for k in GD.WEAPON_KINDS:
		_h(str(k[0]), 19, Color(1, 0.85, 0.4))
		_h(str(k[1]), 16, Color(0.88, 0.9, 0.92))
	_h("EVERY SOLDIER AND VEHICLE", 22)
	for cid in GD.CLASS_ORDER:
		_weapons_of(str(GD.CLASSES[cid]["name"]), GD.CLASSES[cid]["weapons"] + (["atgm_man", "satchel"] if cid == "engineer" else []))
	for vid in GD.VEHICLE_ORDER:
		_weapons_of(str(GD.VEHICLES[vid]["name"]), GD.VEHICLES[vid]["weapons"])


func _weapons_of(title: String, ids: Array) -> void:
	_h(title, 18, Color(0.7, 0.85, 1))
	for i in range(ids.size()):
		var wid := str(ids[i])
		_h("   %d  %s: %s  Good against: %s." % [i + 1, str(GD.weapon(wid).get("name", wid)), str(GD.WEAPON_HOW.get(wid, "")), str(GD.WEAPON_GOOD.get(wid, ""))], 15, Color(0.85, 0.87, 0.9))


func _page_settings() -> void:
	_h("SETTINGS")
	var nr := HBoxContainer.new()
	_content.add_child(nr)
	var nl := Label.new()
	nl.text = "Your name: "
	nl.add_theme_font_size_override("font_size", 18)
	nr.add_child(nl)
	var ne := LineEdit.new()
	ne.text = Profile.player_name()
	ne.max_length = 16
	ne.custom_minimum_size = Vector2(300, 40)
	ne.text_changed.connect(func(t: String) -> void:
		Profile.data["name"] = t.strip_edges() if t.strip_edges() != "" else "Soldier"
		Profile.save())
	nr.add_child(ne)
	_slider("Mouse speed", 0.0006, 0.006, Settings.mouse_sensitivity, func(x: float) -> void: Settings.mouse_sensitivity = x)
	_slider("Volume", 0.0, 1.0, Settings.master_volume, func(x: float) -> void:
		Settings.master_volume = x
		Settings.apply_audio())
	_slider("Music", 0.0, 1.0, Settings.music_volume, func(x: float) -> void:
		Settings.music_volume = x
		if Sfx.has_method("set_music_volume"):
			Sfx.set_music_volume(x))
	_slider("Field of view", 55.0, 95.0, Settings.fov, func(x: float) -> void: Settings.fov = x)
	var qr := HBoxContainer.new()
	_content.add_child(qr)
	for q in [[0, "Low"], [1, "High"], [2, "Ultra"]]:
		var b := Button.new()
		b.toggle_mode = true
		b.text = "Graphics: " + q[1]
		b.button_pressed = Settings.quality == q[0]
		b.custom_minimum_size = Vector2(200, 42)
		var qq: int = q[0]
		b.pressed.connect(func() -> void:
			Settings.quality = qq
			Settings.save()
			_show("settings"))
		qr.add_child(b)
	var inv := CheckBox.new()
	inv.text = "Invert mouse up/down"
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on: bool) -> void:
		Settings.invert_y = on
		Settings.save())
	_content.add_child(inv)


func _slider(label: String, lo: float, hi: float, val: float, cb: Callable) -> void:
	var r := HBoxContainer.new()
	_content.add_child(r)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(200, 0)
	l.add_theme_font_size_override("font_size", 18)
	r.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 200.0
	s.value = val
	s.custom_minimum_size = Vector2(400, 30)
	s.value_changed.connect(func(x: float) -> void:
		cb.call(x)
		Settings.save())
	r.add_child(s)
