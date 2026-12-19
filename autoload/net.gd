extends Node
## Home-network play: hosting, finding games on the Wi-Fi, joining, the lobby roster, and starting the battle.
## Same design as Cryptid Forest's net.gd (ENet + a UDP "here's a game" broadcast every second).
## The host runs the battle; friends send their controls and get snapshots (battle.gd).
##
## Everything a friend sends is checked on the host (names cut short, version tag, a seat limit), and
## everything the host sends is checked on the friend (known maps and modes only).

signal roster_changed
signal status(text: String)
signal hosts_changed
signal player_left(id: int)

const GD := preload("res://scripts/data/game_data.gd")
const GAME_PORT := 24680
const DISCOVERY_PORT := 24681
const TAG := "jacob-war-front"

var players := {}          # peer id -> {name}
var in_game := false
var battle_cfg := {}       # what the next battle is: {mode, map, difficulty, faction}
var lobby_cfg := {"mode": "wifi", "map": "valley", "difficulty": "normal"}
var found_hosts := {}      # session -> {ip, host, players, map, in_game, seen}
var end_reason := ""
var last_status := ""

var _listener: PacketPeerUDP
var _sender: PacketPeerUDP
var _bcast_t := 0.0
var _session := ""
var _connecting := 0.0
var _kick_after := {}

## The join code: four digits on the host's screen (the lobby, and the Esc menu in a battle). A computer on the
## Wi-Fi that doesn't know it can't come in. A new one every time a game is hosted; never in the "here's a game"
## broadcast. Five wrong tries from one computer: that computer waits a minute.
var join_code := ""           # host: this game's code. A friend: the code typed in
var _wrong := {}              # address -> [wrong tries, no more tries until (ms)]


func _ready() -> void:
	status.connect(func(t: String) -> void: last_status = t)
	# a connection that doesn't say who it is within 5 s is dropped (so idle ones can't fill the seats)
	multiplayer.peer_connected.connect(func(id: int) -> void:
		if multiplayer.is_server() or id == 1:
			patience(id, true)
		if multiplayer.is_server():
			_kick_after[id] = 5.0)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer) and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func game_port() -> int:
	return int(Settings.arg("port", str(GAME_PORT)))


# ---------------------------------------------------------------- host / join / leave
func host_game() -> String:
	leave(false)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(game_port(), GD.MAX_PLAYERS - 1)
	if err != OK:
		return "Couldn't host: port %d is busy. Is the game already open in another window?" % game_port()
	multiplayer.multiplayer_peer = peer
	_session = str(randi())
	join_code = "%04d" % (randi() % 10000)
	if Settings.has_arg("code"):
		join_code = Settings.arg("code")
	elif Settings.has_arg("port"):
		join_code = "0000"          # tests
	_wrong.clear()
	players = {1: {"name": Profile.player_name()}}
	stop_listening()
	_start_broadcast()
	roster_changed.emit()
	return ""


func join_game(ip: String, code: String = "") -> String:
	leave(false)
	ip = ip.strip_edges()
	code = code.strip_edges()
	if Settings.has_arg("join"):
		code = Settings.arg("code", "0000")          # tests
	if code.length() != 4 or not code.is_valid_int():
		return "Type the 4-digit JOIN CODE first. It's on the host's screen."
	join_code = code
	if ip == "" or not ip.is_valid_ip_address():
		return "Type the host's address, like 192.168.1.20 (it's shown on the host's screen)."
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, game_port()) != OK:
		return "Couldn't start connecting to %s." % ip
	multiplayer.multiplayer_peer = peer
	_connecting = 20.0          # (a host in the middle of loading a battle answers late)
	status.emit("Connecting to %s..." % ip)
	return ""


func leave(go_to_menu: bool = true) -> void:
	_stop_broadcast()
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players = {}
	in_game = false
	_connecting = 0.0
	roster_changed.emit()
	if go_to_menu:
		last_status = "You left the game."
		go_to("res://scenes/menu.tscn")


func player_name(id: int) -> String:
	return str(players.get(id, {}).get("name", "Soldier"))


## How long this computer waits for a silent one before dropping it. A computer says nothing at all while it builds
## a battle, and the network library's own limit is about 5 s: a slow laptop was dropped while loading, kept seeing
## the deploy screen, and DEPLOY did nothing. So: very patient while anyone loads, 20 s once the battle runs.
const PATIENCE_LOADING := 90000
const PATIENCE_PLAYING := 20000

func patience_all(loading: bool) -> void:
	if not is_online():
		return
	if multiplayer.is_server():
		for id in multiplayer.get_peers():
			patience(int(id), loading)
	else:
		patience(1, loading)


func patience(id: int, loading: bool) -> void:
	var p := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if p == null or p.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	var e := p.get_peer(id)
	if e:
		var ms := PATIENCE_LOADING if loading else PATIENCE_PLAYING
		e.set_timeout(32, ms, ms + 10000)


# ---------------------------------------------------------------- connection events
func _on_connected() -> void:
	if Settings.has_arg("probe"):
		print("NET connected, registering")
	_connecting = 0.0
	status.emit("Connected. Joining...")
	_register.rpc_id(1, Profile.player_name(), TAG, GD.NET_VERSION, join_code)
	_progress.rpc_id(1, Profile.goat_stage())        # how far I've got in the Goat War (the group plays the furthest)


## A friend's Goat War progress (host): the lobby offers the furthest level anyone here has reached.
@rpc("any_peer", "call_remote", "reliable")
func _progress(stage: int) -> void:
	if not multiplayer.is_server() or typeof(stage) != TYPE_INT:
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		if int(players[id].get("goats", -1)) == clampi(stage, 0, GD.GOAT_LEVELS.size()):
			return
		players[id]["goats"] = clampi(stage, 0, GD.GOAT_LEVELS.size())
		if Settings.has_arg("probe"):
			print("NET progress from %d: level %d (furthest here %d)" % [id, stage, goat_furthest()])
		_send_roster()


## The furthest Goat War level anyone in this game has unlocked (offline: just mine).
func goat_furthest() -> int:
	var top := Profile.goat_stage()
	for id in players:
		top = maxi(top, int(players[id].get("goats", 0)))
	top = mini(top, GD.GOAT_LEVELS.size() - 1)
	for i in range(top, -1, -1):
		if GD.GOAT_LEVELS[i].get("ready", false):
			return i
	return 0


func _on_connection_failed() -> void:
	if Settings.has_arg("probe"):
		print("NET connection failed")
	_connecting = 0.0
	leave(false)
	status.emit("Couldn't reach that game. Check the address, and that you're on the same Wi-Fi.")


func _on_server_disconnected() -> void:
	var reason := end_reason if end_reason != "" else "The host closed the game."
	end_reason = ""
	var was := in_game
	if Settings.has_arg("probe"):
		print("NET dropped: ", reason)
	leave(false)
	status.emit(reason)
	if was:
		go_to("res://scenes/menu.tscn")


func _on_peer_disconnected(id: int) -> void:
	if players.has(id):
		players.erase(id)
		roster_changed.emit()
	player_left.emit(id)
	if multiplayer.is_server():
		_send_roster()


@rpc("any_peer", "call_remote", "reliable")
func _register(nm: String, tag: String, version: String, code: String = "") -> void:
	if not multiplayer.is_server() or nm.length() > 64 or tag.length() > 64 or version.length() > 32 or code.length() > 16:
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		return       # already in
	_kick_after.erase(id)
	if typeof(nm) != TYPE_STRING or typeof(tag) != TYPE_STRING or typeof(version) != TYPE_STRING:
		_reject(id, "That isn't this game.")
		return
	if tag != TAG or version != GD.NET_VERSION:
		_reject(id, "That game is a different version (this one is %s). Put the newest version on both computers." % GD.GAME_VERSION)
		return
	if players.size() >= GD.MAX_PLAYERS:
		_reject(id, "That game is full (%d players)." % GD.MAX_PLAYERS)
		return
	var addr := _address_of(id)
	var w: Array = _wrong.get(addr, [0, 0])
	if int(w[0]) >= 5 and Time.get_ticks_msec() < int(w[1]):
		_reject(id, "Too many wrong codes. Wait a minute, then ask the host for the JOIN CODE.")
		return
	if typeof(code) != TYPE_STRING or code != join_code:
		_wrong[addr] = [(int(w[0]) if Time.get_ticks_msec() < int(w[1]) else 0) + 1, Time.get_ticks_msec() + 60000]
		if _wrong.size() > 64:
			_wrong.clear()
		_reject(id, "Wrong JOIN CODE. Ask the host: it's the 4 digits on their screen.")
		return
	_wrong.erase(addr)
	var clean := nm.strip_edges().substr(0, 16)
	if clean == "":
		clean = "Soldier"
	players[id] = {"name": clean}
	_send_roster()
	_set_lobby.rpc_id(id, lobby_cfg)
	if Settings.has_arg("probe"):
		print("NET registered %d (in_game=%s)" % [id, str(in_game)])
	if in_game:
		_load_battle.rpc_id(id, battle_cfg)     # late joiners drop straight into the battle


func _address_of(id: int) -> String:
	var p := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var e := p.get_peer(id) if p else null
	return e.get_remote_address() if e else "?"


func _reject(id: int, reason: String) -> void:
	_rejected.rpc_id(id, reason)
	_kick_after[id] = 0.5


@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	end_reason = str(reason).substr(0, 160)


func _send_roster() -> void:
	_set_roster.rpc(players)
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _set_roster(r: Dictionary) -> void:
	var clean := {}
	for k in r:
		if typeof(k) == TYPE_INT and typeof(r[k]) == TYPE_DICTIONARY and clean.size() < GD.MAX_PLAYERS:
			clean[k] = {"name": str(r[k].get("name", "Soldier")).substr(0, 16), "goats": clampi(int(r[k].get("goats", 0)), 0, GD.GOAT_LEVELS.size())}
	players = clean
	roster_changed.emit()


## Host: the map and difficulty for the next Wi-Fi battle (everyone in the lobby sees it).
func set_lobby(cfg: Dictionary) -> void:
	if not is_host():
		return
	lobby_cfg = cfg
	_set_lobby.rpc(cfg)
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _set_lobby(cfg: Dictionary) -> void:
	var c := _clean_cfg(cfg)
	if not c.is_empty():
		lobby_cfg = c
	roster_changed.emit()


static func _clean_cfg(cfg) -> Dictionary:
	if typeof(cfg) != TYPE_DICTIONARY:
		return {}
	var mode := str(cfg.get("mode", "wifi"))
	if not mode in ["wifi", "quick", "campaign", "monster", "goat"]:
		return {}
	var m := str(cfg.get("map", "valley"))
	var known := false
	for mp in GD.MAPS + GD.TOWNS:
		if mp["id"] == m:
			known = true
	if not known:
		m = "valley"
	var d := str(cfg.get("difficulty", "normal"))
	if not d in ["easy", "normal", "hard", "war"] or (d == "war" and mode != "goat"):
		d = "normal"
	var f := clampi(int(cfg.get("faction", -1)) if typeof(cfg.get("faction", -1)) in [TYPE_INT, TYPE_FLOAT] else -1, -1, GD.FACTIONS.size() - 1)
	var fight := str(cfg.get("fight", "flags"))
	if not fight in ["force", "flags", "assault"]:
		fight = "flags"
	var stage := clampi(int(cfg.get("stage", 0)) if typeof(cfg.get("stage", 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0, GD.MONSTER_STAGES.size() - 1)
	var level := clampi(int(cfg.get("level", 0)) if typeof(cfg.get("level", 0)) in [TYPE_INT, TYPE_FLOAT] else 0, 0, GD.GOAT_LEVELS.size() - 1)
	if not GD.GOAT_LEVELS[level].get("ready", false):
		level = 0          # a level that's still COMING SOON can't be played
	return {"mode": mode, "map": m, "difficulty": d, "faction": f, "together": cfg.get("together", false) == true, "fight": fight, "stage": stage, "level": level,
		"practice": cfg.get("practice", false) == true and mode == "quick"}


# ---------------------------------------------------------------- starting and ending battles
var _next_scene := ""


## Every change between the menu, a battle and the ending goes through here. change_scene_to_file() takes the old
## scene out of the tree at once but only frees it at the end of the frame. Called from a button press, the
## network messages are read in between: a friend's message reached a battle that was already out of the tree
## (`multiplayer` is null there), and the exported app crashed for the host ("NEXT LEVEL kicked us out").
## _process runs after the messages are read and right before the old scene is freed, so nothing gets in between.
func go_to(scene: String) -> void:
	_next_scene = scene


## On your own (no Wi-Fi): just load the battle.
func start_offline(cfg: Dictionary) -> void:
	leave(false)
	battle_cfg = _clean_cfg(cfg)
	in_game = true
	go_to("res://scenes/battle.tscn")


## Host: everyone in the lobby goes into the battle.
func start_battle() -> void:
	if not is_host():
		return
	battle_cfg = _clean_cfg(lobby_cfg)
	_load_battle.rpc(battle_cfg)


@rpc("authority", "call_local", "reliable")
func _load_battle(cfg: Dictionary) -> void:
	var c := _clean_cfg(cfg)
	if c.is_empty():
		return
	battle_cfg = c
	in_game = true
	patience_all(true)          # everyone loads now (the host's side: every friend; a friend's: the host)
	go_to("res://scenes/battle.tscn")


## Host: straight into another battle with everyone (the Wi-Fi Goat War campaign goes on level after level,
## nobody goes back through the menu).
func play_next(cfg: Dictionary) -> void:
	if not is_host():
		return
	lobby_cfg = cfg.duplicate()
	start_battle()


## Host: everyone back to the lobby (still connected). ending = true: everyone watches the ending first
## (the Goat War is won); the ending goes back to the menu, which shows the lobby while connected.
func return_to_lobby(ending := false) -> void:
	if is_host():
		_to_lobby.rpc(ending)


@rpc("authority", "call_local", "reliable")
func _to_lobby(ending := false) -> void:
	in_game = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Engine.time_scale = 1.0
	go_to("res://scenes/ending.tscn" if ending == true else "res://scenes/menu.tscn")


# ---------------------------------------------------------------- finding games on the Wi-Fi
func local_addresses() -> Array:
	var out: Array = []
	for a in IP.get_local_addresses():
		var s: String = a
		if s.begins_with("192.168.") or s.begins_with("10.") or _is_172_private(s):
			out.append(s)
	return out


func _is_172_private(s: String) -> bool:
	if not s.begins_with("172."):
		return false
	var parts := s.split(".")
	return parts.size() == 4 and int(parts[1]) >= 16 and int(parts[1]) <= 31


func start_listening() -> bool:
	if _listener:
		return true
	_listener = PacketPeerUDP.new()
	if _listener.bind(DISCOVERY_PORT) != OK:
		_listener = null
		return false
	return true


func stop_listening() -> void:
	if _listener:
		_listener.close()
		_listener = null
	found_hosts.clear()


func _start_broadcast() -> void:
	if Settings.has_arg("port"):
		return          # a game on its own port can't be joined from the list (tests: never show up in a real game's list)
	_sender = PacketPeerUDP.new()
	_sender.set_broadcast_enabled(true)
	_bcast_t = 0.0


func _stop_broadcast() -> void:
	if _sender:
		_sender.close()
		_sender = null


func _broadcast_targets() -> Array:
	var t: Array = ["255.255.255.255", "127.0.0.1"]
	for a in local_addresses():
		var p: PackedStringArray = a.split(".")
		t.append("%s.%s.%s.255" % [p[0], p[1], p[2]])
	return t


func _process(delta: float) -> void:
	if _next_scene != "":
		var to := _next_scene
		_next_scene = ""
		get_tree().change_scene_to_file(to)
	for id in _kick_after.keys():
		_kick_after[id] -= delta
		if _kick_after[id] <= 0.0:
			_kick_after.erase(id)
			if multiplayer.multiplayer_peer:
				multiplayer.multiplayer_peer.disconnect_peer(id)
	if _connecting > 0.0:
		_connecting -= delta
		if _connecting <= 0.0 and not is_online():
			_on_connection_failed()
	if _sender and is_host():
		_bcast_t -= delta
		if _bcast_t <= 0.0:
			_bcast_t = 1.0
			var info := {"tag": TAG, "v": GD.NET_VERSION, "s": _session, "host": player_name(1),
				"players": players.size(), "max": GD.MAX_PLAYERS, "map": str(lobby_cfg.get("map", "valley")), "in_game": in_game}
			var bytes := JSON.stringify(info).to_utf8_buffer()
			for target in _broadcast_targets():
				_sender.set_dest_address(target, DISCOVERY_PORT)
				_sender.put_packet(bytes)
	if _listener:
		var changed := false
		var n_pkts := 0
		while _listener.get_available_packet_count() > 0 and n_pkts < 32:    # a flood can't freeze the frame
			n_pkts += 1
			var pkt := _listener.get_packet()
			var ip := _listener.get_packet_ip()
			if pkt.size() > 1024:
				continue
			var d = JSON.parse_string(pkt.get_string_from_utf8())
			if typeof(d) != TYPE_DICTIONARY or d.get("tag") != TAG:
				continue
			var sid := str(d.get("s", ip)).substr(0, 24)
			var prev: Dictionary = found_hosts.get(sid, {})
			var best_ip := ip
			if prev.has("ip") and ip == "127.0.0.1":
				best_ip = prev["ip"]
			var e := {"ip": best_ip, "host": str(d.get("host", "?")).substr(0, 16), "players": int(d.get("players", 0)) if typeof(d.get("players")) == TYPE_FLOAT else 0,
				"map": str(d.get("map", "")).substr(0, 20), "in_game": d.get("in_game") == true, "v": str(d.get("v", "")).substr(0, 12), "seen": Time.get_ticks_msec()}
			if prev.is_empty():
				if found_hosts.size() >= 16:
					continue          # at most 16 games in the list
				changed = true
			found_hosts[sid] = e
		var now := Time.get_ticks_msec()
		for sid in found_hosts.keys():
			if now - int(found_hosts[sid]["seen"]) > 3500:
				found_hosts.erase(sid)
				changed = true
		if changed:
			hosts_changed.emit()
