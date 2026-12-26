extends Node
## Your team's radio: short calls made automatically from what's really happening ("Enemy tank spotted near
## flag C!", "I'm hit!", "Flag B is ours!", "Missile! Popping flares!"). Only your own team talks to you.
## Each call shows in the radio feed (hud.gd draws `lines`) and plays a radio voice (Sfx.radio) if it exists.
## The same soldier always has the same voice (from their callsign).

const GD := preload("res://scripts/data/game_data.gd")

const GAP := 3.4                  # at least this many seconds between two calls
const KEEP := 9.0                 # a line stays in the feed this long

var battle: Node
var lines: Array = []             # [speaker, text, team (-1 = HQ), time left]
var _queue: Array = []            # [priority, speaker, text, team, urgency]
var _gap := 0.0
var _cool := {}                   # key -> time it may be said again
var _poll := 0.0
var _hp := {}                     # uid -> last health share (to hear "I'm hit")
var _seen := {}                   # enemy uid -> true once someone called it out
var _move_t := 18.0
var _flags_behind_t := 0.0
var _ticket_said := {}
var _started := false
var _rng := RandomNumberGenerator.new()


func setup(b: Node) -> void:
	battle = b
	_rng.randomize()


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Queue a call. priority: 3 urgent (missiles, flags), 2 normal, 1 chatter. key + again = don't repeat too often.
func say(speaker: String, text: String, team: int, priority := 2, key := "", again := 20.0, urgency := 0.5) -> void:
	if key != "":
		if now() < float(_cool.get(key, 0.0)):
			return
		_cool[key] = now() + again
	for q in _queue:
		if q[2] == text:
			return
	if priority <= 1 and not _queue.is_empty():
		return      # small talk only when the radio is quiet
	_queue.append([priority, speaker, text, team, urgency])
	_queue.sort_custom(func(a, b): return a[0] > b[0])
	while _queue.size() > 3:
		_queue.pop_back()


func _process(dt: float) -> void:
	for l in lines:
		l[3] -= dt
	lines = lines.filter(func(l): return l[3] > 0.0)
	_gap -= dt
	if _gap <= 0.0 and not _queue.is_empty():
		var q: Array = _queue.pop_front()
		_speak(str(q[1]), str(q[2]), int(q[3]), float(q[4]))
	_poll -= dt
	if _poll <= 0.0:
		_poll = 0.5
		if battle.state == "playing" and battle.my_team() >= 0:
			_listen()


func _speak(speaker: String, text: String, team: int, urgency: float) -> void:
	if Settings.has_arg("probe-radio"):
		print("RADIO t=%.0f [%s] %s" % [battle.clock, speaker, text])
	lines.append([speaker, text, team, KEEP])
	if lines.size() > 5:
		lines.pop_front()
	var length := 1.6 + text.length() * 0.055
	if _english_ok():
		# real English: the computer's own voice, with a radio click before and after
		length = _say_english(speaker, text, urgency)
	elif Sfx.has_method("radio"):
		var r = Sfx.radio(absi(hash(speaker)) % 12, text, urgency)
		if typeof(r) == TYPE_FLOAT and r > 0.0:
			length = r
	else:
		Sfx.play2d("ui_click", -12.0)
	_gap = maxf(GAP, length * 0.8)


# ---------------------------------------------------------------- real English (the system's text-to-speech)
## Voices that sound like people (the novelty ones are left out). HQ always has the first.
static var _voices: Array = []
const SILLY := ["grandma", "grandpa", "bad news", "bahh", "bells", "boing", "bubbles", "cellos", "good news", "jester",
	"organ", "superstar", "trinoids", "whisper", "wobble", "zarvox", "albert", "junior", "ralph", "kathy", "fred", "princess"]


func _english_ok() -> bool:
	if not Settings.radio_english or DisplayServer.get_name() == "headless" or Settings.has_arg("mute"):
		return false
	if _voices.is_empty():
		for v in DisplayServer.tts_get_voices_for_language("en"):
			var low := str(v).to_lower()
			var silly := false
			for w in SILLY:
				if w in low:
					silly = true
					break
			if not silly:
				_voices.append(str(v))
	return not _voices.is_empty()


func _say_english(speaker: String, text: String, urgency: float) -> float:
	var vi := 0 if speaker == "HQ" else 1 + absi(hash(speaker)) % maxi(1, _voices.size() - 1)
	var voice: String = _voices[mini(vi, _voices.size() - 1)]
	# "350 m" reads as "350 meters"; callsign first, like a real radio call
	var words := text
	var rx := RegEx.create_from_string("(\\d+) m\\b")
	words = rx.sub(words, "$1 meters", true)
	if speaker != "HQ" and _rng.randf() < 0.35:
		words = speaker + " here. " + words
	var rate := 1.05 + 0.25 * urgency
	var pitch := 0.9 + 0.2 * float(absi(hash(speaker + "p")) % 10) / 10.0
	var vol := int(clampf(Settings.master_volume * 100.0, 0.0, 100.0))
	if DisplayServer.tts_is_speaking() and urgency < 0.7:
		return 1.0                 # somebody's still talking: drop the chatter
	Sfx.play2d("ui_click", -14.0)
	DisplayServer.tts_speak(words, voice, vol, pitch, rate, 0, false)
	return 0.6 + float(words.length()) * 0.065 / rate


func _exit_tree() -> void:
	if not _voices.is_empty():
		DisplayServer.tts_stop()


## Creative goat insults (the owner: "be creative with the goat insults"). Kid-friendly, very rude to goats.
const GOAT_INSULTS := ["hay-for-brains", "bleat-brains", "beard-faces", "horn-heads", "lawnmowers with legs",
	"fuzzy-chinned freeloaders", "tin-can chompers", "cheese factories", "billy-goat bullies", "kid-butting cowards",
	"walking doormats", "overgrown petting-zoo rejects", "goat-nuggets", "rusty-horned rascals", "nanny-nonsense",
	"hoof-heads", "sweater-on-legs", "barnyard bandits", "grass-gobblers", "stinky-beards"]


func _insult() -> String:
	return GOAT_INSULTS[_rng.randi() % GOAT_INSULTS.size()]


## Which way something is from you, the way soldiers call it: front, right, left or rear.
func _dir(p: Vector3) -> String:
	var cam: Camera3D = battle.cam_rig.cam
	var local := cam.global_transform.affine_inverse() * p
	if local.z > 0.0 and absf(local.x) < absf(local.z):
		return "rear"
	if absf(local.x) > absf(local.z) * 0.8:
		return "right" if local.x > 0.0 else "left"
	return "front"


## Where something is from you on the compass, the way a real radio net calls it: "the north-east". North is the
## top of the map (2.0.12, the owner: "tanks coming from the north... that's what you hear in a regular battle").
const COMPASS := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]

func _compass(p: Vector3) -> String:
	var me = battle.my_unit()
	var from: Vector3 = me.global_position if me else battle.cam_rig.cam.global_position
	var d := p - from
	var a := atan2(d.x, -d.z)          # 0 = north (-Z, up the map), a quarter turn = east
	return COMPASS[posmod(int(round(a / (TAU / 8.0))), 8)]


func _metres(p: Vector3) -> int:
	var me = battle.my_unit()
	var from: Vector3 = me.global_position if me else battle.cam_rig.cam.global_position
	return maxi(50, int(from.distance_to(p) / 50.0) * 50)


## HQ's picture of the fight, now and then (Goat War): where the goats' armour or a big pack of goats is coming from.
var _sitrep_t := 20.0

func _sitrep() -> void:
	var me = battle.my_unit()
	if me == null or not battle.goat_war or battle.state != "playing":
		return
	var my_p: Vector3 = me.global_position
	var armour: Array = []
	var pack: Array = []
	for uid in battle.units:
		var e = battle.units[uid]
		if not is_instance_valid(e) or not e.alive or int(e.team) != int(battle.goats_team) or e.get("is_monster") == true:
			continue
		var d: float = e.global_position.distance_to(my_p)
		if e.is_vehicle and not e.air and not e.get("empty") and d < 900.0:
			armour.append(e)
		elif not e.is_vehicle and d < 350.0:
			pack.append(e)
	var grp: Array = armour if not armour.is_empty() and (pack.size() < 5 or _rng.randf() < 0.6) else pack
	if grp.is_empty() or (grp == pack and pack.size() < 5):
		return
	var mid := Vector3.ZERO
	for e in grp:
		mid += e.global_position
	mid /= float(grp.size())
	var c := _compass(mid)
	var m := _metres(mid)
	if grp == armour:
		var tanks := 0
		for e in armour:
			if _what(e) == "tank":
				tanks += 1
		var what := "Goat tanks" if tanks > 0 else "Goat armour"
		say("HQ", _pick(["%s coming from the %s, %d meters!" % [what, c, m], "All units: %s to the %s! %d of them, %d meters!" % [what.to_lower(), c, armour.size(), m],
			"Heads up! %s moving in from the %s!" % [what, c], "%s, %s side, %d meters! Anti-tank, get on them!" % [what, c, m],
			"Eyes %s! %s on the move, %d meters!" % [c, what, m]]), -1, 2, "sitrep", 40.0, 0.7)
	else:
		say("HQ", _pick(["A whole pack of goats coming from the %s, %d meters!" % [c, m], "All units: %d goats massing to the %s!" % [pack.size(), c],
			"Goats charging in from the %s! Get those goats!" % c, "Big herd to the %s, %d meters! Don't let them through!" % [c, m],
			"The %s are coming from the %s! Stop them!" % [_insult(), c]]), -1, 2, "sitrep", 40.0, 0.7)


# ---------------------------------------------------------------- what the team says
func _mine() -> int:
	return int(battle.my_team())


func _friends() -> Array:
	var out := []
	var me = battle.my_unit()
	for uid in battle.units:
		var u = battle.units[uid]
		if is_instance_valid(u) and u.alive and int(u.team) == _mine() and u != me and not (u.is_vehicle and u.empty):
			out.append(u)
	return out


func _near_friend(p: Vector3) -> Node:
	var best = null
	var bd := 1e9
	for f in _friends():
		var d: float = f.global_position.distance_to(p)
		if d < bd:
			bd = d
			best = f
	return best


## Where something is, in words: "near flag C", or in Force on Force "ahead of you, 400 m".
func _where(p: Vector3) -> String:
	if not battle.force:
		return "near flag %s" % _flag_near(p)
	var me = battle.my_unit()
	var cam: Camera3D = battle.cam_rig.cam
	var from: Vector3 = me.global_position if me else cam.global_position
	var d := int(from.distance_to(p) / 50.0) * 50
	var local := cam.global_transform.affine_inverse() * p
	var side := "ahead of you"
	if local.z > 0.0 and absf(local.x) < absf(local.z):
		side = "behind you"
	elif absf(local.x) > absf(local.z) * 0.8:
		side = "to your right" if local.x > 0.0 else "to your left"
	return "%s, %d m" % [side, maxi(d, 50)]


func _flag_near(p: Vector3) -> String:
	var best := -1
	var bd := 1e9
	for i in range(battle.terrain.flags.size()):
		var d: float = p.distance_to(battle.terrain.flags[i])
		if d < bd:
			bd = d
			best = i
	return "ABCDE"[best] if best >= 0 else "A"


static func _what(u: Node) -> String:
	if u.get("is_monster") == true:
		return str(u.pname)
	if not u.is_vehicle:
		return "soldiers"
	match str(u.data.get("role", "")):
		"tank": return "tank"
		"ifv", "apc": return "armour"
		"jeep": return "jeep"
		"aa": return "anti-air"
		"attack_heli", "scout_heli": return "helicopter"
		"fighter", "attack_jet": return "jet"
	return "vehicle"


## The battle starts: HQ sends everyone off.
func start() -> void:
	if _started:
		return
	_started = true
	if battle.goat_war:
		if battle.goat_war.level.has("enemy_name"):
			say("HQ", "All units, listen up. The goats aren't alone here: the Horned Brotherhood, people who sold us out to the goats, are guarding their statues. They're goat lovers and traitors. Show them no mercy!", -1, 4, "start", 999.0, 0.9)
			say("HQ", "Traitors wear the goats' rusty paint and red stripes. If it shoots at you, it's the enemy. Move out!", -1, 3, "start2", 999.0, 0.8)
			return
		say("HQ", "All units, the goats hold %s! Smash their statues and free the hostages! Go, go, go!" % str(battle.goat_war.level.get("place", "this valley")), -1, 3, "start", 999.0, 0.8)
		return
	if battle.assault:
		say("HQ", "All units, take the town! Clear every building, and watch the windows and rooftops!", -1, 3, "start", 999.0, 0.8)
		return
	if battle.monster_stage >= 0:
		var names := []
		for m in battle.monsters:
			names.append(str(m.pname))
		say("HQ", "All units! %s %s coming! Hit the glowing weak spot!" % [" and ".join(names), "is" if names.size() == 1 else "are"], -1, 3, "start", 999.0, 0.8)
	elif battle.force:
		say("HQ", "All units, advance and destroy the enemy! Go, go, go!", -1, 3, "start", 999.0, 0.7)
	else:
		say("HQ", "All units, take the flags! Go, go, go!", -1, 3, "start", 999.0, 0.7)


## Called for every kill (host and Wi-Fi friends alike).
func on_kill(victim: Node, killer_name: String, killer_team: int, how: String) -> void:
	if victim == null or not is_instance_valid(victim):
		return
	var mine := _mine()
	var vt := int(victim.team)
	var me = battle.my_unit()
	if victim.get("is_monster") == true:
		say("HQ", _pick(["%s is down! Outstanding work!", "We got %s! It's down!", "%s is finished! Great job, everybody!"]) % str(victim.pname), -1, 4, "", 0.0, 0.9)
		return
	if how == "last_stand":
		var lw := _what(victim)
		if vt == mine and victim != me and victim.is_vehicle and victim.air:
			say(str(victim.pname), _pick(["Autopilot off! I'm going in!", "I've got one good dive left in this thing! Clear out!", "Diving on them! Everybody get clear!"]), mine, 3, "laststand", 6.0, 1.0)
		elif vt == mine and victim != me:
			say(str(victim.pname), _pick(["They're all around me! Last stand! Get clear!", "I'm going out fighting! Stay back!", "Last stand! Everybody get clear!"]), mine, 3, "laststand", 6.0, 1.0)
		elif vt != mine:
			var lf := _near_friend(victim.global_position)
			say(str(lf.pname) if lf else "HQ", _pick(["Whoa! That enemy %s just blew itself up!" % lw, "Enemy %s blew up its own ammo! Check your health!" % lw]), mine if lf else -1, 2, "laststand_e", 10.0, 0.8)
		return
	if vt == mine and victim != me:
		if not victim.is_vehicle:
			var f := _near_friend(victim.global_position)
			if f and _rng.randf() < 0.5:
				say(str(f.pname), _pick(["Man down! We lost %s!" % str(victim.pname), "%s is down!" % str(victim.pname)]), mine, 2, "down", 12.0, 0.8)
			else:
				say(str(victim.pname), _pick(["I'm down! I'm down!", "I'm hit! Going down!", "They got me!"]), mine, 2, "down", 12.0, 0.8)
		else:
			var f := _near_friend(victim.global_position)
			var who: String = str(f.pname) if f else "HQ"
			var w := _what(victim)
			if how == "ammo":
				say(who, "Our %s just blew up! Watch out for their guns!" % w, mine if f else -1, 2, "lost_" + w, 15.0, 0.8)
			else:
				var opts := ["We lost a %s!" % w, "Our %s is down!" % w, "%s down %s!" % [w.capitalize(), _where(victim.global_position)]]
				say(who, _pick(opts), mine if f else -1, 2, "lost_" + w, 15.0, 0.7)
	elif vt != mine and killer_team == mine and killer_name != "":
		var w := _what(victim)
		var line := ""
		if w == "jet" or w == "helicopter":
			line = _pick(["Splash one! Enemy %s down!" % w, "Got the %s! It's going down!" % w])
		elif w == "soldiers" and battle.goat_war and str(victim.cls).begins_with("goat"):
			line = _pick(["Goat down!", "Got one! Baa-bye!", "One less goat!", "That goat's done bleating!", "Goat down! Next!",
				"Take that, you %s!" % _insult(), "Baa-bye, %s!" % _insult(), "No more headbutting kids for you!",
				"That's for the farm, you %s!" % _insult(), "Bleat THAT, you %s!" % _insult(), "Back to the petting zoo!",
				"Got that goat!", "Another goat down! Keep them coming!", "Scratch one goat!", "That one won't be chewing any more tin cans!",
				"Goat down! Who's next, you %s?" % _insult(), "Horns down for good!", "One more for the barbecue... I mean the barn!",
				"That's how we deal with goats!", "He's had his last bleat!", "Goat eliminated! Stay on them!", "Bye-bye, billy!"])
		elif w == "soldiers" and battle.goat_war:
			line = _pick(["One less goat lover!", "Traitor down!", "That's what you get for siding with the goats!",
				"Got a Brotherhood traitor!", "Traitor down! Who's next?"])
		elif w == "soldiers":
			line = _pick(["Target down!", "Got him!", "Enemy soldier down!"])
		else:
			line = _pick(["Enemy %s destroyed!" % w, "Direct hit! %s is burning!" % w.capitalize(), "Got that %s!" % w])
			if battle.goat_war:
				line = _pick([line, "Goat %s destroyed!" % w, "Scratch one goat %s!" % w, "That goat %s is scrap metal!" % w,
					"Goat %s burning, to the %s!" % [w, _compass(victim.global_position)], "No more joyrides for those %s!" % _insult()])
		if me and killer_name == str(me.pname):
			var f := _near_friend(me.global_position)
			if f and _rng.randf() < 0.5:
				say(str(f.pname), _pick(["Nice shot!", "Great shot, %s!" % killer_name, "Good kill!"]), mine, 1, "praise", 20.0, 0.4)
		else:
			say(killer_name, line, mine, 1, "kill_" + w, 14.0, 0.6)


func _pick(options: Array) -> String:
	return str(options[_rng.randi() % options.size()])


## A flag changed hands (host and friends alike).
func on_flag(i: int, old: int, now_owner: int) -> void:
	var mine := _mine()
	var letter := "ABCDE"[i]
	var fp: Vector3 = battle.terrain.flags[i]
	var f := _near_friend(fp)
	var who: String = str(f.pname) if f and f.global_position.distance_to(fp) < 120.0 else "HQ"
	var team := mine if who != "HQ" else -1
	if now_owner == mine:
		say(who, _pick(["Flag %s is ours!", "We took flag %s!", "Flag %s captured!"]) % letter, team, 3, "", 0.0, 0.6)
	elif old == mine:
		say("HQ", _pick(["We lost flag %s! Take it back!", "Flag %s is lost! Get back there!"]) % letter, -1, 3, "", 0.0, 0.8)
	elif now_owner >= 0 and now_owner != mine:
		say("HQ", "The enemy took flag %s!" % letter, -1, 2, "", 0.0, 0.6)


## Every half second: listen for things worth a call.
func _listen() -> void:
	var mine := _mine()
	var me = battle.my_unit()
	var my_p: Vector3 = me.global_position if me else battle.terrain.bases[mine]
	var friends := _friends()
	# taking fire: a teammate near you lost a lot of health quickly
	for f in friends:
		var share: float = f.hp / maxf(1.0, f.max_hp)
		var before := float(_hp.get(int(f.uid), share))
		_hp[int(f.uid)] = share
		if before - share > 0.18 and f.global_position.distance_to(my_p) < 700.0:
			var line := _pick(["Taking fire!", "I'm hit!", "I'm taking hits, help!", "Under fire %s!" % _where(f.global_position)])
			if f.is_vehicle and f.air:
				line = _pick(["I'm hit! Losing altitude!", "Taking ground fire!"])
			say(str(f.pname), line, mine, 2, "hit_" + str(f.uid), 15.0, 0.9)
			break
	# missiles chasing our aircraft
	for f in friends:
		if f.is_vehicle and f.air and float(f.missile_warn) > 0.0:
			say(str(f.pname), _pick(["Missile! Missile! Popping flares!", "Missile on my tail!"]), mine, 3, "missile_" + str(f.uid), 10.0, 1.0)
			break
	# newly spotted enemy armour and aircraft
	var spotted: Dictionary = battle.hud._spotted
	for uid in spotted:
		if _seen.has(uid):
			continue
		_seen[uid] = true
		var e = battle.units.get(uid)
		if e == null or not is_instance_valid(e):
			continue
		var w := _what(e)
		if battle.goat_war and w == "soldiers" and int(e.team) == int(battle.goats_team) and not str(e.cls).begins_with("goat") \
				and e.global_position.distance_to(my_p) < 300.0:
			var tf := _near_friend(e.global_position)
			say(str(tf.pname) if tf else "HQ", _pick(["Traitors, %s! People fighting for the goats!" % _dir(e.global_position),
				"Contact %s! It's the Brotherhood!" % _dir(e.global_position), "Goat lovers, %s! Get them!" % _dir(e.global_position),
				"Those are humans with the goats! Engage!", "Traitors! They sold us out to the goats! Take them down!",
				"Brotherhood, %s! They'd rather bleat than fight for humanity!" % _dir(e.global_position)]), mine if tf else -1, 2, "traitor", 16.0, 0.85)
			continue
		if battle.goat_war and w == "soldiers" and int(e.team) == int(battle.goats_team) and e.global_position.distance_to(my_p) < 260.0:
			var dd := int(e.global_position.distance_to(my_p) / 25.0) * 25
			var gf := _near_friend(e.global_position)
			say(str(gf.pname) if gf else "HQ", _pick(["Contact %s! Goats, %d meters!" % [_dir(e.global_position), dd],
				"Goats, %s! Engage!" % _dir(e.global_position), "Contact %s! Get those goats!" % _dir(e.global_position),
				"Horns spotted, %s, %d meters!" % [_dir(e.global_position), dd],
				"Goats coming from the %s, %d meters!" % [_compass(e.global_position), dd], "Goats to the %s! Get those goats!" % _compass(e.global_position),
				"Contact %s! Kill those goats!" % _dir(e.global_position), "More goats, %s side! Take them down!" % _compass(e.global_position),
				"Goats in the open, %s! Fire, fire, fire!" % _dir(e.global_position), "Here they come from the %s! Hold the line!" % _compass(e.global_position),
				"Contact %s! Here come the %s!" % [_dir(e.global_position), _insult()],
				"%s, %s! Light 'em up!" % [_insult().capitalize(), _dir(e.global_position)]]), mine if gf else -1, 2, "contact", 16.0, 0.8)
			continue
		if w == "soldiers" or w == "jeep":
			continue
		var f := _near_friend(e.global_position)
		var who: String = str(f.pname) if f else "HQ"
		var line := "Enemy %s spotted %s!" % [w, _where(e.global_position)]
		if battle.goat_war and e.get("is_monster") != true and w != "jet" and w != "helicopter":
			var cp := _compass(e.global_position)
			var mm := _metres(e.global_position)
			var gw := "tanks" if w == "tank" else w
			line = _pick([line, "Goat %s coming from the %s, %d meters!" % [gw, cp, mm], "Goat %s to the %s! Watch out!" % [gw, cp],
				"Enemy %s, %s of you, %d meters!" % [gw, cp, mm], "Heads up! Goat %s moving in from the %s!" % [gw, cp]])
		if e.get("is_monster") == true:
			line = _pick(["Here it comes! %s, %s!", "I see %s %s! It's huge!"]) % [w, _where(e.global_position)]
		if w == "jet":
			line = _pick(["Enemy jets inbound!", "Enemy jet overhead! Anti-air, get on it!"])
		elif w == "helicopter":
			line = _pick(["Enemy helicopter %s!" % _where(e.global_position), "Enemy chopper! Shoot it down!"])
			if battle.goat_war:
				line = _pick([line, "Goat helicopter coming from the %s!" % _compass(e.global_position), "Goats in a helicopter?! From the %s! Shoot it down!" % _compass(e.global_position)])
		say(who, line, mine if f else -1, 2, "spot_" + w, 22.0, 0.6)
	_sitrep_t -= 0.5
	if _sitrep_t <= 0.0:
		_sitrep_t = _rng.randf_range(30.0, 50.0)
		_sitrep()
	# someone heading for a flag (now and then)
	_move_t -= 0.5
	if _move_t <= 0.0 and not friends.is_empty():
		_move_t = _rng.randf_range(22.0, 38.0)
		var f = friends[_rng.randi() % friends.size()]
		if battle.monster_stage >= 0:
			say(str(f.pname), _pick(["Keep your distance from that thing!", "Aim for the glowing spot!", "Reloading! Keep it busy!", "Moving round its side!", "It's so big!", "Stay spread out!"]), mine, 1, "", 0.0, 0.4)
		elif battle.goat_war and battle.goat_war.level.has("enemy_name") and _rng.randf() < 0.5:
			say(str(f.pname), _pick(["I can't believe people would side with the goats!", "Goat lovers everywhere! Keep your eyes open!",
				"How could anyone worship a goat statue?", "These traitors are worse than the goats!", "Watch the rooftops, the Brotherhood's up there!",
				"Free the hostages, then deal with the traitors!", "They traded humanity for a bunch of goats!"]), mine, 1, "", 0.0, 0.6)
		elif battle.goat_war:
			say(str(f.pname), _pick(["Move out!", "Moving up!", "Push forward, get those goats!", "Light 'em up!", "Covering fire!",
				"Keep moving, keep moving!", "Engaging!", "On me, let's go!", "Reloading, cover me!", "Watch the windows!",
				"Eyes up, they're on the roofs!", "Nobody leaves a hostage behind!",
				"These %s think they own the place!" % _insult(), "Smells like wet goat out here!",
				"They headbutted kids at a farm! Never again!", "Somebody tell these %s the farm is closed!" % _insult(),
				"I've eaten tougher cheese than these %s!" % _insult(),
				"Get those goats!", "Kill those goats!", "Let's get those goats!", "Don't let a single goat through!", "Stay on them! Get those goats!",
				"Send those %s back to the barn!" % _insult(), "No goat is taking MY planet!", "Who let the goats out? We'll put them back!",
				"Keep firing! They hate that!", "Push them back to their statue!", "For the hostages! Get those goats!",
				"Goats don't drive tanks on my watch!", "I'm never eating goat cheese again!", "Watch your flanks, they like to charge!",
				"Stick together, the %s hunt in packs!" % _insult(), "Smash that statue and they'll run!", "Hit the barn and they stop coming!"]), mine, 1, "", 0.0, 0.5)
		elif battle.force:
			say(str(f.pname), _pick(["Moving up!", "Pushing forward!", "Holding the line!", "Advancing, cover me!", "On my way to the front!"]), mine, 1, "", 0.0, 0.4)
		elif f.bot and f.bot.goal_flag >= 0:
			var letter := "ABCDE"[int(f.bot.goal_flag)]
			var line := _pick(["Moving to flag %s!" % letter, "Pushing up to flag %s!" % letter, "On my way to %s!" % letter, "Heading for flag %s, cover me!" % letter])
			if int(battle.flag_owner[int(f.bot.goal_flag)]) == mine:
				line = _pick(["Holding flag %s." % letter, "Defending flag %s!" % letter])
			say(str(f.pname), line, mine, 1, "", 0.0, 0.4)
	# capturing a flag with teammates there
	for i in range(battle.terrain.flags.size()):
		if int(battle.flag_owner[i]) == mine:
			continue
		var fp: Vector3 = battle.terrain.flags[i]
		var p := float(battle.flag_prog[i]) * (1.0 if mine == 1 else -1.0)
		if p > 0.05 and p < 0.6:
			var f := _near_friend(fp)
			if f and f.global_position.distance_to(fp) < GD.FLAG_RADIUS + 5.0:
				say(str(f.pname), "Capturing flag %s, cover me!" % "ABCDE"[i], mine, 2, "cap_" + str(i), 45.0, 0.6)
	# HQ: how the battle is going
	var held := [0, 0]
	for o in battle.flag_owner:
		if int(o) >= 0:
			held[int(o)] += 1
	if held[1 - mine] > held[mine] and not battle.goat_war:
		_flags_behind_t += 0.5
		if _flags_behind_t > 30.0:
			_flags_behind_t = 0.0
			say("HQ", "They hold more flags than us! Take one back!", -1, 2, "behind", 60.0, 0.7)
	else:
		_flags_behind_t = 0.0
	var start := float(GD.FORCE_TICKETS if battle.force else GD.TICKETS)
	if battle.monster_stage >= 0:
		start = float(GD.monster_stage(battle.monster_stage)["tickets"])
		for m in battle.monsters:
			if is_instance_valid(m) and m.alive and m.hp < m.max_hp * 0.25 and not _ticket_said.has("low%d" % int(m.uid)):
				_ticket_said["low%d" % int(m.uid)] = true
				say("HQ", "%s is almost finished! Keep hitting it!" % str(m.pname), -1, 3, "", 0.0, 0.8)
	for share in [0.33, 0.15]:
		var t: float = start * float(share)
		if float(battle.tickets[mine]) < t and not _ticket_said.has("m%s" % share):
			_ticket_said["m%s" % share] = true
			say("HQ", "We're running low on reinforcements! %s" % ("Stay alive out there!" if battle.force else "Hold those flags!"), -1, 3, "", 0.0, 0.8)
		if battle.monster_stage < 0 and float(battle.tickets[1 - mine]) < t and not _ticket_said.has("e%s" % share):
			_ticket_said["e%s" % share] = true
			say("HQ", "The enemy is almost beaten! Keep pushing!", -1, 3, "", 0.0, 0.7)


## The monster did something worth a shout (host): roared, got angry, landed, is about to burst up...
func on_monster(m: Node, what: String) -> void:
	var mine := _mine()
	var f := _near_friend(m.global_position)
	var who: String = str(f.pname) if f else "HQ"
	var team := mine if f else -1
	match what:
		"roar":
			say(who, _pick(["Did you hear that?!", "It's roaring! Here it comes!", "Whoa! Cover your ears!"]), team, 2, "roar", 40.0, 0.8)
		"rage":
			say("HQ", "%s is angry now! It'll be faster: stay sharp and keep moving!" % str(m.pname), -1, 3, "", 0.0, 0.9)
		"land":
			say(who, "It's landing! Everybody shoot it now!", team, 3, "land", 30.0, 0.9)
		"burst":
			say(who, "The ground's shaking! It's coming up! Move, move!", team, 3, "burst", 20.0, 1.0)
		"dig":
			say(who, "It's digging back down! Watch the ground!", team, 2, "dig", 30.0, 0.7)


## City Assault: a building cleared, a building coming down (host and friends).
func on_town(what: String, p: Vector3) -> void:
	var mine := _mine()
	var f := _near_friend(p)
	var who: String = str(f.pname) if f and f.global_position.distance_to(p) < 400.0 else "HQ"
	var team := mine if who != "HQ" else -1
	match what:
		"clear":
			say(who, _pick(["Building clear! Moving to the next one!", "That building's clear!", "Clear! On to the next!"]), team, 3, "clear", 4.0, 0.7)
		"collapse":
			say(who, _pick(["That building's coming down!", "It's collapsing! Whoa!", "Building down!"]), team, 3, "collapse", 6.0, 0.9)


## A teammate started lasing a target for the jets (2.0.8).
func say_lase(s, p: Vector3) -> void:
	var who: String = str(s.pname) if s != null and is_instance_valid(s) else "Spotter"
	say(who, _pick(["Laser on target! Jets, drop your guided bombs on my mark!", "Target marked! Bombs on the red dot!",
		"Lasing now! Any jet, hit my dot!"]) + " " + _where(p), _mine(), 3, "lase", 12.0, 0.8)


## Goat War: a statue down, hostages freed, a sector liberated, the goats evolving (host and friends).
func on_goat(what: String, p: Vector3) -> void:
	var mine := _mine()
	var f := _near_friend(p)
	var who: String = str(f.pname) if f and f.global_position.distance_to(p) < 400.0 else "HQ"
	var team := mine if who != "HQ" else -1
	match what:
		"statue":
			say(who, _pick(["The statue's down! Look at it fall!", "Statue destroyed! The goats are losing their glow!", "Down it goes! No more goat worship here!"]), team, 3, "statue", 4.0, 0.9)
		"freed":
			say(who, _pick(["Hostages free! Run, everybody, run!", "Pen's open! Go, go, to our lines!", "We got the people out!"]), team, 3, "freed", 4.0, 0.8)
		"liberated":
			say("HQ", _pick(["Sector liberated! Push on to the next statue!", "Great work! That sector is ours. Keep moving!"]), -1, 3, "liberated", 4.0, 0.8)
		"evolved":
			say("HQ", _pick(["Warning! The goats are evolving! Get that statue down!", "The goats just got stronger! Smash the statue, now!"]), -1, 3, "evolved", 30.0, 0.9)
		"barn":
			say(who, _pick(["The goat barn is down! No more goats coming out of there!", "Barn destroyed! That's their reinforcements gone!", "Ka-boom! No more barn, no more goats!"]), team, 3, "barn", 4.0, 0.9)
		"no_reserve":
			say("HQ", _pick(["They're out of goats! No more are coming. Finish them!", "That's the last of their reinforcements! Clean them up!"]), -1, 3, "no_reserve", 20.0, 0.8)
		"horn":
			say(who, _pick(["That's a goat war horn! They're charging!", "Here they come! Horns down, they're charging!", "Hear that horn? Get ready, they're coming!"]), team, 3, "horn", 15.0, 0.9)
		"goats":
			say(who, _pick(["Goats on the hill!", "Here come the goats!", "Billies at twelve o'clock!", "I see horns! Lots of horns!"]), team, 2, "goats", 25.0, 0.6)
