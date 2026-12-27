extends Control
## The main menu: Campaign (the tournament: beat all six factions), Quick Battle, Play on Wi-Fi
## (host or join, then the lobby), Garage (spend coins on upgrades), Settings.

const GetReady := preload("res://scripts/menu/get_ready.gd")
const Intro := preload("res://scripts/menu/intro.gd")
const Licences := preload("res://scripts/menu/licences.gd")
const GD := preload("res://scripts/data/game_data.gd")

var _content: Control
var _coins: Label
var _status: Label
var _sel_faction := 0
var _sel_monster := -1         # Monster Hunt stage picked on its page (-1 = the next one)
var _sel_map := "valley"
var _sel_diff := ""
var _sel_vehicle := "mbt"
var _hosts_box: VBoxContainer
var _lobby_box: VBoxContainer
var _page := "main"
var _side := {}          # page id -> its button on the left (greyed out while in a Wi-Fi game)
const SOLO_PAGES := ["goats", "campaign", "monsters", "quick", "wifi"]   # these would leave a Wi-Fi game
var _sel_type := "versus"      # Wi-Fi battle type: versus, together, campaign, monster
var _sel_fight := "force"      # flags (capture) or force (Force on Force: a straight fight)


func _ready() -> void:
	_sel_diff = Settings.difficulty if _sel_diff == "" else _sel_diff
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Settings.apply_render_scale(get_viewport())          # (as in a battle: what get_ready.gd made ready fits here too)
	if Sfx.has_method("music_play"):
		Sfx.music_play("menu")
	_sel_faction = mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1)
	_build()
	# Method callables, never lambdas, on the autoload's signals: Godot drops a method connection when the menu is
	# freed, but a lambda stays connected, and calling it after the menu is gone CRASHED the exported game (2.0.1:
	# NEXT LEVEL from the end screen, and any battle started after a battle in 2.0.0).
	Net.roster_changed.connect(_on_roster_changed)
	Net.hosts_changed.connect(_on_hosts_changed)
	Net.status.connect(_on_net_status)
	if Net.last_status != "":
		_status.text = Net.last_status
	if Net.is_online():
		_show("lobby")
	else:
		var page: String = GetReady.then if GetReady.then != "" else "main"
		GetReady.then = ""
		_show(page)
	# test flags: go straight into a battle
	if Settings.has_arg("intro") and not Net.in_game and Net.last_status == "":          # as if PLAY was pressed for the first time
		_show.call_deferred("goats")
		get_tree().create_timer(1.0).timeout.connect(_play_goats)
	if Settings.has_arg("goat-level") and not Settings.has_arg("host") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "goat", "level": int(Settings.arg("goat-level", "0")), "difficulty": Settings.arg("difficulty", "normal")})
	elif Settings.has_arg("solo") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "quick", "map": Settings.arg("map", "valley"), "difficulty": Settings.arg("difficulty", "normal"), "fight": Settings.arg("fight", "flags"), "practice": Settings.has_arg("practice")})
	elif Settings.has_arg("monster") and not Settings.has_arg("host") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "monster", "stage": int(Settings.arg("monster", "0"))})
	elif Settings.has_arg("campaign") and not Net.in_game:
		Net.start_offline.call_deferred({"mode": "campaign", "faction": int(Settings.arg("campaign", "0"))})
	elif Settings.has_arg("host"):
		var why := Net.host_game()
		if why != "":
			print("NET can't host: ", why)
		if why == "":
			_sel_map = Settings.arg("map", "valley")
			_sel_type = "goat" if Settings.has_arg("goatwar") else ("monster" if Settings.has_arg("hunt") else ("together" if Settings.has_arg("together") else "versus"))
			_sel_fight = Settings.arg("fight", "force")
			Net.lobby_cfg = _lobby_cfg()
			_show("lobby")
			if Settings.has_arg("autostart"):
				get_tree().create_timer(float(Settings.arg("autostart", "3"))).timeout.connect(Net.start_battle)
	elif Settings.has_arg("join"):
		Net.join_game(Settings.arg("join"), Settings.arg("code", ""))
	if Settings.has_arg("wifi-page") and not Net.is_online():
		_show.call_deferred("wifi")          # test: sit on the Wi-Fi page (--press-join presses its JOIN button)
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
	# behind everything: a living 3D picture of our army facing the goats (menu_scene.gd)
	var scene = load("res://scripts/menu/menu_scene.gd")
	if scene and not Settings.has_arg("no-menu-scene"):
		var diorama: Node3D = scene.new()
		diorama.name = "Diorama"
		add_child(diorama)
	# a dark shade on the left (behind the buttons) and the bottom, so the text stays easy to read
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := ShaderMaterial.new()
	var s := Shader.new()
	s.code = """shader_type canvas_item;
void fragment() {
	vec2 uv = UV;
	float left = 1.0 - smoothstep(0.0, 0.3, uv.x);
	float top = 1.0 - smoothstep(0.0, 0.16, uv.y);
	float bottom = smoothstep(0.82, 1.0, uv.y);
	float a = clamp(max(max(left * 0.75, top * 0.55), bottom * 0.6), 0.0, 0.8);
	COLOR = vec4(0.02, 0.025, 0.02, a);
}"""
	sh.shader = s
	bg.material = sh
	add_child(bg)
	var title := Label.new()
	title.text = "GOAT WAR FRONT"
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(1, 0.86, 0.45))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	title.add_theme_constant_override("outline_size", 10)
	title.position = Vector2(60, 40)
	add_child(title)
	var sub := Label.new()
	sub.text = "Jacob's War Front, part 2: the goats have evolved, and they've taken over the world.   v" + GD.GAME_VERSION
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	sub.position = Vector2(64, 120)
	add_child(sub)
	var left := VBoxContainer.new()
	left.position = Vector2(60, 190)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 9)
	add_child(left)
	for item in [["GOAT WAR", "goats"], ["CAMPAIGN", "campaign"], ["MONSTER HUNT", "monsters"], ["QUICK BATTLE", "quick"], ["PLAY ON WI-FI", "wifi"], ["GARAGE", "garage"], ["WEAPONS GUIDE", "weapons"], ["SETTINGS", "settings"], ["QUIT", "quit"]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(300, 50)
		b.add_theme_font_size_override("font_size", 23)
		var page: String = item[1]
		_side[page] = b
		b.pressed.connect(func() -> void:
			Sfx.play2d("ui_click")
			if page == "quit":
				Settings.quit_game()
			elif page == "wifi" and _join_the_one_game():
				pass
			else:
				_show(page))
		left.add_child(b)
	_coins = Label.new()
	_coins.add_theme_font_size_override("font_size", 22)
	_coins.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	_coins.position = Vector2(64, 742)
	add_child(_coins)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.add_theme_color_override("font_color", Color(1, 0.7, 0.5))
	_status.position = Vector2(64, 776)
	_status.custom_minimum_size = Vector2(360, 0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(_status)
	var panel := PanelContainer.new()
	_panel = panel
	panel.position = Vector2(430, 190)
	panel.custom_minimum_size = Vector2(1080, 640)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.04, 0.74)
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
var _panel: PanelContainer


## The home page keeps the middle of the screen free for the picture (a short box at the bottom); every other
## page has the big panel.
func _layout_panel(compact: bool) -> void:
	if _panel == null:
		return
	var h := 185.0 if compact else 640.0
	_panel.position = Vector2(430, (875.0 if compact else 830.0) - h)
	_panel.custom_minimum_size = Vector2(1080, h)
	_panel.size = Vector2(1080, h)
	_scroll.custom_minimum_size = Vector2(1036, h - 44.0)


## --probe-menu: open every page and list the buttons you'd have to scroll (or that are off the window) to reach.
func _probe_menu() -> void:
	var pages := ["main", "goats", "campaign", "monsters", "quick", "quick:flags", "quick:assault", "wifi", "garage", "weapons", "settings", "licences"]
	if Net.is_online():
		pages = ["lobby:goat:force", "lobby:versus:force", "lobby:versus:flags", "lobby:versus:assault", "lobby:together:force", "lobby:campaign:force", "lobby:monster:force"]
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


func _on_roster_changed() -> void:
	if _page == "lobby" or _page == "wifi":
		_show(_page)


func _on_hosts_changed() -> void:
	_wifi_button()
	if _page == "wifi":
		_fill_hosts()
	if Settings.has_arg("find-test") and not Net.is_online() and not Net.is_connecting():
		# test: press the green button on the start screen, like a kid would
		(_side["wifi"] as Button).pressed.emit()


## Test copies that go straight into a battle don't search the network.
func _no_looking() -> bool:
	for a in ["solo", "goat-level", "monster", "campaign", "host", "join", "probe-menu", "screenshot"]:
		if Settings.has_arg(a):
			return true
	return false


## The green "JOIN X's GAME!" button on the start screen JOINS (2.1.5). In 2.1.3 / 2.1.4 it only opened the Wi-Fi
## page, where the real JOIN button was: the kids pressed the green one, saw the game listed and waited; the host's
## computer never got a connection from them ("all the screen on the other computer says it's fine").
## With two or more games on the Wi-Fi it opens the page to choose.
func _join_the_one_game() -> bool:
	if Net.is_online() or Net.is_connecting():
		return false
	var mine: Array = []
	for sid in Net.found_hosts:
		if Net.found_hosts[sid].get("v") == GD.NET_VERSION:
			mine.append(Net.found_hosts[sid])
	if mine.size() != 1:
		return false
	var h: Dictionary = mine[0]
	_show("wifi")
	var why := Net.join_game(str(h["ip"]), "", int(h.get("port", 0)))
	_status.text = why if why != "" else "Joining %s's game..." % str(h["host"])
	return true


func _wifi_button() -> void:
	if not _side.has("wifi"):
		return
	var n := 0
	for sid in Net.found_hosts:
		if Net.found_hosts[sid].get("v") == GD.NET_VERSION:
			n += 1
	var b := _side["wifi"] as Button
	b.text = "PLAY ON WI-FI" if n == 0 or Net.is_online() else "JOIN %s's GAME!" % str(Net.found_hosts.values()[0]["host"]) if n == 1 else "WI-FI: %d GAMES!" % n
	b.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4) if n > 0 and not Net.is_online() else Color(0.88, 0.88, 0.88))


func _on_net_status(t: String) -> void:
	_status.text = t
	if Net.is_online():
		_show("lobby")


func _exit_tree() -> void:
	# belt and braces: nothing of the menu's stays hooked to Net
	for pair in [[Net.roster_changed, _on_roster_changed], [Net.hosts_changed, _on_hosts_changed], [Net.status, _on_net_status]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])


func _show(page: String) -> void:
	if Net.is_online() and page in SOLO_PAGES:
		# in a Wi-Fi game: starting anything else would drop everyone, so stay in the lobby
		page = "lobby"
		if _status:
			_status.text = "You're in a Wi-Fi game. To play something else, press LEAVE WI-FI GAME first."
	if _page == "settings" and page != "settings" and not Net.is_online() and GetReady.needed():
		GetReady.then = page          # another graphics setting: its shaders have to be made ready too
		Net.go_to("res://scenes/get_ready.tscn")
		return
	for k in _side:
		(_side[k] as Button).disabled = Net.is_online() and k in SOLO_PAGES
		(_side[k] as Button).tooltip_text = "Leave the Wi-Fi game first" if (_side[k] as Button).disabled else ""
	_page = page
	_clear()
	_layout_panel(page == "main")
	# 2.1.3: the menu looks for Wi-Fi games all the time (the PLAY ON WI-FI button says when it sees one)
	if Net.is_online() or _no_looking():
		Net.stop_listening()
	else:
		Net.start_listening()
	# the game ASKS every address of the network only on the Wi-Fi page (on a school or café network that could
	# look like snooping); everywhere else it only listens for a host's "here's a game"
	Net.scan_on = page == "wifi" or Settings.has_arg("find-test")
	_wifi_button()
	if Net.is_online() and page != "lobby":
		_btn("BACK TO THE WI-FI GAME", func() -> void: _show("lobby"), null, 400.0)
	match page:
		"main": _page_main()
		"goats": _page_goats()
		"campaign": _page_campaign()
		"monsters": _page_monsters()
		"quick": _page_quick()
		"wifi": _page_wifi()
		"lobby": _page_lobby()
		"garage": _page_garage()
		"weapons": _page_weapons()
		"settings": _page_settings()
		"licences": _page_licences()


func _page_main() -> void:
	_h("Welcome, %s! THE GOATS HAVE TAKEN OVER." % Profile.player_name(), 24, Color(0.55, 1.0, 0.35))
	_h("Press GOAT WAR to fight back: smash their statues, free the hostages and take the world back, city by city. Tanks, helicopters, jets and soldiers: get out of your vehicle and fight on foot any time.", 17, Color(0.88, 0.9, 0.92))
	var st := Profile.data
	_h("Battles %d   Wins %d   Goat War: %d levels won   Tournament: %d of %d   Monsters: %d of %d" % [int(st.get("battles", 0)), int(st.get("wins", 0)), Profile.goat_stage(),
		Profile.campaign_stage(), GD.FACTIONS.size(), Profile.monster_stage(), GD.MONSTER_STAGES.size()], 16, Color(0.7, 0.85, 1))
	_h("Controls: W A S D drive or walk, mouse aims, left click fires, Q sight, Z zoom, 1 2 3 weapons, E in and out of vehicles, Space / Shift helicopter up / down, F flares, Tab scores, M map, Esc menu.", 14, Color(0.7, 0.72, 0.75))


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


var _sel_goat := -1


## Into the battle. The very first time, the story of how it all began comes first (intro.gd, SPACE skips it).
func _play_goats() -> void:
	var cfg := {"mode": "goat", "level": _sel_goat, "difficulty": _sel_diff}
	if Profile.data.get("intro_seen", false) and not Settings.has_arg("intro"):
		Net.start_offline(cfg)
		return
	Intro.then = cfg
	Net.go_to("res://scenes/intro.tscn")


func _watch_story() -> void:
	Intro.then = {}
	Net.go_to("res://scenes/intro.tscn")


func _page_goats() -> void:
	_h("GOAT WAR")
	_h("A glowing comet fell on a farm, and the goats that ate the glowing grass EVOLVED. Now the HORNED HORDE holds city after city, keeps the people in pens and worships giant goat statues. Lead what's left of the army: SMASH THE STATUES, FREE THE HOSTAGES, push them back sector by sector.", 16, Color(0.85, 0.88, 0.85))
	var stage := Profile.goat_stage()
	var top := mini(stage, GD.GOAT_LEVELS.size() - 1)
	if _sel_goat < 0 or _sel_goat > top or not GD.GOAT_LEVELS[_sel_goat].get("ready", false):
		_sel_goat = 0
		for i in range(top, -1, -1):
			if GD.GOAT_LEVELS[i].get("ready", false):
				_sel_goat = i
				break
	var sel: Dictionary = GD.GOAT_LEVELS[_sel_goat]
	if Profile.data.get("world_saved", false):
		# at the top, so it never needs scrolling to
		_btn("WATCH THE ENDING AGAIN", func() -> void:
			Net.go_to("res://scenes/ending.tscn"), null, 500.0)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 12)
	_content.add_child(prow)
	var fb := _btn("PLAY: %s" % str(sel["name"]).to_upper(), _play_goats, prow, 430.0)
	fb.custom_minimum_size = Vector2(430, 52)
	# beside PLAY (2.0.13): nobody shoots back, so it's the place to learn the jet and the helicopter
	var fs := _btn("FLIGHT SCHOOL (no enemies)", func() -> void:
		Net.start_offline({"mode": "quick", "map": "valley", "fight": "force", "practice": true}), prow, 290.0)
	fs.custom_minimum_size = Vector2(290, 52)
	var st := _btn("WATCH THE STORY", _watch_story, prow, 230.0)
	st.custom_minimum_size = Vector2(230, 52)
	st.tooltip_text = "How it all began: the ice cream, the comet, and why you smash the statues (50 seconds)"
	_diff_row("How hard:")
	_h("%s (%s), %s: %s" % [str(sel["name"]), str(sel["place"]), str(sel.get("type", "")), str(sel["desc"])], 15, Color(1, 0.85, 0.55))
	# every level in three columns (the description of the one picked is above)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	_content.add_child(grid)
	for i in range(GD.GOAT_LEVELS.size()):
		var lv: Dictionary = GD.GOAT_LEVELS[i]
		var ready: bool = lv.get("ready", false)
		var state := "SOON" if not ready else ("WON" if i < stage else ("NEXT" if i == stage else "LOCKED"))
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = i == _sel_goat
		b.disabled = not ready or i > stage
		b.custom_minimum_size = Vector2(336, 40)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 13)
		b.text = "%d. %s  %s" % [i + 1, str(lv["place"]), state]
		b.tooltip_text = str(lv.get("type", "")) + ": " + str(lv["desc"])
		var idx := i
		b.pressed.connect(func() -> void:
			_sel_goat = idx
			_show("goats"))
		grid.add_child(b)
	if Profile.data.get("world_saved", false):
		_h("YOU SAVED THE WORLD! The Horned Horde is beaten and humanity is free. Play any level again for coins.", 20, Color(1, 0.9, 0.4))
	_h("HOW TO WIN: in each sector, SMASH THE GOAT STATUE with tank shells, rockets, missiles or bombs (bullets bounce off), and FREE THE HOSTAGES by standing next to their pen with no goat close by. Then the sector is LIBERATED and you can deploy there. While a statue stands, the green EVOLUTION bar fills and the goats get tougher.", 16, Color(1, 0.8, 0.55))
	_h("THE HORNED HORDE: Billy Grunts with slingshots and cooking-pot helmets, Goat Gunners with machine guns, Bazooka Billies (they kill tanks: watch out), and Bleaters, the squad leaders with crowns and capes.", 15, Color(0.75, 0.9, 1))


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
		if m.get("goat_only", false):
			continue          # the Goat War cities are for its campaign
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


func _diff_row(label := "Bots:") -> void:
	if _sel_diff == "":
		_sel_diff = Settings.difficulty
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_content.add_child(row)
	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", 18)
	row.add_child(l)
	# AFTER THE WAR: only for the Goat War, and only once the world is saved
	var goat_row := label == "How hard:" and (_page == "goats" or (_page == "lobby" and _sel_type == "goat"))
	var kinds := ["easy", "normal", "hard"]
	if goat_row and Profile.data.get("world_saved", false):
		kinds.append("war")
	elif _sel_diff == "war":
		_sel_diff = "hard"
	for d in kinds:
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = d == _sel_diff
		b.text = "AFTER THE WAR\n(goats fully evolved)" if d == "war" else d.capitalize()
		b.custom_minimum_size = Vector2(210 if d == "war" else 140, 42)
		var dd: String = d
		b.pressed.connect(func() -> void:
			_sel_diff = dd
			if dd != "war":
				Settings.difficulty = dd
				Settings.save()
			if _page == "lobby" and Net.is_host():
				Net.set_lobby(_lobby_cfg())
			_show(_page))
		row.add_child(b)


func _page_wifi() -> void:
	if Net.is_online():
		_show("lobby")
		return
	_h("PLAY ON WI-FI")
	_h("Everyone on the same home Wi-Fi. ONE computer presses HOST A GAME. On the others the game shows up here by itself: press JOIN. No code, nothing to type.", 17, Color(0.85, 0.85, 0.85))
	_h("Games on your Wi-Fi:", 20)
	_hosts_box = VBoxContainer.new()
	_hosts_box.add_theme_constant_override("separation", 8)
	_content.add_child(_hosts_box)
	if not Net.start_listening():
		_h("(Can't look for games: is the game open twice on this computer?)", 15, Color(1, 0.6, 0.5))
	_fill_hosts()
	_h("Or start one:", 20)
	_btn("HOST A GAME", func() -> void:
		var why := Net.host_game()
		if why != "":
			_status.text = why
		else:
			Net.lobby_cfg = {"mode": "wifi", "map": _sel_map, "difficulty": _sel_diff}
			_show("lobby"), null, 400.0)
	_h("Can't see the host's game after ten seconds? Check both computers are on the same Wi-Fi and have the same version (%s). On a Mac that asked to \"find devices on your local network\": it must be allowed (System Settings > Privacy & Security > Local Network > Goat War Front on). Or type the address on the host's screen:" % GD.GAME_VERSION, 14, Color(0.68, 0.7, 0.73))
	var row := HBoxContainer.new()
	_content.add_child(row)
	var ip := LineEdit.new()
	ip.placeholder_text = "the host's address, e.g. 192.168.1.20"
	ip.custom_minimum_size = Vector2(400, 40)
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
		l.text = "Looking for games...  (none yet: someone has to press HOST A GAME)"
		l.add_theme_font_size_override("font_size", 17)
		l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
		_hosts_box.add_child(l)
	for sid in Net.found_hosts:
		var h: Dictionary = Net.found_hosts[sid]
		var ipaddr: String = h["ip"]
		var port := int(h.get("port", 0))
		if h.get("v") != GD.NET_VERSION:
			var o := Label.new()
			o.text = "%s's game is a different version. Put the newest version on both computers (this one has %s)." % [h["host"], GD.GAME_VERSION]
			o.add_theme_font_size_override("font_size", 16)
			o.add_theme_color_override("font_color", Color(1, 0.7, 0.45))
			o.autowrap_mode = TextServer.AUTOWRAP_WORD
			_hosts_box.add_child(o)
			continue
		var b := _btn("JOIN %s's GAME   (%d here%s)" % [str(h["host"]).to_upper(), int(h["players"]), ", battle on: jump in" if h["in_game"] else ""], func() -> void:
			var why := Net.join_game(ipaddr, "", port)
			if why != "":
				_status.text = why, _hosts_box, 700.0)
		b.custom_minimum_size.y = 64
		b.add_theme_font_size_override("font_size", 24)
		b.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4))
		if Settings.has_arg("press-join") and not Net.is_connecting() and not has_meta("pressed_join"):
			set_meta("pressed_join", true)
			b.pressed.emit.call_deferred()
		if h.get("warned", false) and not h.get("direct", false):
			b.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
			var wn := Label.new()
			wn.text = Net.CANT_REACH
			wn.add_theme_font_size_override("font_size", 16)
			wn.add_theme_color_override("font_color", Color(1, 0.7, 0.45))
			wn.autowrap_mode = TextServer.AUTOWRAP_WORD
			_hosts_box.add_child(wn)


func _page_lobby() -> void:
	if not Net.is_online():
		_show("wifi")
		return
	var host := Net.is_host()
	_h("WI-FI LOBBY")
	if host:
		var addrs := Net.local_addresses()
		_h("You're hosting. On the other computers this game shows up by itself: their PLAY ON WI-FI button turns green. (If it doesn't, they can type %s. If this Mac asks about the local network or incoming connections, press Allow.)" % (" or ".join(addrs) if not addrs.is_empty() else "this computer's address"), 17, Color(0.8, 0.9, 1))
	# START and LEAVE first, side by side, so they're always on screen (the rest of the page can be long)
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 14)
	_content.add_child(acts)
	if host:
		_btn("START THE BATTLE", func() -> void:
			Net.set_lobby(_lobby_cfg())
			_wifi_level = -1          # next time in the lobby: the furthest level again
			Net.start_battle(), acts, 500.0)
	else:
		var wl := Label.new()
		wl.text = "YOU'RE IN!  Waiting for the host to press START..."
		wl.add_theme_font_size_override("font_size", 24)
		wl.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4))
		acts.add_child(wl)
		if str(Net.lobby_cfg.get("mode", "")) == "goat":
			# something to do while the host picks (the battle starts for you right out of it: Net._load_battle)
			var ws := _btn("WATCH THE STORY", _watch_story, acts, 230.0)
			ws.tooltip_text = "How it all began, while you wait (50 seconds). The battle starts for you by itself."
			if Settings.has_arg("watch-story") and not Profile.data.get("intro_seen", false):          # test: a friend who presses it
				ws.pressed.emit.call_deferred()
	# leaving takes two clicks (the host's ends the game for everyone)
	var lb := Button.new()
	lb.text = "END THE GAME" if host else "LEAVE WI-FI GAME"
	lb.custom_minimum_size = Vector2(260, 46)
	lb.add_theme_font_size_override("font_size", 18)
	lb.pressed.connect(func() -> void:
		Sfx.play2d("ui_click")
		if not lb.has_meta("sure"):
			lb.set_meta("sure", true)
			lb.text = "SURE? CLICK AGAIN" + (" (ends it for everyone)" if host else "")
			get_tree().create_timer(4.0).timeout.connect(func() -> void:
				if is_instance_valid(lb):
					lb.remove_meta("sure")
					lb.text = "END THE GAME" if host else "LEAVE WI-FI GAME")
			return
		Net.leave(false)
		_show("wifi"))
	acts.add_child(lb)
	if host and Net.join_code != "":
		# (in the buttons' row: a line of its own pushed the bottom buttons off the page)
		var jc := Label.new()
		jc.text = "   JOIN CODE:  %s   (for friends)" % Net.join_code
		jc.add_theme_font_size_override("font_size", 20)
		jc.add_theme_color_override("font_color", Color(1, 0.86, 0.45))
		acts.add_child(jc)
	var names := []
	for pid in Net.players:
		names.append("%s%s" % [Net.player_name(int(pid)), " (host)" if int(pid) == 1 else ""])
	_h("People here (%d): %s" % [names.size(), ", ".join(names)], 18, Color(0.9, 0.9, 0.9))
	var cfg: Dictionary = Net.lobby_cfg
	_h(_lobby_line(cfg), 20, Color(0.85, 1, 0.85))
	if host:
		_h("Battle type:", 18)
		var tr := HFlowContainer.new()
		tr.add_theme_constant_override("h_separation", 10)
		tr.add_theme_constant_override("v_separation", 10)
		_content.add_child(tr)
		var nxt := mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1)
		var nxm := mini(Profile.monster_stage(), GD.MONSTER_STAGES.size() - 1)
		for t in [["goat", "GOAT WAR TOGETHER\n(%s)" % str(GD.goat_level(_goat_next())["name"])], ["versus", "RED vs BLUE\n(fair teams)"], ["together", "TOGETHER\nvs THE BOTS"],
				["campaign", "CAMPAIGN TOGETHER\n(next: %s)" % GD.FACTIONS[nxt]["name"]],
				["monster", "MONSTER HUNT TOGETHER\n(next: %s)" % GD.MONSTER_STAGES[nxm]["name"]]]:
			var b := Button.new()
			b.toggle_mode = true
			b.button_pressed = _sel_type == t[0]
			b.text = t[1]
			b.custom_minimum_size = Vector2(190, 54)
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
		if _sel_type == "goat":
			_h("Everyone together on our side against the Horned Horde: smash the statues, free the hostages, liberate every sector. Friendly fire is always OFF. After each level, the next one starts by itself.", 15, Color(0.55, 1.0, 0.35))
			if Net.is_host():
				# which level: any up to the furthest anyone here has reached (that one is picked to begin with)
				var top: int = Net.goat_furthest()
				_h("Level to play (anyone here has reached up to %d. %s):" % [top + 1, str(GD.goat_level(top)["place"])], 15, Color(1, 0.85, 0.55))
				var lr := HFlowContainer.new()
				lr.add_theme_constant_override("h_separation", 6)
				lr.add_theme_constant_override("v_separation", 6)
				_content.add_child(lr)
				for i in range(top + 1):
					if not GD.GOAT_LEVELS[i].get("ready", false):
						continue
					var li: int = i
					var lb2 := Button.new()
					lb2.toggle_mode = true
					lb2.button_pressed = _goat_next() == i
					lb2.text = "%d. %s" % [i + 1, str(GD.GOAT_LEVELS[i]["place"])]
					lb2.custom_minimum_size = Vector2(150, 36)
					lb2.add_theme_font_size_override("font_size", 13)
					lb2.pressed.connect(func() -> void:
						_wifi_level = li
						Net.set_lobby(_lobby_cfg())
						_show("lobby"))
					lr.add_child(lb2)
			if Net.is_host():
				_diff_row("How hard:")
		if _sel_type != "campaign" and _sel_type != "monster" and _sel_type != "goat":
			var grid := GridContainer.new()
			grid.columns = 3
			_content.add_child(grid)
			for m in (GD.TOWNS if _sel_fight == "assault" else GD.MAPS):
				if m.get("goat_only", false):
					continue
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


## The Goat War level to play next: the furthest one won or next, that is ready to play.
static var _wifi_level := -1     # the Goat War level the host picked in the lobby (-1 = the furthest)


## The Goat War level a Wi-Fi game plays: the host's pick, or the furthest level anyone here has unlocked.
static func _goat_next() -> int:
	if Settings.has_arg("goat-level"):
		return clampi(int(Settings.arg("goat-level", "0")), 0, GD.GOAT_LEVELS.size() - 1)     # tests
	var top: int = Net.goat_furthest()
	if _wifi_level >= 0 and _wifi_level <= top and GD.GOAT_LEVELS[_wifi_level].get("ready", false):
		return _wifi_level
	return top


func _lobby_cfg() -> Dictionary:
	if _sel_type == "goat":
		return {"mode": "goat", "level": _goat_next(), "difficulty": _sel_diff, "map": _sel_map}
	if _sel_type == "monster":
		return {"mode": "monster", "stage": mini(Profile.monster_stage(), GD.MONSTER_STAGES.size() - 1), "difficulty": _sel_diff, "map": _sel_map}
	if _sel_type == "campaign":
		return {"mode": "campaign", "faction": mini(Profile.campaign_stage(), GD.FACTIONS.size() - 1), "difficulty": _sel_diff, "map": _sel_map}
	return {"mode": "wifi", "map": _sel_map, "difficulty": _sel_diff, "together": _sel_type == "together", "fight": _sel_fight}


static func _lobby_line(cfg: Dictionary) -> String:
	if str(cfg.get("mode", "")) == "goat":
		var lv: Dictionary = GD.goat_level(int(cfg.get("level", 0)))
		return "Goat War together: everyone against the Horned Horde in %s (%s)" % [str(lv["name"]), str(lv["place"])]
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
	var list := GridContainer.new()       # two columns: eleven vehicles fit without scrolling (2.0.8: the gunship)
	list.columns = 2
	list.add_theme_constant_override("h_separation", 8)
	list.add_theme_constant_override("v_separation", 8)
	row.add_child(list)
	for id in GD.VEHICLE_ORDER:
		var vid: String = id
		var b := _btn(str(GD.VEHICLES[id]["name"]), func() -> void:
			_sel_vehicle = vid
			_show("garage"), list, 205.0)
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
	d.custom_minimum_size = Vector2(560, 0)
	d.add_theme_font_size_override("font_size", 16)
	info.add_child(d)
	var stats := Label.new()
	var wnames := []
	for w in v["weapons"]:
		wnames.append(GD.WEAPONS[w]["name"])
	stats.text = "Health %d   Top speed %d km/h   Armour (front) %d mm\nWeapons: %s" % [int(v["hp"]), int(float(v["max_speed"]) * 3.6), int(v["armor"][0]), ", ".join(wnames)]
	stats.add_theme_font_size_override("font_size", 15)
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats.custom_minimum_size = Vector2(560, 0)
	info.add_child(stats)
	for k in GD.UPGRADES:
		if not GD.upgrade_fits(k, _sel_vehicle):
			continue
		var lv := Profile.upgrade_level(_sel_vehicle, k)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 12)
		info.add_child(r)
		var l := Label.new()
		l.text = "%s  %s  (%s)" % [GD.UPGRADES[k]["name"], "*".repeat(lv) + "-".repeat(GD.upgrade_max(k) - lv), GD.UPGRADES[k]["desc"]]
		l.custom_minimum_size = Vector2(360, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.add_theme_font_size_override("font_size", 16)
		r.add_child(l)
		var kk: String = k
		if lv >= GD.upgrade_max(k):
			var m := Label.new()
			m.text = "MAX" if GD.upgrade_max(k) > 1 else "FITTED"
			r.add_child(m)
		else:
			var price: int = GD.upgrade_price(k, lv)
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
	nr.add_theme_constant_override("separation", 14)
	_btn("CREDITS AND LICENCES", func() -> void: _show("licences"), nr, 270.0)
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
	_h("Picture jerky? Pick a lower one: it never changes what you can see. Ultra is for powerful computers.", 14, Color(0.68, 0.7, 0.73))
	var fr := HBoxContainer.new()
	_content.add_child(fr)
	for f in [[0, "Smoothest"], [60, "60 a second"], [30, "30: cooler, saves battery"]]:
		var b := Button.new()
		b.toggle_mode = true
		b.text = "Frames: " + f[1]
		b.button_pressed = Settings.fps_limit == f[0]
		b.custom_minimum_size = Vector2(200, 42)
		var ff: int = f[0]
		b.pressed.connect(func() -> void:
			Settings.fps_limit = ff
			Settings.save()
			Settings.apply_video()
			_show("settings"))
		fr.add_child(b)
	var fs := CheckBox.new()
	fs.text = "Full screen (F11 on a PC)"
	fs.button_pressed = Settings.is_fullscreen()
	fs.toggled.connect(Settings.set_fullscreen)
	_content.add_child(fs)
	var eng := CheckBox.new()
	eng.text = "Radio speaks real English (the computer's own voices)"
	eng.button_pressed = Settings.radio_english
	eng.toggled.connect(func(on: bool) -> void:
		Settings.radio_english = on
		Settings.save())
	_content.add_child(eng)
	var bl := CheckBox.new()
	bl.text = "Blood (off: hits make grey dust instead)"
	bl.button_pressed = Settings.blood
	bl.toggled.connect(func(on: bool) -> void:
		Settings.blood = on
		Settings.save())
	_content.add_child(bl)
	var inv := CheckBox.new()
	inv.text = "Invert mouse up/down"
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on: bool) -> void:
		Settings.invert_y = on
		Settings.save())
	_content.add_child(inv)


## Who made what (2.2.1). Godot's licence, and those of the parts inside it, ask every game to carry their text.
func _page_licences() -> void:
	_h("CREDITS AND LICENCES")
	_btn("BACK TO SETTINGS", func() -> void: _show("settings"))
	var t := RichTextLabel.new()
	t.threaded = true
	t.selection_enabled = true
	t.custom_minimum_size = Vector2(980, 430)
	t.add_theme_font_size_override("normal_font_size", 15)
	t.text = Licences.ours() + "\n\n" + Licences.godot()
	_content.add_child(t)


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
