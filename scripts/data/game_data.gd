extends RefCounted
## Every number in the game: vehicles, soldier classes, weapons, factions, maps, prices.
## Shared by preload (no class_name: exported builds and fresh checkouts can miss class names):
##   const GD := preload("res://scripts/data/game_data.gd")
##
## Units: metres, kilograms, seconds. Damage and health are plain points. Armour is millimetres of
## steel; a round goes through when its `pen` beats the armour's thickness along its path (see ballistics.gd).
## Axes: every vehicle and soldier faces -Z (Godot's forward), +Y is up, +X is its right side.

const GAME_VERSION := "2.2.1"     # the app's version (the menu, the downloads)
## What computers check to play together on Wi-Fi: change it only when the Wi-Fi messages change (then every computer
## needs the new version). A fix that doesn't touch them keeps it, so 0.10.0 and 0.10.1 still play together.
const NET_VERSION := "2.1.3"
const TEAM_SIZE := 16            # seats per team; bots fill every seat no person has taken
const MAX_PLAYERS := 16          # people over the home network (host included)
const TEAM_NAMES := ["RED", "BLUE"]
const TEAM_COLORS := [Color(0.86, 0.18, 0.16), Color(0.2, 0.45, 0.95)]

# ---------------------------------------------------------------- soldier classes
## hp: health. armor: share of bullet damage the body armour stops (0..1). speed/sprint: m/s.
## weapons: [primary, secondary]. Heavier armour = slower: the trade the owner asked for.
const CLASSES := {
	"heavy": {"name": "Heavy Trooper", "desc": "Full body armour. Slow, very tough, carries a rocket launcher for tanks.",
		"hp": 325, "armor": 0.45, "speed": 3.4, "sprint": 4.8, "jump": 3.0,
		"weapons": ["lmg", "at_rocket"], "build": "heavy"},
	"assault": {"name": "Rifleman", "desc": "Plate carrier and helmet. The all-rounder: rifle and grenade launcher.",
		"hp": 195, "armor": 0.25, "speed": 4.8, "sprint": 6.8, "jump": 3.6,
		"weapons": ["rifle", "gl40"], "build": "assault"},
	"scout": {"name": "Scout Sniper", "desc": "Light gear, very fast. A long-range rifle that hits hard.",
		"hp": 130, "armor": 0.05, "speed": 6.2, "sprint": 9.2, "jump": 4.2,
		"weapons": ["sniper", "smg", "laser"], "build": "scout"},
	"engineer": {"name": "Engineer", "desc": "Medium armour. Repairs friendly vehicles, fires guided anti-tank missiles and carries satchel charges.",
		"hp": 195, "armor": 0.25, "speed": 4.8, "sprint": 6.6, "jump": 3.4,
		"weapons": ["carbine", "repair"], "build": "engineer"},
	# ---- the Horned Horde (Goat War Front): evolved goats on two legs. Only the goats' team uses these.
	"goat_grunt": {"name": "Billy Grunt", "desc": "The basic goat soldier: a slingshot, a cooking-pot helmet and a very hard head.",
		"hp": 150, "armor": 0.1, "speed": 5.2, "sprint": 8.0, "jump": 4.6,
		"weapons": ["slingshot", "smg"], "build": "goat_grunt", "goat": true},
	"goat_king": {"name": "The Grand Billy", "desc": "The Goat World Order's leader: as big as a man, on two legs, crowned. Only a headbutt can finish him.",
		"hp": 2400, "armor": 0.3, "speed": 5.6, "sprint": 8.6, "jump": 5.0,
		"weapons": ["slingshot"], "build": "goat_king", "goat": true},
	"goat_gunner": {"name": "Goat Gunner", "desc": "A goat that learned to use a machine gun. Stay behind cover.",
		"hp": 180, "armor": 0.2, "speed": 4.8, "sprint": 7.0, "jump": 4.2,
		"weapons": ["lmg", "smg"], "build": "goat_gunner", "goat": true},
	"goat_bazooka": {"name": "Bazooka Billy", "desc": "A goat with a rocket launcher: the danger for tanks.",
		"hp": 180, "armor": 0.2, "speed": 4.8, "sprint": 7.0, "jump": 4.2,
		"weapons": ["at_rocket", "smg"], "build": "goat_bazooka", "goat": true},
	"goat_bleater": {"name": "Bleater", "desc": "A goat squad leader with a war horn and a crown. Take it out first.",
		"hp": 240, "armor": 0.3, "speed": 4.8, "sprint": 7.2, "jump": 4.4,
		"weapons": ["rifle", "gl40"], "build": "goat_bleater", "goat": true},
}
const CLASS_ORDER := ["assault", "heavy", "scout", "engineer"]
const GOAT_CLASSES := ["goat_grunt", "goat_gunner", "goat_bazooka", "goat_bleater"]
## How a goat squad is made up (bots on the goats' team pick their class from these weights).
const GOAT_SQUAD := {"goat_grunt": 5, "goat_gunner": 2, "goat_bazooka": 2, "goat_bleater": 1}
## Every soldier class with its Wi-Fi code (100 + index): never reorder, only add at the end.
const NET_CLASSES := ["assault", "heavy", "scout", "engineer", "goat_grunt", "goat_gunner", "goat_bazooka", "goat_bleater", "goat_king"]

# ---------------------------------------------------------------- weapons
## kind: bullet (small, fast), shell (tank gun), flak (explodes near aircraft), rocket (unguided),
##       atgm (follows the shooter's aim), ir_missile (locks on to aircraft and steers itself), bomb, grenade, repair.
## speed m/s at the muzzle, grav = share of gravity, drag = speed lost per second as a share of speed,
## dmg on a hit, pen mm of armour, blast_r/blast_dmg for explosives, rof shots a second, mag shots before reload,
## reload s, spread degrees, tracer = every n-th round glows (0 none), range m (bots and the lock-on use it).
const WEAPONS := {
	# soldier guns
	"rifle":   {"name": "Assault Rifle 5.56", "kind": "bullet", "speed": 920, "grav": 1.0, "drag": 0.12, "dmg": 30, "pen": 6, "rof": 11.0, "mag": 30, "reload": 2.2, "spread": 0.35, "tracer": 4, "range": 350, "snd": "rifle", "fx": 0.5},
	"lmg":     {"name": "Light Machine Gun 7.62", "kind": "bullet", "speed": 850, "grav": 1.0, "drag": 0.1, "dmg": 34, "pen": 9, "rof": 12.0, "mag": 100, "reload": 4.5, "spread": 0.7, "tracer": 3, "range": 450, "snd": "mg", "fx": 0.6},
	"sniper":  {"name": "Sniper Rifle .338", "kind": "bullet", "speed": 900, "grav": 1.0, "drag": 0.05, "dmg": 140, "pen": 14, "rof": 0.8, "mag": 5, "reload": 3.0, "spread": 0.02, "tracer": 1, "range": 1200, "snd": "sniper", "fx": 0.8, "zoom": 4.0},
	"smg":     {"name": "SMG 9mm", "kind": "bullet", "speed": 400, "grav": 1.0, "drag": 0.2, "dmg": 22, "pen": 3, "rof": 14.0, "mag": 32, "reload": 1.8, "spread": 0.9, "tracer": 4, "range": 150, "snd": "smg", "fx": 0.35},
	"carbine": {"name": "Carbine 5.56", "kind": "bullet", "speed": 880, "grav": 1.0, "drag": 0.12, "dmg": 28, "pen": 6, "rof": 10.0, "mag": 30, "reload": 2.0, "spread": 0.45, "tracer": 4, "range": 300, "snd": "rifle", "fx": 0.45},
	"at_rocket": {"name": "Anti-Tank Rocket", "kind": "rocket", "speed": 290, "grav": 0.35, "drag": 0.0, "dmg": 420, "pen": 450, "blast_r": 3.5, "blast_dmg": 90, "rof": 0.5, "mag": 1, "reload": 3.5, "spread": 0.3, "range": 400, "snd": "rocket", "fx": 1.2, "ammo": 6},
	"gl40":    {"name": "40mm Grenade Launcher", "kind": "grenade", "speed": 76, "grav": 1.0, "drag": 0.0, "dmg": 60, "pen": 20, "blast_r": 6.0, "blast_dmg": 110, "rof": 1.0, "mag": 1, "reload": 2.2, "spread": 0.3, "range": 300, "snd": "gl", "fx": 0.6, "ammo": 10},
	"knife": {"name": "Combat Knife", "kind": "melee", "dmg": 70, "rof": 2.2, "mag": 1, "reload": 0.1, "range": 2.6, "speed": 1, "snd": "", "fx": 0.0},
	"headbutt_h": {"name": "HEADBUTT!", "kind": "melee", "dmg": 140, "rof": 0.7, "mag": 1, "reload": 0.1, "range": 2.4, "speed": 1, "snd": "", "fx": 0.0},
	"headbutt_g": {"name": "Goat Headbutt", "kind": "melee", "dmg": 55, "rof": 0.6, "mag": 1, "reload": 0.1, "range": 2.2, "speed": 1, "snd": "", "fx": 0.0},
	"slingshot": {"name": "Goat Slingshot", "kind": "bullet", "speed": 85, "grav": 1.0, "drag": 0.02, "dmg": 30, "pen": 2, "rof": 1.6, "mag": 12, "reload": 1.6, "spread": 0.5, "tracer": 1, "range": 160, "snd": "gl", "fx": 0.3},
	"laser":   {"name": "Laser Designator", "kind": "laser", "rof": 10.0, "mag": 999, "reload": 0.0, "range": 1500, "snd": ""},
	"lgb":     {"name": "Laser-Guided Bombs", "kind": "bomb", "guided": true, "speed": 0, "grav": 1.0, "drag": 0.02, "dmg": 1000, "hard_dmg": 700, "pen": 250, "blast_r": 16.0, "blast_dmg": 700, "rof": 1.5, "mag": 2, "reload": 20.0, "spread": 0.0, "range": 3000, "snd": "bomb_drop", "fx": 3.0, "ammo": 6, "turn": 0.8, "glide": 1400.0},
	"gun105":  {"name": "105mm Howitzer", "kind": "shell", "speed": 480, "grav": 1.0, "drag": 0.0, "dmg": 1100, "hard_dmg": 700, "pen": 150, "blast_r": 22.0, "blast_dmg": 1000, "rof": 0.2, "mag": 1, "reload": 5.0, "spread": 0.05, "tracer": 1, "range": 3000, "snd": "cannon_big", "fx": 3.0, "boom": 10.0, "ammo": 40},
	"cannon40": {"name": "40mm Cannon", "kind": "shell", "speed": 880, "grav": 1.0, "drag": 0.0, "dmg": 160, "hard_dmg": 120, "pen": 60, "blast_r": 5.0, "blast_dmg": 140, "rof": 4.0, "burst": 4, "mag": 8, "reload": 1.6, "spread": 0.12, "tracer": 1, "range": 3000, "snd": "autocannon", "fx": 1.6, "ammo": 240},
	"chain30g": {"name": "30mm Gun", "kind": "shell", "speed": 1000, "grav": 1.0, "drag": 0.0, "dmg": 90, "pen": 70, "blast_r": 3.0, "blast_dmg": 55, "rof": 8.0, "mag": 200, "reload": 6.0, "spread": 0.3, "tracer": 2, "range": 3000, "snd": "chaingun", "fx": 1.0, "ammo": 1200},
	"repair":  {"name": "Repair Torch", "kind": "repair", "rof": 10.0, "mag": 999, "reload": 0.0, "range": 5, "heal": 6, "snd": "torch"},
	"satchel": {"name": "Satchel Charge", "kind": "satchel", "speed": 15, "grav": 1.0, "drag": 0.0, "dmg": 1500, "pen": 0, "blast_r": 9.0, "blast_dmg": 700, "rof": 1.0, "mag": 1, "reload": 1.0, "spread": 1.5, "range": 20, "snd": "", "fx": 2.4, "ammo": 1},
	"atgm_man": {"name": "Guided AT Missile", "kind": "atgm", "speed": 200, "grav": 0.0, "drag": 0.0, "dmg": 1200, "hard_dmg": 520, "pen": 700, "blast_r": 3.0, "blast_dmg": 90, "rof": 0.25, "mag": 1, "reload": 4.0, "spread": 0.0, "range": 1500, "snd": "missile", "fx": 1.2, "ammo": 4, "turn": 1.6, "burn": 8.0},
	# vehicle guns
	"cannon120": {"name": "120mm Gun (armour-piercing)", "kind": "shell", "speed": 1650, "grav": 1.0, "drag": 0.03, "dmg": 1100, "hard_dmg": 520, "pen": 600, "blast_r": 1.5, "blast_dmg": 60, "rof": 0.17, "mag": 1, "reload": 6.0, "spread": 0.03, "tracer": 1, "range": 2500, "snd": "cannon_big", "fx": 3.0, "ammo": 40},
	"he120":   {"name": "120mm Gun (high explosive)", "kind": "shell", "speed": 1000, "grav": 1.0, "drag": 0.03, "dmg": 260, "pen": 90, "blast_r": 9.0, "blast_dmg": 240, "rof": 0.17, "mag": 1, "reload": 6.0, "spread": 0.05, "tracer": 1, "range": 2500, "snd": "cannon_big", "fx": 3.0, "ammo": 20},
	"cannon105": {"name": "105mm Gun", "kind": "shell", "speed": 1500, "grav": 1.0, "drag": 0.035, "dmg": 800, "hard_dmg": 400, "pen": 420, "blast_r": 1.5, "blast_dmg": 50, "rof": 0.22, "mag": 1, "reload": 4.5, "spread": 0.04, "tracer": 1, "range": 2200, "snd": "cannon", "fx": 2.4, "ammo": 45},
	"auto30":  {"name": "30mm Autocannon", "kind": "shell", "speed": 1100, "grav": 1.0, "drag": 0.06, "dmg": 70, "pen": 75, "blast_r": 1.5, "blast_dmg": 25, "rof": 3.3, "mag": 50, "reload": 5.0, "spread": 0.18, "tracer": 1, "range": 1500, "snd": "autocannon", "fx": 1.2, "ammo": 400},
	"coax762": {"name": "7.62mm Machine Gun", "kind": "bullet", "speed": 850, "grav": 1.0, "drag": 0.1, "dmg": 34, "pen": 9, "rof": 13.0, "mag": 200, "reload": 6.0, "spread": 0.35, "tracer": 3, "range": 700, "snd": "mg", "fx": 0.5},
	"hmg50":   {"name": ".50 Heavy Machine Gun", "kind": "bullet", "speed": 890, "grav": 1.0, "drag": 0.08, "dmg": 55, "pen": 22, "rof": 9.0, "mag": 100, "reload": 5.0, "spread": 0.35, "tracer": 3, "range": 1000, "snd": "hmg", "fx": 0.8},
	"atgm":    {"name": "Guided Anti-Tank Missile", "kind": "atgm", "speed": 220, "grav": 0.0, "drag": 0.0, "dmg": 1300, "hard_dmg": 560, "pen": 750, "blast_r": 3.5, "blast_dmg": 100, "rof": 0.3, "mag": 2, "reload": 10.0, "spread": 0.0, "range": 2500, "snd": "missile", "fx": 1.4, "ammo": 6, "turn": 1.6, "burn": 11.0},
	"flak35":  {"name": "Twin 35mm Anti-Air Guns", "kind": "flak", "speed": 1150, "grav": 1.0, "drag": 0.05, "dmg": 40, "pen": 40, "blast_r": 7.0, "blast_dmg": 60, "rof": 18.0, "mag": 160, "reload": 6.0, "spread": 0.3, "tracer": 2, "range": 3000, "snd": "flak", "fx": 1.2, "fuze": 6.0},
	"sam":     {"name": "Anti-Air Missiles", "kind": "ir_missile", "speed": 600, "grav": 0.0, "drag": 0.0, "dmg": 420, "pen": 60, "blast_r": 9.0, "blast_dmg": 300, "rof": 1.0, "mag": 4, "reload": 14.0, "spread": 0.0, "range": 4000, "snd": "missile", "fx": 1.4, "ammo": 8, "turn": 3.5, "burn": 5.0, "lock": 1.2},
	# aircraft
	"chain30": {"name": "30mm Chain Gun", "kind": "shell", "speed": 800, "grav": 1.0, "drag": 0.06, "dmg": 80, "pen": 70, "blast_r": 2.5, "blast_dmg": 45, "rof": 10.0, "mag": 300, "reload": 8.0, "spread": 0.4, "tracer": 2, "range": 1500, "snd": "chaingun", "fx": 1.0, "ammo": 1200},
	"rockets70": {"name": "70mm Rocket Pods", "kind": "rocket", "speed": 700, "grav": 0.5, "drag": 0.0, "dmg": 220, "pen": 120, "blast_r": 6.0, "blast_dmg": 170, "rof": 8.0, "mag": 38, "reload": 15.0, "spread": 0.8, "range": 1500, "snd": "rocket", "fx": 1.0, "ammo": 76},
	"heli_atgm": {"name": "Guided Missiles", "kind": "atgm", "speed": 380, "grav": 0.0, "drag": 0.0, "dmg": 2200, "hard_dmg": 620, "pen": 800, "blast_r": 4.0, "blast_dmg": 120, "rof": 1.0, "mag": 4, "reload": 18.0, "spread": 0.0, "range": 4000, "snd": "missile", "fx": 1.4, "ammo": 8, "turn": 2.2, "burn": 10.0},
	"minigun": {"name": "7.62mm Miniguns", "kind": "bullet", "speed": 850, "grav": 1.0, "drag": 0.1, "dmg": 30, "pen": 9, "rof": 40.0, "mag": 600, "reload": 8.0, "spread": 0.8, "tracer": 4, "range": 900, "snd": "minigun", "fx": 0.6},
	"cannon20": {"name": "20mm Rotary Cannon", "kind": "shell", "speed": 1050, "grav": 1.0, "drag": 0.05, "dmg": 60, "pen": 40, "blast_r": 2.0, "blast_dmg": 30, "rof": 50.0, "mag": 500, "reload": 10.0, "spread": 0.35, "tracer": 3, "range": 1800, "snd": "rotary", "fx": 0.9},
	"aam":     {"name": "Air-to-Air Missiles", "kind": "ir_missile", "speed": 800, "grav": 0.0, "drag": 0.0, "dmg": 520, "pen": 60, "blast_r": 10.0, "blast_dmg": 350, "rof": 1.0, "mag": 4, "reload": 20.0, "spread": 0.0, "range": 5000, "snd": "missile", "fx": 1.4, "ammo": 8, "turn": 4.0, "burn": 6.0, "lock": 1.0},
	"cannon30g": {"name": "30mm Gatling Cannon", "kind": "shell", "speed": 1000, "grav": 1.0, "drag": 0.05, "dmg": 110, "pen": 70, "blast_r": 2.5, "blast_dmg": 50, "rof": 60.0, "mag": 600, "reload": 12.0, "spread": 0.45, "tracer": 3, "range": 2000, "snd": "brrt", "fx": 1.3},
	"bombs":   {"name": "500 lb Bombs", "kind": "bomb", "speed": 0, "grav": 1.0, "drag": 0.02, "dmg": 900, "pen": 200, "blast_r": 22.0, "blast_dmg": 800, "rof": 2.0, "mag": 4, "reload": 25.0, "spread": 0.0, "range": 3000, "snd": "bomb_drop", "fx": 3.0, "ammo": 8},
	# monsters' attacks (monster.gd): only for the kill feed, the killcam and the two thrown ones in flight.
	# Not players' weapons, so they need no WEAPON_HOW / WEAPON_GOOD lines.
	"m_fist":    {"name": "a giant fist", "kind": "monster"},
	"m_quake":   {"name": "a shockwave", "kind": "monster"},
	"m_leap":    {"name": "a flying leap", "kind": "monster"},
	"m_fire":    {"name": "fire breath", "kind": "monster"},
	"m_tail":    {"name": "a tail swipe", "kind": "monster"},
	"m_burst":   {"name": "a burst from below", "kind": "monster"},
	"m_gust":    {"name": "a wing gust", "kind": "monster"},
	"m_dust":    {"name": "glowing dust", "kind": "monster"},
	"m_dive":    {"name": "a diving swoop", "kind": "monster"},
	"b_collapse": {"name": "a falling building", "kind": "monster"},
	# last-ditch moves (battle.gd): not weapons you pick, so they need no WEAPON_HOW / WEAPON_GOOD lines
	"ram": {"name": "rammed", "kind": "special"},
	"last_stand": {"name": "a last stand", "kind": "special"},
	"wreck": {"name": "an exploding wreck", "kind": "special"},
	"m_boulder": {"name": "a thrown boulder", "kind": "boulder", "speed": 75, "grav": 1.0, "drag": 0.0, "dmg": 900, "pen": 3000, "blast_r": 15.0, "blast_dmg": 600, "fx": 2.6},
	"m_fireball": {"name": "a fireball", "kind": "fireball", "speed": 60, "grav": 1.0, "drag": 0.0, "dmg": 600, "pen": 3000, "blast_r": 13.0, "blast_dmg": 450, "fx": 2.0},
	"m_spit":    {"name": "sand spit", "kind": "spit", "speed": 60, "grav": 1.0, "drag": 0.0, "dmg": 600, "pen": 3000, "blast_r": 12.0, "blast_dmg": 420, "fx": 1.8},
}

## How each weapon is used, in plain words (shown under the weapon list and in the Weapons guide).
const WEAPON_HOW := {
	"rifle": "Point and shoot. Short bursts are more accurate than holding the button.",
	"lmg": "Point and shoot. A big belt of bullets: hold the button against groups of soldiers.",
	"sniper": "Press Q for the scope (Z zooms). Far away the bullet drops: aim a little high.",
	"smg": "Point and shoot, up close. Fast, but weak far away.",
	"carbine": "Point and shoot. Short bursts are more accurate.",
	"at_rocket": "Aim at a vehicle and fire: it flies in a gentle arc. Hit tanks in the side or back.",
	"gl40": "Grenades fly in an arc: just aim at the target, the launcher lifts them for the distance.",
	"repair": "Stand right next to a damaged friendly vehicle and hold the fire button.",
	"laser": "HOLD fire to shine a laser on a target. Your team's jets drop guided bombs that fly onto your red dot. Keep it on the target till the bomb hits!",
	"lgb": "Smart bombs: when a teammate puts a LASER dot on something (red LASER marker), drop near it and the bomb steers onto the dot. No dot = an ordinary bomb.",
	"gun105": "The big one: one shell at a time with a huge blast (22 m round). Aim where they'll be: the shell takes over a second to land. Q = sight.",
	"cannon40": "Eight shells in the hopper: a click fires four, hold to empty it. It reloads in under two seconds.",
	"chain30g": "A fast 30mm gun: hose down goats and light vehicles from above.",
	"knife": "Get close and click to stab. Quick, but it only reaches about two steps in front of you.",
	"headbutt_h": "Get close and click: you headbutt with your helmet and knock them back. Slow, but it hits twice as hard. The Grand Billy can only be finished with a headbutt!",
	"headbutt_g": "Billy Grunts charge at soldiers and headbutt them. Keep your distance and shoot them before they reach you!",
	"slingshot": "The goats' slingshot: glowing comet pebbles that fly in a slow arc. It stings, but it can't hurt armour.",
	"atgm_man": "GUIDED: fire, then keep your crosshair on the target until the missile hits.",
	"satchel": "Click to throw it (about 20 m): it sticks to vehicles and walls. Run back 9 m, then click again (or press B): BOOM.",
	"cannon120": "Fire when the green circle is on the crosshair. Best against tanks. Q = gunner's sight.",
	"he120": "A big blast for soldiers and light vehicles. Weak against tank armour: use 1 for tanks.",
	"cannon105": "Fire when the green circle is on the crosshair. Hit big tanks in the side or back.",
	"auto30": "Rapid shells: hold the button. Shreds light vehicles, soldiers and helicopters.",
	"coax762": "A machine gun beside the main gun, for soldiers. It can't hurt armour.",
	"hmg50": "Point and shoot. Good against soldiers, jeeps and helicopters, not tanks.",
	"atgm": "GUIDED: fire, then keep your crosshair on the target until the missile hits.",
	"flak35": "The shells burst by themselves next to aircraft: aim a little ahead of the plane.",
	"sam": "LOCK-ON: hold an aircraft in your crosshair until it says LOCKED, then fire. It chases by itself.",
	"chain30": "The gun under the nose follows your mouse. Point and shoot. From above it chews through a tank's thin ROOF.",
	"rockets70": "Rockets fly out of the nose. In a helicopter they go to your crosshair when it's near the nose; in a jet, point the whole aircraft at the target.",
	"heli_atgm": "GUIDED: fire, then keep your crosshair on the target until the missile hits. One hit can destroy a tank.",
	"minigun": "Fixed guns: point the helicopter at the target and hold the button.",
	"cannon20": "Fixed gun in the nose: steer the jet so the crosshair is on the target.",
	"aam": "LOCK-ON: hold an aircraft in your crosshair until it says LOCKED, then fire. It chases by itself.",
	"cannon30g": "Fixed gun in the nose: dive at the target and fire. It even hurts tanks from above.",
	"bombs": "Bombs fall forward: let go a little BEFORE you fly over the target, then pull up.",
}
## What each weapon is good against.
const WEAPON_GOOD := {
	"rifle": "soldiers", "lmg": "soldiers", "sniper": "soldiers far away", "smg": "soldiers up close", "carbine": "soldiers",
	"slingshot": "soldiers up close", "knife": "the Grand Billy, up close", "headbutt_g": "soldiers who let a goat get close", "headbutt_h": "finishing the Grand Billy", "at_rocket": "tanks and vehicles", "gl40": "soldiers and light vehicles", "repair": "fixing your team's vehicles", "laser": "marking tanks, statues and barns for your jets", "lgb": "anything a teammate marks with a laser", "gun105": "tanks, barns and statues", "cannon40": "soldiers and light vehicles", "chain30g": "soldiers and light vehicles",
	"atgm_man": "tanks", "satchel": "tanks up close and buildings", "cannon120": "tanks", "he120": "soldiers and light vehicles", "cannon105": "tanks",
	"auto30": "light vehicles, helicopters, soldiers", "coax762": "soldiers", "hmg50": "soldiers, jeeps, helicopters",
	"atgm": "tanks", "flak35": "helicopters and jets", "sam": "helicopters and jets", "chain30": "soldiers, light vehicles, and tanks from above",
	"rockets70": "vehicles and soldiers", "heli_atgm": "tanks", "minigun": "soldiers", "cannon20": "aircraft and light vehicles",
	"aam": "aircraft", "cannon30g": "tanks and everything on the ground", "bombs": "anything on the ground",
}
## The four ways weapons aim (the Weapons guide's top part).
const WEAPON_KINDS := [
	["GUNS (point and shoot)", "Tank cannons, machine guns, autocannons, rifles, jet cannons. Put the crosshair on the target and fire. Far away, rounds take time and drop a little: aim ahead of moving targets. In a tank the green circle shows where the gun really points: fire when it's on the crosshair."],
	["GUIDED MISSILES (follow your crosshair)", "IFV slot 2, attack helicopter slot 3, Engineer slot 3. Fire, then KEEP THE CROSSHAIR ON THE TARGET until it hits: the missile steers to where you aim. Slow (about 4 seconds a kilometre) but they go through any tank."],
	["LOCK-ON MISSILES (anti-aircraft)", "Anti-air tank slot 2, fighter jet slot 2. Hold an enemy aircraft in your crosshair: LOCKING... then LOCKED - FIRE! Fire and the missile chases it by itself. Enemies can fool it with flares."],
	["ROCKETS, BOMBS, GRENADES (no guidance)", "Rockets fly straight out of the nose: point the whole aircraft. Bombs fall forward: drop them a little before the target. Soldiers' rockets and grenades arc: aim at the target."],
	["ARMOUR", "Tanks have thick armour at the front, thinner at the sides and back, and a thin ROOF. Hits that get through the side do more damage, the back more still, and the roof most of all: from a helicopter or a jet, the 30mm guns chew through a tank's roof. NO DAMAGE or BOUNCED OFF means the armour stopped you: hit the side, back or roof, or use a guided missile."],
	["MISSILE WARNING", "In a helicopter or jet, MISSILE! means one is chasing you: press F for flares (they fool most missiles, then need about 9 seconds to recharge)."],
	["LAST-DITCH MOVES (when nothing else works)", "RAMMING: drive into an enemy vehicle fast. The heavier one wins: a tank crushes a jeep, but a jeep hardly scratches a tank, and ramming hurts you too. LAST STAND: in a tank, car or helicopter, get close to the enemy, press B (ARMED!), then press B again: it blows itself up and badly hurts every enemy inside the red ring. Wait 8 seconds to cancel. ATTACK DIVE: a jet's autopilot pulls up before the ground; press B to switch it off and fly into the target (B again switches it back on). Both cost you your vehicle and one of your team's lives: one for one doesn't win a battle, so go for a group, a barn or a statue, or save it for when you're ahead. SATCHEL CHARGE (Engineer, 4): throw it onto a vehicle or wall, run back, click again or press B. EXPLODING WRECKS: a destroyed vehicle blows up and hurts enemies right next to it, so don't park next to one."],
]

# ---------------------------------------------------------------- last-ditch moves
## Ramming: the speed change a crash forces on a vehicle (from the two masses) does damage above RAM_SAFE m/s;
## RAM_FULL m/s more than that is about its whole health.
const RAM_SAFE := 2.5
const RAM_FULL := 13.0
## Last stand (2.1.8, the owner: "get close and press B, press B again"): people in any vehicle but the gunship and
## the jets ARM it with B at any health, and B again within ARM_TIME seconds blows it up. Bots only do it at or under
## LAST_STAND_HP of their health, after LAST_STAND_HOLD seconds. It always costs the vehicle and one of our lives.
const LAST_STAND_HP := 0.4
const LAST_STAND_HOLD := 2.0
const ARM_TIME := 8.0
const ARM_MIN := 0.35             # seconds after arming before the second B counts (a nervous double tap isn't a yes)
## Attack dive: B in a jet turns its autopilot off; whatever it then flies into, or passes this close to, sets it off.
const DIVE_FUSE := 9.0
const DIVE_HIT := 6000.0          # what it does to the vehicle it hits, or the one right next to it (more than any evolved goat tank has)
const DIVE_HIT_BOSS := 2600.0     # ... and to a boss (the Goat General has 15000)
const TOUCHING := 5.0             # metres between the two hulls that count as "right next to it"


## The last stand's blast for a vehicle: [radius m, damage]. Heavier vehicles carry more ammunition.
static func last_stand_blast(mass: float, air := false) -> Array:
	var t := mass / 1000.0
	if air:
		return [14.0 + t * 0.15, 1300.0 + t * 40.0]          # (one dive smashes a barn) an aircraft full of fuel, rockets and bombs
	return [8.0 + t * 0.15, 600.0 + t * 22.0]


## A wreck cooking off: [radius m, damage]. `big` = its ammunition went up.
static func wreck_blast(mass: float, big: bool) -> Array:
	var t := mass / 1000.0
	var r := 5.0 + t * 0.07
	var d := 150.0 + t * 6.0
	return [r * 1.3, d * 1.5] if big else [r, d]


# ---------------------------------------------------------------- vehicles
## kind: ground (tracked or wheeled), heli or jet. Everything faces -Z, its origin is on the ground
## under its middle when it stands on flat ground (aircraft too: their origin is under the belly).
## box/box_y: the hull's collision box (size) and the height of its centre. turret_box/turret_y: the turret's box,
## centred on the turret ring (it turns with the turret). armor mm: front, side, rear, top.
## wheels: wheel centres (x, y, z) at rest, wheel_r their radius, susp the suspension travel each way.
## The model (models.gd) puts its wheels, turret ring ("Turret"), gun pivot ("Turret/Gun") and muzzles where the data says.
## turret_pos: where the turret ring sits on the hull. gun_pos: where the gun pivot sits on the turret.
## weapons: slot 1, slot 2 and an optional slot 3 (keys 1 2 3).
## power (ground vehicles): watts at the tracks or wheels. The pull is power / speed, capped by grip, so like real
## tanks they pull hardest when slow and can crawl up steep hills.
static var VEHICLES := {   # static var, not const: the wheel lists are built by _tracks()
	"mbt": {"name": "Main Battle Tank", "desc": "Thick armour and a 120mm gun that stays on the crosshair while you drive. Deadly when it hits.",
		"kind": "ground", "tracked": true, "role": "tank", "hp": 2100, "mass": 55000.0,
		"box": Vector3(3.6, 1.1, 7.4), "box_y": 1.05, "turret_box": Vector3(2.9, 0.85, 3.6), "turret_y": 2.0,
		"turret_pos": Vector3(0, 1.6, 0.4), "gun_pos": Vector3(0, 0.45, -1.2), "gun_len": 5.3,
		"armor": [520, 110, 50, 40], "turret_armor": [650, 180, 80, 40],
		"wheels": _tracks(1.45, 0.42, [-2.85, -1.75, -0.65, 0.45, 1.55, 2.65]), "wheel_r": 0.42, "susp": 0.28,
		"power": 560000.0, "max_speed": 18.0, "reverse": 8.0, "turn": 0.75, "grip": 1.4,
		"turret_speed": 40.0, "elev_speed": 8.0, "elev": [-9.0, 20.0],
		"weapons": ["cannon120", "he120", "coax762"], "amphibious": false, "price": 0},
	"light_tank": {"name": "Light Tank", "desc": "Fast scout tank with a 105mm gun. Thin armour: hit and run.",
		"kind": "ground", "tracked": true, "role": "tank", "hp": 1425, "mass": 25000.0,
		"box": Vector3(3.0, 1.0, 6.4), "box_y": 0.95, "turret_box": Vector3(2.4, 0.75, 2.9), "turret_y": 1.75,
		"turret_pos": Vector3(0, 1.45, 0.3), "gun_pos": Vector3(0, 0.4, -1.0), "gun_len": 4.6,
		"armor": [120, 40, 25, 20], "turret_armor": [150, 50, 30, 20],
		"wheels": _tracks(1.2, 0.38, [-2.4, -1.2, 0.0, 1.2, 2.4]), "wheel_r": 0.38, "susp": 0.3,
		"power": 420000.0, "max_speed": 21.0, "reverse": 9.0, "turn": 0.95, "grip": 1.4,
		"turret_speed": 55.0, "elev_speed": 10.0, "elev": [-10.0, 20.0],
		"weapons": ["cannon105", "coax762"], "amphibious": false, "price": 0},
	"ifv": {"name": "Infantry Fighting Vehicle", "desc": "30mm autocannon and guided missiles. It can swim across rivers.",
		"kind": "ground", "tracked": true, "role": "ifv", "hp": 1275, "mass": 27000.0,
		"box": Vector3(3.3, 1.5, 6.6), "box_y": 1.15, "turret_box": Vector3(2.0, 0.7, 2.3), "turret_y": 2.25,
		"turret_pos": Vector3(0, 1.9, 0.6), "gun_pos": Vector3(0, 0.3, -0.7), "gun_len": 2.9,
		"armor": [70, 35, 20, 15], "turret_armor": [70, 30, 20, 15],
		"wheels": _tracks(1.35, 0.36, [-2.6, -1.55, -0.5, 0.55, 1.6, 2.6]), "wheel_r": 0.36, "susp": 0.3,
		"power": 400000.0, "max_speed": 19.0, "reverse": 8.0, "turn": 0.9, "grip": 1.3,
		"turret_speed": 60.0, "elev_speed": 30.0, "elev": [-9.0, 55.0],
		"weapons": ["auto30", "atgm", "coax762"], "amphibious": true, "price": 0},
	"apc": {"name": "8x8 Armoured Car", "desc": "Eight big wheels, very fast on roads, heavy machine gun. Swims.",
		"kind": "ground", "tracked": false, "role": "apc", "hp": 1050, "mass": 18000.0,
		"box": Vector3(2.9, 1.5, 7.6), "box_y": 1.45, "turret_box": Vector3(1.2, 0.6, 1.4), "turret_y": 2.6,
		"turret_pos": Vector3(0, 2.25, 0.4), "gun_pos": Vector3(0, 0.3, -0.3), "gun_len": 1.7,
		"armor": [30, 16, 12, 10], "turret_armor": [20, 15, 10, 10],
		"wheels": _wheels(1.25, 0.6, [-2.7, -1.35, 1.35, 2.7]), "wheel_r": 0.6, "susp": 0.32,
		"power": 330000.0, "max_speed": 27.0, "reverse": 9.0, "turn": 0.6, "grip": 1.15, "steer_axles": 2,
		"turret_speed": 90.0, "elev_speed": 45.0, "elev": [-10.0, 60.0],
		"weapons": ["hmg50", "coax762"], "amphibious": true, "price": 0},
	"jeep": {"name": "Light Utility Vehicle", "desc": "The fastest thing on wheels, with a .50 machine gun. No armour.",
		"kind": "ground", "tracked": false, "role": "jeep", "hp": 480, "mass": 2600.0,
		"box": Vector3(2.1, 1.0, 4.6), "box_y": 1.05, "turret_box": Vector3(0.8, 0.5, 0.8), "turret_y": 2.25,
		"turret_pos": Vector3(0, 1.95, 0.3), "gun_pos": Vector3(0, 0.25, -0.2), "gun_len": 1.6,
		"armor": [6, 5, 5, 3], "turret_armor": [6, 6, 6, 3],
		"wheels": _wheels(0.95, 0.45, [-1.6, 1.6]), "wheel_r": 0.45, "susp": 0.3,
		"power": 110000.0, "max_speed": 34.0, "reverse": 10.0, "turn": 0.62, "grip": 1.05, "steer_axles": 1,
		"turret_speed": 160.0, "elev_speed": 80.0, "elev": [-15.0, 65.0],
		"weapons": ["hmg50"], "amphibious": false, "price": 0},
	"spaag": {"name": "Anti-Air Tank", "desc": "Radar and twin 35mm guns that burst near aircraft, plus anti-air missiles.",
		"kind": "ground", "tracked": true, "role": "aa", "hp": 1200, "mass": 41000.0,
		"box": Vector3(3.4, 1.2, 7.0), "box_y": 1.05, "turret_box": Vector3(2.6, 1.2, 2.8), "turret_y": 2.25,
		"turret_pos": Vector3(0, 1.65, 0.6), "gun_pos": Vector3(0, 0.75, -0.3), "gun_len": 3.6,
		"armor": [60, 30, 20, 15], "turret_armor": [35, 20, 15, 15],
		"wheels": _tracks(1.4, 0.4, [-2.75, -1.65, -0.55, 0.55, 1.65, 2.75]), "wheel_r": 0.4, "susp": 0.28,
		"power": 520000.0, "max_speed": 18.0, "reverse": 8.0, "turn": 0.8, "grip": 1.35,
		"turret_speed": 90.0, "elev_speed": 60.0, "elev": [-5.0, 85.0],
		"weapons": ["flak35", "sam"], "amphibious": false, "price": 0},
	"attack_heli": {"name": "Attack Helicopter", "desc": "Chain gun under the nose, rocket pods and guided missiles.",
		"kind": "heli", "role": "attack_heli", "hp": 1350, "mass": 8000.0,
		"box": Vector3(2.2, 2.4, 13.5), "box_y": 2.2, "armor": [20, 15, 12, 12],
		"turret_pos": Vector3(0, 1.2, -4.2), "gun_pos": Vector3(0, -0.15, 0), "gun_len": 1.6,
		"max_speed": 82.0, "accel": 16.0, "climb": 14.0, "yaw_rate": 85.0, "tilt": 22.0,
		"turret_speed": 120.0, "elev_speed": 90.0, "elev": [-60.0, 11.0], "rotor_r": 7.3,
		"weapons": ["chain30", "rockets70", "heli_atgm"], "price": 0},
	"scout_heli": {"name": "Scout Helicopter", "desc": "Small, quick and nimble. Twin miniguns and rockets.",
		"kind": "heli", "role": "scout_heli", "hp": 780, "mass": 2500.0,
		"box": Vector3(1.8, 2.2, 9.0), "box_y": 1.6, "armor": [8, 6, 6, 6],
		"turret_pos": Vector3(0, 1.0, -1.5), "gun_pos": Vector3(0, 0, 0), "gun_len": 1.0,
		"max_speed": 70.0, "accel": 20.0, "climb": 16.0, "yaw_rate": 120.0, "tilt": 26.0,
		"turret_speed": 0.0, "elev_speed": 0.0, "elev": [0.0, 0.0], "rotor_r": 4.2,
		"weapons": ["minigun", "rockets70"], "price": 0},
	"fighter": {"name": "Fighter Jet", "desc": "Supersonic dogfighter. Rotary cannon and air-to-air missiles.",
		"kind": "jet", "role": "fighter", "hp": 1050, "mass": 12000.0,
		"box": Vector3(10.0, 2.0, 15.5), "box_y": 1.9, "armor": [10, 8, 8, 8],
		"min_speed": 45.0, "cruise": 160.0, "max_speed": 330.0, "accel": 55.0, "pitch_rate": 42.0, "turn": 95.0, "roll_rate": 220.0, "yaw_rate": 18.0,
		"weapons": ["cannon20", "aam", "lgb"], "price": 0},
	"attack_jet": {"name": "Ground Attack Jet", "desc": "Slow, tough tank-buster. Huge 30mm gatling and bombs.",
		"kind": "jet", "role": "attack_jet", "hp": 1800, "mass": 14000.0,
		"box": Vector3(16.0, 2.4, 15.0), "box_y": 2.0, "armor": [30, 20, 15, 20],
		"min_speed": 35.0, "cruise": 110.0, "max_speed": 200.0, "accel": 35.0, "pitch_rate": 32.0, "turn": 70.0, "roll_rate": 140.0, "yaw_rate": 14.0,
		"weapons": ["cannon30g", "bombs", "rockets70"], "price": 0},
	"gunship": {"name": "Gunship", "desc": "A big propeller plane that circles the battle and fires down from its side: a 105mm cannon, a 40mm and a 30mm. It flies itself.",
		"kind": "jet", "role": "gunship", "orbit": true, "hp": 4200, "mass": 60000.0,
		"box": Vector3(40.0, 4.0, 30.0), "box_y": 3.0, "armor": [15, 12, 12, 12],
		"turret_pos": Vector3(-2.6, 2.4, -2.0), "gun_pos": Vector3(0, 0, 0), "gun_len": 2.5,
		"min_speed": 60.0, "cruise": 72.0, "max_speed": 90.0, "accel": 10.0, "pitch_rate": 12.0, "roll_rate": 30.0, "yaw_rate": 6.0,
		"turret_speed": 70.0, "elev_speed": 60.0, "elev": [-88.0, -5.0],
		"orbit_r": 520.0, "orbit_h": 420.0,
		"weapons": ["gun105", "cannon40", "chain30g"], "price": 0},
}
const VEHICLE_ORDER := ["mbt", "light_tank", "ifv", "apc", "jeep", "spaag", "attack_heli", "scout_heli", "fighter", "attack_jet", "gunship"]
## Seats a team may fill with each kind at once (people and bots together).
const TEAM_LIMITS := {"heli": 3, "jet": 3}     # "gunship": by vehicle id (battle.air_slot_free)

# ---------------------------------------------------------------- upgrades (the garage)
const UPGRADES := {
	"armor": {"name": "Armour", "desc": "+12% health and armour a level"},
	"engine": {"name": "Engine", "desc": "+8% speed and acceleration a level"},
	"guns": {"name": "Firepower", "desc": "+10% damage and 8% faster reloads a level"},
	"snorkel": {"name": "Snorkel", "desc": "A breathing tube for the engine: drive through water up to 4.5 m deep without flooding",
		"prices": [200], "ground_only": true},
}
const UPGRADE_PRICES := [150, 350, 700]   # level 1, 2, 3 (an upgrade with its own "prices" has those instead)
const FLOOD_DEPTH := 1.3                  # water deeper than this floods an engine that can't swim...
const SNORKEL_DEPTH := 4.5                # ...or this deep with a snorkel


## How many levels an upgrade has, and what the next one costs.
static func upgrade_max(k: String) -> int:
	return (UPGRADES[k].get("prices", UPGRADE_PRICES) as Array).size() if UPGRADES.has(k) else 0


static func upgrade_price(k: String, lv: int) -> int:
	var pr: Array = UPGRADES[k].get("prices", UPGRADE_PRICES)
	return int(pr[clampi(lv, 0, pr.size() - 1)])


## Can this vehicle have this upgrade? (the snorkel: ground vehicles that can't swim)
static func upgrade_fits(k: String, vehicle_id: String) -> bool:
	if not UPGRADES.has(k) or not VEHICLES.has(vehicle_id):
		return false
	if UPGRADES[k].get("ground_only", false):
		return str(VEHICLES[vehicle_id]["kind"]) == "ground" and not VEHICLES[vehicle_id].get("amphibious", false)
	return true
const REWARDS := {"kill_soldier": 10, "kill_vehicle": 30, "kill_air": 40, "capture": 20, "assist": 5, "win": 120, "lose": 40,
	"kill_monster": 150, "monster_assist": 50, "clear_building": 25, "statue": 100, "hostages": 40, "sector": 30}

# ---------------------------------------------------------------- factions (the campaign tournament)
## Fight them in order; beat all six to win the tournament. Each has its own home map (biome),
## favourite vehicles (bots pick from `mix`), a camouflage and how well its bots shoot (skill 0..1).
const FACTIONS := [
	{"id": "scorpions", "name": "Desert Scorpions", "biome": "desert", "camo": "desert", "skill": 0.35, "seed": 1101,
		"desc": "Raiders in fast jeeps and armoured cars, hiding in the dunes.",
		"mix": {"jeep": 4, "apc": 3, "light_tank": 2, "soldier": 6, "scout_heli": 1}},
	{"id": "vipers", "name": "Jungle Vipers", "biome": "jungle", "camo": "jungle", "skill": 0.45, "seed": 2202,
		"desc": "Swamp fighters. Mud, rivers and helicopters over the trees.",
		"mix": {"ifv": 3, "apc": 2, "scout_heli": 2, "attack_heli": 1, "soldier": 7, "jeep": 1}},
	{"id": "bears", "name": "Iron Bears", "biome": "snow", "camo": "winter", "skill": 0.55, "seed": 3303,
		"desc": "Heavy tanks on the frozen steppe. Their armour is the thickest.",
		"mix": {"mbt": 5, "ifv": 2, "spaag": 2, "soldier": 5, "attack_heli": 1, "fighter": 1}},
	{"id": "hawks", "name": "Sky Hawks", "biome": "mountains", "camo": "grey", "skill": 0.65, "seed": 4404,
		"desc": "Masters of the air: jets and helicopters over mountain passes.",
		"mix": {"fighter": 3, "attack_jet": 2, "attack_heli": 2, "spaag": 1, "light_tank": 2, "soldier": 5}},
	{"id": "legion", "name": "Steel Legion", "biome": "temperate", "camo": "woodland", "skill": 0.75, "seed": 5505,
		"desc": "A full army in the farmland: every kind of vehicle, well led.",
		"mix": {"mbt": 3, "ifv": 2, "spaag": 1, "attack_heli": 2, "fighter": 1, "attack_jet": 1, "soldier": 5, "apc": 1}},
	{"id": "tide", "name": "Black Tide", "biome": "island", "camo": "black", "skill": 0.9, "seed": 6606,
		"desc": "The tournament champions. Elite crews on a fortified island.",
		"mix": {"mbt": 3, "ifv": 2, "spaag": 1, "attack_heli": 2, "scout_heli": 1, "fighter": 2, "attack_jet": 1, "soldier": 4}},
]

# ---------------------------------------------------------------- monsters (the Monster Campaign)
## Our own giant monsters (original names and looks). Everybody is on Blue; the monster is Red. It has one big
## health bar: bring it to 0 to win. Blue loses when its tickets run out (every loss costs one) or time is up.
## height: metres (the model is built smaller and drawn `scale` times bigger). hp: health. walk/run: m/s on the ground (fly: in the air). bullet_mul: how much of a bullet's
## damage gets through its hide (0 = bullets bounce off), blast_mul: explosions, weak_mul: hits on the glowing
## weak spot. attacks: range [min, max] metres, cd: seconds before it can do it again, wind: the warning time
## (the model winds up, the HUD says DODGE), dmg/r/push: damage, radius and how hard it throws vehicles.
## how/good: the HOW TO BEAT IT box. Models: models_monster.gd. Behaviour: monster.gd.
const MONSTERS := {
	"ape": {"name": "Thunderback", "title": "the Giant Ape", "height": 34.0, "scale": 1.4, "hp": 270000.0, "walk": 6.0, "run": 10.0,
		"bullet_mul": 0.25, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 0,
		"weak_name": "the glowing scar on its chest",
		"attacks": {
			"swat": {"range": [0.0, 32.0], "cd": 3.0, "wind": 0.9, "dmg": 900.0, "r": 18.0, "push": 14.0, "wid": "m_fist"},
			"pound": {"range": [0.0, 42.0], "cd": 7.0, "wind": 1.3, "dmg": 800.0, "r": 32.0, "push": 10.0, "wid": "m_quake"},
			"throw": {"range": [60.0, 380.0], "cd": 5.0, "wind": 1.6, "wid": "m_boulder"},
			"leap": {"range": [90.0, 260.0], "cd": 12.0, "wind": 0.8, "dmg": 1100.0, "r": 28.0, "push": 16.0, "wid": "m_leap"},
			"roar": {"range": [0.0, 9999.0], "cd": 30.0, "wind": 2.2}},
		"desc": "A giant ape as tall as a twelve-storey building. It throws boulders and leaps onto tanks.",
		"how": "Thunderback throws boulders and leaps at you, so keep moving! When it lifts a boulder over its head, drive sideways. Shoot the GLOWING SCAR on its chest for triple damage.",
		"good": "Tank guns, guided missiles and rocket pods. Bullets only tickle it."},
	"lizard": {"name": "Scorchjaw", "title": "the Fire Lizard", "height": 42.0, "scale": 1.4, "hp": 280000.0, "walk": 5.5, "run": 9.0,
		"bullet_mul": 0.2, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 1,
		"weak_name": "the glowing spikes on its back",
		"attacks": {
			"breath": {"range": [0.0, 90.0], "cd": 6.5, "wind": 1.0, "time": 3.0, "dps": 420.0, "cone": 22.0, "wid": "m_fire"},
			"fireball": {"range": [90.0, 360.0], "cd": 4.0, "wind": 1.0, "wid": "m_fireball"},
			"tail": {"range": [0.0, 46.0], "cd": 6.0, "wind": 0.7, "dmg": 800.0, "r": 26.0, "push": 18.0, "wid": "m_tail"},
			"stomp": {"range": [0.0, 32.0], "cd": 7.0, "wind": 1.0, "dmg": 600.0, "r": 24.0, "push": 8.0, "wid": "m_quake"},
			"roar": {"range": [0.0, 9999.0], "cd": 30.0, "wind": 2.2}},
		"desc": "A fire-breathing lizard from the mountain caves. Its back spikes glow like coals.",
		"how": "Scorchjaw breathes fire 90 m in front of it: NEVER stay in front! From further away it spits fireballs: keep moving. Circle round and shoot the GLOWING SPIKES on its back (triple damage). Helicopters and jets can hit them from above. Watch the tail behind it.",
		"good": "Helicopters and jets from above, tanks from the side. Bullets barely hurt it."},
	"worm": {"name": "The Burrower", "title": "the Sand Worm", "height": 40.0, "scale": 1.4, "hp": 290000.0, "walk": 15.0, "run": 15.0,
		"bullet_mul": 0.3, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 2, "up_time": 16.0, "under_time": 9.0,
		"weak_name": "its glowing mouth",
		"attacks": {
			"burst": {"range": [0.0, 9999.0], "cd": 0.0, "wind": 2.6, "dmg": 1000.0, "r": 18.0, "push": 22.0, "wid": "m_burst"},
			"slam": {"range": [0.0, 60.0], "cd": 6.0, "wind": 1.2, "dmg": 800.0, "r": 12.0, "push": 14.0, "wid": "m_quake"},
			"spit": {"range": [40.0, 360.0], "cd": 3.0, "wind": 0.9, "wid": "m_spit"},
			"roar": {"range": [0.0, 9999.0], "cd": 20.0, "wind": 2.0}},
		"desc": "A worm as long as a train that swims through the sand and bursts up under its prey.",
		"how": "The Burrower hides under the sand. When the ground SHAKES around you, drive away fast! When it comes up, everyone shoot its GLOWING MOUTH before it digs back down. Underground it can't be hurt.",
		"good": "Everything, while it's up. Fast vehicles to escape the shaking ground."},
	"moth": {"name": "Duskwing", "title": "the Giant Moth", "height": 18.0, "scale": 1.3, "hp": 170000.0, "walk": 3.0, "run": 20.0,
		"bullet_mul": 0.3, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 3, "fly": true, "span": 73.0, "rest_every": 55.0, "rest_time": 14.0,
		"weak_name": "its glowing head",
		"attacks": {
			"gust": {"range": [0.0, 170.0], "cd": 6.0, "wind": 1.5, "dmg": 500.0, "r": 34.0, "push": 16.0, "wid": "m_gust"},
			"dust": {"range": [0.0, 200.0], "cd": 12.0, "wind": 1.2, "time": 10.0, "r": 38.0, "dps": 70.0, "wid": "m_dust"},
			"dive": {"range": [80.0, 420.0], "cd": 8.0, "wind": 1.0, "dmg": 950.0, "r": 16.0, "push": 12.0, "wid": "m_dive"},
			"roar": {"range": [0.0, 9999.0], "cd": 30.0, "wind": 2.0}},
		"desc": "A moth with wings wider than a football pitch. It flies over the jungle at dusk.",
		"how": "Duskwing FLIES, so anti-air is king: anti-air tanks, fighter jets and lock-on missiles chase it. Stay out of its GLOWING DUST. Every minute it LANDS to rest: then everybody shoot it! Its head glows: triple damage.",
		"good": "Anti-air tanks, fighter jets, lock-on missiles. Everything while it rests on the ground."},
	"golem": {"name": "Old Granite", "title": "the Rock Giant", "height": 39.0, "scale": 1.4, "hp": 390000.0, "walk": 3.5, "run": 5.0,
		"bullet_mul": 0.0, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 4,
		"weak_name": "the glowing crystal in its chest",
		"attacks": {
			"slam": {"range": [0.0, 36.0], "cd": 5.0, "wind": 1.1, "dmg": 900.0, "r": 24.0, "push": 12.0, "wid": "m_fist"},
			"throw": {"range": [50.0, 420.0], "cd": 4.5, "wind": 1.6, "wid": "m_boulder"},
			"quake": {"range": [0.0, 70.0], "cd": 11.0, "wind": 1.8, "dmg": 450.0, "r": 60.0, "push": 12.0, "wid": "m_quake"},
			"roar": {"range": [0.0, 9999.0], "cd": 30.0, "wind": 2.2}},
		"desc": "A walking mountain of rock and ice with a crystal heart that glows blue.",
		"how": "Old Granite is made of rock: BULLETS BOUNCE OFF. Use tank shells, rockets, guided missiles and bombs. Aim for the GLOWING CRYSTAL in its chest (triple damage). When it lifts a foot high, get away: the quake throws tanks around.",
		"good": "Tank shells, rockets, guided missiles and bombs. NOT bullets."},
	"billy": {"name": "The Ram King", "title": "the Giant Goat", "height": 30.0, "scale": 1.4, "hp": 260000.0, "walk": 6.0, "run": 11.0,
		"bullet_mul": 0.25, "blast_mul": 1.0, "weak_mul": 3.0, "voice": 0,
		"weak_name": "the glowing comet stone on its forehead",
		"attacks": {
			"swat": {"range": [0.0, 32.0], "cd": 3.0, "wind": 0.9, "dmg": 900.0, "r": 18.0, "push": 14.0, "wid": "m_fist"},
			"pound": {"range": [0.0, 42.0], "cd": 7.0, "wind": 1.3, "dmg": 800.0, "r": 32.0, "push": 10.0, "wid": "m_quake"},
			"throw": {"range": [60.0, 380.0], "cd": 5.0, "wind": 1.6, "wid": "m_boulder"},
			"leap": {"range": [90.0, 260.0], "cd": 12.0, "wind": 0.8, "dmg": 1100.0, "r": 28.0, "push": 16.0, "wid": "m_leap"},
			"roar": {"range": [0.0, 9999.0], "cd": 30.0, "wind": 2.2}},
		"desc": "A goat as tall as a ten-storey building, with golden horns, a crooked crown and a glowing comet stone in its forehead.",
		"how": "The Ram King CHARGES at tanks and flings boulders with its teeth, so keep moving! When it lowers its horns, drive sideways. When it rears up on its back legs, get away: it stomps! Shoot the GLOWING COMET STONE on its forehead for triple damage.",
		"good": "Tank guns, guided missiles and rocket pods from the front. Bullets only tickle its shaggy fur."},
}
const MONSTER_ORDER := ["ape", "lizard", "worm", "moth", "golem", "billy"]
## The Monster Campaign: beat them in order. people_damage: share of damage people take (gentle at first).
const MONSTER_STAGES := [
	{"name": "Thunderback", "monsters": ["ape"], "map": "valley", "tickets": 80, "people_damage": 0.45, "reward": 150},
	{"name": "Scorchjaw", "monsters": ["lizard"], "map": "pass", "tickets": 80, "people_damage": 0.5, "reward": 180},
	{"name": "The Burrower", "monsters": ["worm"], "map": "dunes", "tickets": 80, "people_damage": 0.55, "reward": 200},
	{"name": "Duskwing", "monsters": ["moth"], "map": "swamp", "tickets": 80, "people_damage": 0.6, "reward": 220},
	{"name": "Old Granite", "monsters": ["golem"], "map": "steppe", "tickets": 90, "people_damage": 0.65, "reward": 250},
	{"name": "Fire and Wings", "monsters": ["lizard", "moth"], "map": "atoll", "tickets": 130, "people_damage": 0.7, "reward": 400, "hp_mul": 0.5,
		"desc": "The final battle: Scorchjaw and Duskwing together on Black Island. One on the ground, one in the air."},
]


static func monster_stage(i: int) -> Dictionary:
	return MONSTER_STAGES[clampi(i, 0, MONSTER_STAGES.size() - 1)]


# ---------------------------------------------------------------- Goat War Front: the campaign
## The levels, in order. map: the battlefield (MAPS or, later, a city). sectors: which of the map's flag spots
## (0 = by the goats' base .. 4 = by ours) hold a goat statue and a hostage pen, in the order we take them; the
## goats' HQ by their base is always the last sector. squad: the goats' soldiers; mix: soldiers and vehicles.
## statue_hp: a sector statue (the HQ's has 2.5 times more). ready = false: shown as COMING SOON.
## "sky" (2.0.13): the level's own time of day and weather on top of its map's biome (Look.sky_override):
## late afternoon on the dunes, fog over London, sunset in Cairo, a polar sun, dusk in Moscow and Las Vegas, the
## comet's green glow. `--plain-sky` turns them off (tests).
const GOAT_LEVELS := [
	# 2.1.0: where it all began, as a gentle first battle (few goats, slow evolution, lots of lives)
	{"id": "farm", "sky": {"sun_elev": 21.0, "sun_az": 100.0, "sun_color": Color(1.0, 0.88, 0.70), "sun_energy": 2.1, "horizon": Color(0.88, 0.80, 0.72), "fog": 0.0005},
		"name": "The Farm Where It Began", "place": "Comet Farm", "map": "farm", "ready": true,
		"sectors": [4, 2], "hostages": 4, "lives": 140, "time": 1500.0, "people_damage": 0.4, "skill": 0.25,
		"statue_hp": 3200.0, "reward": 150, "evo_rate": 0.5, "reserve": 16, "reserve_hq": 22,
		"squad": {"goat_grunt": 6, "goat_gunner": 1, "goat_bleater": 1},
		"mix": {"soldier": 9, "jeep": 1},
		"type": "FIRST BATTLE",
		"desc": "The farm where the comet fell. Only a few goats guard it: the best place to learn. Smash two statues and free the farmer's family.",
		"brief": "FIRST BATTLE: take your time. A tank's shells smash the statue; then walk up to the pen to free the family.",
		"story": "This is where the comet came down, and where the first goats ate the glowing grass and stood up. The farmer's family is still in their pen. Get them out, and the fight back begins."},
	{"id": "pitchfork", "name": "Operation Pitchfork", "place": "Green Valley", "map": "valley", "ready": true,
		"sectors": [4, 2, 1], "hostages": 6, "lives": 110, "time": 1500.0, "people_damage": 0.5, "skill": 0.38,
		"statue_hp": 4600.0, "reward": 250,
		"squad": {"goat_grunt": 7, "goat_gunner": 2, "goat_bazooka": 1, "goat_bleater": 1},
		"mix": {"soldier": 12, "jeep": 2, "light_tank": 1, "apc": 1},
		"type": "COMBINED ARMS",
		"desc": "The Horde has taken the farms outside the city. Smash their first statues, free the farmers, and open the road to the cities.",
		"brief": "COMBINED ARMS: everything we have, sector by sector. Tanks and helicopters smash the statues; soldiers free the hostages.",
		"story": "It started with a comet. The first sign was at a farm: goats headbutting kids, for no reason at all. Then the goats that ate the glowing grass stood up, learned to use tools, then learned to use OURS. Now they hold every farm in Green Valley."},
	{"id": "stampede", "sky": {"sun_elev": 19.0, "sun_az": 250.0, "sun_color": Color(1.0, 0.80, 0.56), "sun_energy": 2.5, "horizon": Color(0.92, 0.74, 0.56), "haze_color": Color(0.92, 0.76, 0.58)}, "name": "Dune Stampede", "place": "Scorpion Dunes", "map": "dunes", "ready": true, "type": "TANK BATTLE",
		"sectors": [4, 2, 0], "hostages": 6, "lives": 120, "time": 1500.0, "people_damage": 0.55, "skill": 0.45,
		"statue_hp": 5200.0, "reward": 300,
		"squad": {"goat_grunt": 4, "goat_gunner": 2, "goat_bazooka": 3, "goat_bleater": 1},
		"mix": {"soldier": 6, "light_tank": 3, "mbt": 2, "apc": 2, "jeep": 3},
		"our_mix": {"mbt": 4, "light_tank": 3, "ifv": 3, "apc": 2, "jeep": 1, "soldier": 3},
		"desc": "Armoured cavalry: our tanks against the Horde's stolen tanks across the desert dunes. Hit their sides!",
		"brief": "TANK BATTLE: the goats have stolen tanks and painted horns on them. Take a tank or an armoured car, flank them across the dunes and hit their sides and backs. Watch out for Bazooka Billies hiding on the ridges."},
	{"id": "airstrike", "sky": {"sun_elev": 24.0, "sun_az": 105.0, "sun_color": Color(1.0, 0.90, 0.76), "horizon": Color(0.80, 0.84, 0.90)}, "name": "Hawk Pass Airstrike", "place": "Hawk Pass", "map": "pass", "ready": true, "type": "AIR ASSAULT",
		"sectors": [4, 2, 1], "hostages": 6, "lives": 120, "time": 1500.0, "people_damage": 0.6, "skill": 0.5,
		"statue_hp": 5200.0, "reward": 350,
		"squad": {"goat_grunt": 5, "goat_gunner": 2, "goat_bazooka": 2, "goat_bleater": 1},
		"mix": {"soldier": 8, "spaag": 3, "light_tank": 2, "jeep": 2},
		"our_mix": {"attack_heli": 3, "scout_heli": 2, "fighter": 2, "attack_jet": 3, "soldier": 4, "ifv": 2, "mbt": 1},
		"desc": "Air assault: helicopters and jets hit the goats' statues in the mountains, then soldiers fly in to free the hostages.",
		"brief": "AIR ASSAULT: the goats hold a mountain pass that tanks can hardly climb. Take an attack helicopter or a ground-attack jet and smash the statues from the air (rockets, missiles, bombs). Their stolen anti-air tanks fire back: kill them first and use flares (F). Then land soldiers by the pens to free the hostages."},
	{"id": "newyork", "sky": {"sun_elev": 30.0, "sun_energy": 1.7, "clouds": 0.8, "overcast": 0.6, "horizon": Color(0.72, 0.75, 0.80), "haze_color": Color(0.74, 0.77, 0.82), "fog": 0.0005}, "name": "Downtown Goat York", "place": "New York", "map": "nyc", "town": true, "ready": true, "type": "CITY FIGHT",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 6, "lives": 140, "time": 1800.0, "people_damage": 0.6, "skill": 0.5,
		"statue_hp": 5200.0, "reward": 400,
		"squad": {"goat_grunt": 5, "goat_gunner": 3, "goat_bazooka": 2, "goat_bleater": 1},
		"mix": {"soldier": 10, "light_tank": 2, "apc": 2, "jeep": 2},
		"our_mix": {"mbt": 3, "ifv": 3, "apc": 2, "attack_heli": 2, "soldier": 6},
		"desc": "Downtown New York: goats in every window, towers that crumble, and the city's biggest statue in the central plaza.",
		"brief": "CITY FIGHT: the goats are hiding in the buildings, at the windows and on the roofs. Tank shells and rockets knock walls down, and whole floors come crashing down with the goats inside. Fight street by street to the plaza, where they built the city's biggest statue."},
	{"id": "london", "sky": {"sun_elev": 22.0, "sun_energy": 1.4, "clouds": 0.9, "overcast": 0.8, "horizon": Color(0.74, 0.76, 0.78), "haze_color": Color(0.76, 0.78, 0.80), "fog": 0.0011}, "boss": "billy", "name": "Fog over London", "place": "London", "map": "london", "town": true, "ready": true, "type": "CITY FIGHT",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 6, "lives": 140, "time": 1800.0, "people_damage": 0.6, "skill": 0.52,
		"statue_hp": 5600.0, "reward": 420, "evo_rate": 1.1,
		"squad": {"goat_grunt": 5, "goat_gunner": 3, "goat_bazooka": 2, "goat_bleater": 2},
		"mix": {"soldier": 10, "light_tank": 2, "apc": 2, "jeep": 1, "attack_heli": 1},
		"our_mix": {"mbt": 3, "ifv": 3, "apc": 2, "attack_heli": 2, "soldier": 6},
		"desc": "Terraced streets and towers in the fog. The goats have a statue where the old square used to be.",
		"brief": "CITY FIGHT: the goats hold every street of the old city. Bleaters blow their horns from the rooftops to send the Grunts charging: knock the buildings down on them with tank shells. Fight your way to the statue in the central square."},
	{"id": "highlands", "sky": {"sun_elev": 17.0, "sun_az": 120.0, "sun_color": Color(1.0, 0.88, 0.74), "sun_energy": 1.9, "fog": 0.0008, "overcast": 0.3}, "name": "Highland Ambush", "place": "the Scottish Highlands", "map": "highlands", "ready": true, "type": "MOUNTAIN ASSAULT",
		"sectors": [4, 3, 1], "hostages": 6, "lives": 140, "time": 1800.0, "people_damage": 0.6, "skill": 0.55,
		"statue_hp": 5600.0, "reward": 440, "evo_rate": 1.15,
		"squad": {"goat_grunt": 6, "goat_gunner": 3, "goat_bazooka": 2, "goat_bleater": 1},
		"mix": {"soldier": 11, "light_tank": 2, "spaag": 1, "jeep": 2},
		"our_mix": {"scout_heli": 2, "attack_heli": 2, "ifv": 3, "light_tank": 2, "soldier": 5},
		"desc": "Steep glens and misty peaks. Goats are born climbers: they hold the high ground.",
		"brief": "MOUNTAIN ASSAULT: goats climb anything, so they hold the ridges above you. Helicopters can reach the high statues; light tanks and armoured cars climb the passes. Keep moving and watch the skyline for Bazooka Billies."},
	{"id": "amazon", "name": "Jungle Patrol", "place": "the Amazon", "map": "swamp", "ready": true, "type": "JUNGLE PATROL",
		"sectors": [4, 2, 1], "hostages": 6, "lives": 150, "time": 1800.0, "people_damage": 0.62, "skill": 0.55,
		"statue_hp": 5800.0, "reward": 460, "evo_rate": 1.15,
		"squad": {"goat_grunt": 5, "goat_gunner": 4, "goat_bazooka": 2, "goat_bleater": 1},
		"mix": {"soldier": 12, "apc": 2, "jeep": 1, "scout_heli": 1},
		"our_mix": {"ifv": 3, "apc": 3, "scout_heli": 2, "attack_heli": 1, "soldier": 6},
		"desc": "Thick jungle, deep mud and wide rivers. The goats ambush from the trees.",
		"brief": "JUNGLE PATROL: the jungle is thick and the rivers are wide. The infantry fighting vehicle and the 8x8 armoured car can SWIM, so use them to cross. Goat Gunners hide in the trees: listen for the bleating and watch the GO HERE marker."},
	{"id": "cairo", "sky": {"sun_elev": 11.0, "sun_az": 262.0, "sun_color": Color(1.0, 0.66, 0.38), "sun_energy": 2.4, "zenith": Color(0.26, 0.36, 0.66), "horizon": Color(0.98, 0.66, 0.42), "haze_color": Color(0.96, 0.70, 0.48)}, "name": "Shadow of the Pyramids", "place": "Cairo", "map": "cairo", "town": true, "ready": true, "type": "THE TRAITORS",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 7, "lives": 150, "time": 1800.0, "people_damage": 0.64, "skill": 0.6,
		"statue_hp": 6000.0, "reward": 500, "evo_rate": 1.2, "pyramids": true, "enemy_name": "HORDE & BROTHERHOOD",
		"squad": {"goat_grunt": 3, "goat_gunner": 2, "goat_bazooka": 2, "goat_bleater": 1, "assault": 3, "heavy": 2, "scout": 1},
		"mix": {"soldier": 10, "light_tank": 2, "mbt": 1, "jeep": 2, "spaag": 1},
		"our_mix": {"mbt": 3, "ifv": 2, "apc": 2, "attack_heli": 2, "attack_jet": 1, "soldier": 5},
		"desc": "The goats have friends: the Horned Brotherhood, people who joined the Horde. They guard the goats' statues by the pyramids.",
		"brief": "THE TRAITORS: some people have joined the goats! The Horned Brotherhood worships the goat statues and fights beside the Horde in the old city by the pyramids. They wear the goats' rusty paint and red stripes: if it shoots at you, it's an enemy."},
	{"id": "arctic", "sky": {"snowfall": true, "sun_elev": 9.0, "sun_az": 180.0, "sun_color": Color(1.0, 0.84, 0.74), "sun_energy": 2.0, "horizon": Color(0.94, 0.80, 0.78), "overcast": 0.15}, "name": "Arctic Station", "place": "the Arctic", "map": "steppe", "ready": true, "type": "TANK BATTLE ON ICE",
		"sectors": [4, 2, 0], "hostages": 7, "lives": 150, "time": 1800.0, "people_damage": 0.66, "skill": 0.62,
		"statue_hp": 6200.0, "reward": 520, "evo_rate": 1.2,
		"squad": {"goat_grunt": 3, "goat_gunner": 2, "goat_bazooka": 3, "goat_bleater": 1},
		"mix": {"soldier": 6, "mbt": 3, "light_tank": 2, "ifv": 2, "spaag": 1, "jeep": 1},
		"our_mix": {"mbt": 5, "light_tank": 2, "ifv": 3, "spaag": 1, "soldier": 3},
		"desc": "Snowfields and a frozen lake at the top of the world. Goats with shaggy winter coats, in stolen main battle tanks.",
		"brief": "TANK BATTLE ON ICE: the goats have stolen main battle tanks. Their front armour is thick, so flank them across the snow and hit their sides and backs. The ice is slippery: brake early."},
	{"id": "moscow", "sky": {"snowfall": true, "sun_elev": 8.0, "sun_az": 240.0, "sun_color": Color(0.96, 0.78, 0.70), "sun_energy": 1.7, "zenith": Color(0.20, 0.28, 0.52), "horizon": Color(0.80, 0.70, 0.74), "overcast": 0.5, "fog": 0.0009}, "boss": "general", "name": "Winter Siege", "place": "Moscow", "map": "moscow", "town": true, "ready": true, "type": "CITY FIGHT IN THE SNOW",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 7, "lives": 160, "time": 1800.0, "people_damage": 0.68, "skill": 0.65,
		"statue_hp": 6400.0, "reward": 540, "evo_rate": 1.25,
		"squad": {"goat_grunt": 4, "goat_gunner": 3, "goat_bazooka": 3, "goat_bleater": 2},
		"mix": {"soldier": 10, "mbt": 2, "light_tank": 1, "apc": 2, "spaag": 1},
		"our_mix": {"mbt": 3, "ifv": 3, "apc": 2, "attack_heli": 2, "soldier": 6},
		"desc": "A snowbound city of wide squares. The goats have dug in for the winter, with tanks in the streets.",
		"brief": "CITY FIGHT IN THE SNOW: tanks in the streets and goats in every window. Clear the streets with tank shells, keep the infantry close behind the armour, and push to the statue in the great square."},
	{"id": "tokyo", "sky": {"sun_elev": 13.0, "sun_az": 92.0, "sun_color": Color(1.0, 0.80, 0.66), "sun_energy": 2.2, "horizon": Color(0.98, 0.78, 0.70), "haze_color": Color(0.94, 0.80, 0.76)}, "boss": "billy", "name": "Bay Landing", "place": "Tokyo Bay", "map": "tokyo", "town": true, "ready": true, "type": "COASTAL ASSAULT",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 7, "lives": 160, "time": 1800.0, "people_damage": 0.7, "skill": 0.68,
		"statue_hp": 6600.0, "reward": 560, "evo_rate": 1.3,
		"squad": {"goat_grunt": 4, "goat_gunner": 3, "goat_bazooka": 2, "goat_bleater": 2},
		"mix": {"soldier": 10, "spaag": 2, "light_tank": 1, "apc": 1, "attack_heli": 2},
		"our_mix": {"attack_heli": 3, "fighter": 2, "attack_jet": 2, "ifv": 3, "apc": 2, "soldier": 4},
		"desc": "An island city by the sea. Goat-copters over the rooftops and anti-air on the beaches.",
		"brief": "COASTAL ASSAULT: the goats hold the island city and the beaches. Fighters clear their helicopters, attack helicopters and jets knock out the anti-air, and the swimming armoured cars come ashore. Then fight through the streets to the statue."},
	{"id": "vegas", "sky": {"sun_elev": 7.0, "sun_az": 275.0, "sun_color": Color(1.0, 0.62, 0.42), "sun_energy": 2.0, "zenith": Color(0.22, 0.20, 0.50), "horizon": Color(0.96, 0.56, 0.46), "haze_color": Color(0.86, 0.58, 0.56)}, "boss": "ace", "name": "Neon Showdown", "place": "Las Vegas", "map": "vegas", "town": true, "ready": true, "type": "CITY FIGHT + AIR WAR",
		"sectors": [4, 2, 1], "plaza_sector": 2, "hostages": 8, "lives": 170, "time": 1800.0, "people_damage": 0.72, "skill": 0.72,
		"statue_hp": 6800.0, "reward": 600, "evo_rate": 1.35,
		"squad": {"goat_grunt": 4, "goat_gunner": 3, "goat_bazooka": 3, "goat_bleater": 2},
		"mix": {"soldier": 9, "mbt": 1, "light_tank": 2, "fighter": 2, "attack_jet": 1, "spaag": 1},
		"our_mix": {"mbt": 3, "ifv": 2, "spaag": 2, "fighter": 2, "attack_heli": 2, "soldier": 5},
		"desc": "The desert strip. The goats fly stolen jets now, and their statue stands where the big casinos were.",
		"brief": "CITY FIGHT + AIR WAR: the goats have learned to fly our jets. Bring anti-air tanks and fighters to keep the sky clear, then fight through the strip to the statue in the middle of town."},
	{"id": "crater", "sky": {"sun_elev": 15.0, "sun_az": 230.0, "sun_color": Color(0.92, 0.96, 0.80), "sun_energy": 2.0, "zenith": Color(0.14, 0.26, 0.40), "horizon": Color(0.62, 0.84, 0.66), "haze_color": Color(0.62, 0.80, 0.66), "overcast": 0.3}, "name": "The Comet Crater", "place": "the Comet Crater", "map": "plateau", "ready": true, "type": "FINAL BATTLE",
		"sectors": [4, 3, 2, 1], "hostages": 8, "lives": 200, "time": 2100.0, "people_damage": 0.75, "skill": 0.8,
		"statue_hp": 7000.0, "reward": 1000, "evo_rate": 1.5, "comet": true, "final": true,
		"squad": {"goat_grunt": 4, "goat_gunner": 3, "goat_bazooka": 3, "goat_bleater": 2},
		"mix": {"soldier": 8, "mbt": 2, "light_tank": 1, "ifv": 1, "spaag": 1, "attack_heli": 1, "fighter": 1, "attack_jet": 1},
		"our_mix": {"mbt": 3, "ifv": 2, "spaag": 1, "attack_heli": 2, "fighter": 1, "attack_jet": 1, "soldier": 5},
		"desc": "Where it all began: the mountain farm where the comet fell. Its glow made the goats evolve. End it here.",
		"brief": "FINAL BATTLE: the comet still glows in its crater by the goats' HQ, and the whole Horned Horde is here, fully evolved. Four sectors, then their HQ. Smash every statue, free every last hostage, and the goats' evolution ends for good."},
]


static func goat_level(i: int) -> Dictionary:
	return GOAT_LEVELS[clampi(i, 0, GOAT_LEVELS.size() - 1)]


# ---------------------------------------------------------------- maps
## Quick battles and Wi-Fi battles pick one of these. Campaign battles use the faction's biome and seed.
const MAPS := [
	{"id": "valley", "name": "Green Valley", "biome": "temperate", "seed": 7, "shape": {"lake": true}, "desc": "Farmland, a muddy river, a lake and gentle wooded hills."},
	{"id": "dunes", "name": "Scorpion Dunes", "biome": "desert", "seed": 21, "shape": {"mesas": 6}, "desc": "Open sand, rock mesas and a dry riverbed."},
	{"id": "swamp", "name": "Viper Swamp", "biome": "jungle", "seed": 33, "desc": "Thick jungle, deep mud and wide rivers."},
	{"id": "steppe", "name": "Frozen Steppe", "biome": "snow", "seed": 45, "shape": {"lake": true, "hills": 16.0}, "desc": "Snowfields, a frozen lake and pine forests."},
	{"id": "pass", "name": "Hawk Pass", "biome": "mountains", "seed": 58, "desc": "Steep mountains around a high valley."},
	{"id": "atoll", "name": "Black Island", "biome": "island", "seed": 66, "desc": "An island fortress with beaches all around."},
	{"id": "highlands", "name": "Misty Highlands", "biome": "temperate", "seed": 61, "shape": {"hills": 44.0, "ridge": 18.0, "mount": 150.0, "river": false, "lake": true},
		"desc": "Rolling green hills, rocky tops and a loch."},
	{"id": "farm", "name": "Comet Farm", "biome": "temperate", "seed": 19, "goat_only": true, "shape": {"hills": 9.0, "river": false},
		"desc": "Flat fields, barns and hedges: the farm where the comet fell."},
	{"id": "plateau", "name": "Comet Plateau", "biome": "mountains", "seed": 73, "shape": {"hills": 24.0, "ridge": 18.0, "mount": 320.0},
		"desc": "A high rocky plain ringed by mountains, where the comet came down."},
]
## City Assault towns (town.gd lays them out on these biomes).
const TOWNS := [
	{"id": "dunetown", "name": "Dune Town", "biome": "desert", "seed": 81, "town": true, "desc": "A sun-baked desert town of flat roofs and narrow streets. Camels and donkeys wander about."},
	{"id": "valleytown", "name": "Valley Town", "biome": "temperate", "seed": 82, "town": true, "desc": "A brick-and-plaster town in green hills, with goats, chickens and cows."},
	{"id": "london", "name": "London", "biome": "temperate", "seed": 92, "town": true, "city": true, "goat_only": true, "landmarks": ["clock_tower", "big_wheel", "dome"], "street_props": {"red_bus": 6, "phone_box": 8}, "desc": "Terraced streets and towers."},
	{"id": "cairo", "name": "Cairo", "biome": "desert", "seed": 93, "town": true, "city": true, "goat_only": true, "landmarks": ["goat_sphinx", "obelisk"], "desc": "The old city by the pyramids."},
	{"id": "moscow", "name": "Moscow", "biome": "snow", "seed": 94, "town": true, "city": true, "goat_only": true, "landmarks": ["onion_church", "bell_tower"], "desc": "A snowbound city of wide squares."},
	{"id": "tokyo", "name": "Tokyo Bay", "biome": "island", "seed": 95, "town": true, "city": true, "goat_only": true, "landmarks": ["lattice_tower", "pagoda", "torii"], "desc": "An island city by the sea."},
	{"id": "vegas", "name": "Las Vegas", "biome": "desert", "seed": 96, "town": true, "city": true, "goat_only": true, "landmarks": ["needle_tower", "casino", "big_wheel", "neon_sign"], "desc": "The desert strip."},
	{"id": "nyc", "name": "New York", "biome": "temperate", "seed": 91, "town": true, "city": true, "goat_only": true, "landmarks": ["torch_statue", "spire_tower"], "desc": "Downtown: towers, avenues and a plaza where the goats built their statue."},
]
const ASSAULT_LIVES := 120       # City Assault: Blue's lives; Red's defenders don't come back


static func town_by_id(id: String) -> Dictionary:
	for m in TOWNS:
		if m["id"] == id:
			return m
	return TOWNS[0]


const MAP_SIZE := 2048.0         # the terrain is MAP_SIZE metres across; the battle area is the middle BATTLE_SIZE
const BATTLE_SIZE := 1400.0
const TICKETS := 300             # each team's lives; flags drain the team holding fewer
const FORCE_TICKETS := 100       # Force on Force: no flags, every loss costs one ticket
## How much of the damage people (not bots) take: easy / normal / hard, and per campaign faction (gentler early on).
const PEOPLE_DAMAGE := {"easy": 0.5, "normal": 0.7, "hard": 0.95}
## Goat War's easy / normal / hard: damage people take (x the level's), the goats' skill (+), how fast they evolve,
## our lives, and the bosses' health (the Ram King and the Grand Billy).
## Boss goats that drive something (2.1.0; a level's "boss": the Ram King is a monster, these are vehicles made huge
## and tough: goat_war._spawn_boss / _boss_dress). hp is before the difficulty's boss factor.
const GOAT_BOSSES := {
	"general": {"name": "The Goat General", "title": "and his GIANT TANK", "veh": "mbt", "hp": 15000.0, "scale": 1.75, "dmg": 1.5, "skill": 0.8,
		"weak_name": "its back and its roof", "how": "Get behind his giant tank or hit it from above. Missiles, bombs and tank shells in the back"},
	"ace": {"name": "The Goat Ace", "title": "the Horde's best pilot", "veh": "fighter", "hp": 6000.0, "scale": 1.5, "dmg": 1.3, "skill": 0.9,
		"weak_name": "him with missiles and anti-air guns", "how": "Anti-air vehicles, fighter missiles and helicopter guns bring him down. Your whole team is shooting too"},
}
const GOAT_DIFF := {
	"easy": {"dmg": 0.6, "skill": -0.15, "evo": 0.6, "lives": 1.5, "boss": 0.6, "reserve": 0.6},
	"normal": {"dmg": 1.0, "skill": 0.0, "evo": 1.0, "lives": 1.0, "boss": 1.0, "reserve": 1.0},
	"hard": {"dmg": 1.4, "skill": 0.12, "evo": 1.4, "lives": 0.75, "boss": 1.3, "reserve": 1.4},
	# AFTER THE WAR (2.1.0; offered once the world is saved): every level again with the Horde fully evolved from the start
	"war": {"dmg": 1.6, "skill": 0.2, "evo": 2.0, "lives": 0.7, "boss": 1.6, "reserve": 1.7, "evolved": true},
}
const CAMPAIGN_PEOPLE_DAMAGE := [0.5, 0.55, 0.6, 0.65, 0.72, 0.8]
const FLAG_RADIUS := 22.0
const RESPAWN_TIME := 6.0


# ---------------------------------------------------------------- helpers
## Road wheels for tracked vehicles: one per z position on each side, at half-width x.
static func _tracks(x: float, r: float, zs: Array) -> Array:
	var out := []
	for z in zs:
		out.append(Vector3(-x, r, z))
		out.append(Vector3(x, r, z))
	return out


## Wheels for wheeled vehicles: one axle per z position.
static func _wheels(x: float, r: float, zs: Array) -> Array:
	return _tracks(x, r, zs)


static func vehicle(id: String) -> Dictionary:
	return VEHICLES.get(id, VEHICLES["mbt"])


static func weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, WEAPONS["rifle"])


## A weapon's damage to monsters, goat statues, barns and buildings: "hard_dmg" where a weapon has one (anti-tank
## rounds hit vehicles much harder than they used to, 2.0.3, but those targets keep their old balance), else "dmg".
static func hard_dmg(w: Dictionary) -> float:
	return float(w.get("hard_dmg", w.get("dmg", 30.0)))


static func faction(i: int) -> Dictionary:
	return FACTIONS[clampi(i, 0, FACTIONS.size() - 1)]


static func map_by_id(id: String) -> Dictionary:
	for m in MAPS:
		if m["id"] == id:
			return m
	return MAPS[0]
