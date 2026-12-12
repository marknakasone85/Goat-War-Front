# Jacob's War Front - project guide

A 3D vehicle battle game for Jacob and his friends (started 2026-12-12). Red against Blue, 16 seats a team:
people pick their team, a soldier class and almost any military vehicle; bots fill every empty seat. Five
flags (A-E) on a free-roam 2 km map; holding more drains the other team's tickets. Campaign = a tournament
against six factions. Home-network (Wi-Fi/LAN) multiplayer. Original game in the genre: never copy another
game's names, maps, HUD, vehicles' real brand names or national insignia.

**Godot 4.7.2** (Forward+, Jolt physics, GDScript). `godot` is installed with Homebrew. Everything (models,
textures, sounds) is made in code: no downloads, no asset packs. Its own folder; the zombie games and
Cryptid Forest live next to it and are never changed from here (Cryptid Forest's `autoload/net.gd` was the
model for the Wi-Fi code).

## What the owner asked for (2026-12-12)
- "A war game where you put a tank on a plane (pick a tank or a plane) and fight other people with it", "rich
  with vehicles, almost every other military vehicle, selectable and playable with different weapon systems",
  "free roaming maps, upgrades, different characters": full body armour but slower vs weaker armour but faster.
- 3D. Two teams, red and blue; you choose your team when you spawn, **but you can't join a team that has more
  people than the other** (`battle.gd can_join`). Bots play for both teams; multiplayer on the home network.
- "Tournament-style war game": the campaign is won by beating all the factions (`GD.FACTIONS`).
- **Realistic graphics and effects**: "mud and water with tire tracks and smoke and realistic ballistics of
  missiles and bullets hitting things".
- Technical choices (the owner picked them): Godot app (computers only: Mac, Windows, Linux; no phones),
  models built in code, **16 vs 16**, kept **on this Mac only** for now (local git, no GitHub, no Artifact):
  ask before making anything public.
- "Use subagents to look into different aspects and help build and verify. Can use lower models."

## Layout
- `scripts/data/game_data.gd` (`GD`): every number: soldier classes, weapons (speed, drop, drag, damage,
  penetration in mm, blast), vehicles (size, armour per face, wheels, turret, speeds, weapons per slot),
  upgrades, rewards, factions, maps. Start here for balance.
- `scripts/battle/`: `battle.gd` (the match: teams, bots, flags, tickets, damage, kills, Wi-Fi), `vehicle.gd`
  (ground / heli / jet physics, turret aiming, damage, wrecks), `soldier.gd`, `ballistics.gd` (every round in
  flight), `arms.gd` (magazines, reloads, muzzles), `bot.gd` (AI), `cam.gd` (camera + aim point), `hud.gd`
  (HUD, deploy screen, pause, end), `terrain.gd` (map generator), and the art made by code: `models*.gd`
  (vehicles, soldiers), `look.gd` (sky, terrain and water materials), `props*.gd` (trees, rocks, buildings,
  flags), `effects*.gd` (explosions, smoke, tracks, sprays), `fx_stub.gd` (no-op stand-in).
- `autoload/`: `Settings` (controls, options, test flags), `Profile` (name, coins, garage, campaign),
  `Sfx` (all sounds, synthesised), `Net` (host / join / discovery / lobby).
- `scripts/menu/menu.gd`: main menu (campaign ladder, quick battle, Wi-Fi lobby, garage, settings).
- No `class_name` anywhere: scripts reach each other with `preload` (exported builds and fresh checkouts can
  miss class names). Two top-level functions with the same name in one script = a parse error; keep helper
  files' names distinct.

## Conventions
- Everything faces **-Z**, +Y up, +X right. Metres, kilograms, seconds. Vehicle origins are on the ground
  under their middle. Physics layers: 1 world (ground, rocks, buildings), 2 vehicles, 3 soldiers (bit 4),
  4 trees (bit 8).
- A unit (vehicle or soldier) has: `uid, team, kind, cls, data, air, is_vehicle, hp, max_hp, alive, remote,
  owner_peer (0 = bot), pname, bot, ctl, weapons, slot, upg, model`, and `take_damage()`, `wreck()`,
  `pack()/unpack()` (Wi-Fi), `aim_point()`, `gun_point()`, `spread_mul()`, `armor_mul()`, `nudge()`.
- Controls (`ctl`) are the same for people and bots: `move` (Vector2: x right, y forward), `up`, `aim`
  (world point), `fire`, `slot`, `sprint`, `jump`, `flares`. Bots only fill in `ctl`, so they use the same
  physics and guns.
- Model node names the code relies on: `Turret` (yaw), `Turret/Gun` (pitch, + = up), `Muzzle1*`/`Muzzle2*`/
  `Muzzle3*` (one per weapon slot, -Z = firing direction), `Wheel0..N` (same order as the data's `wheels`),
  `Rotor`, `TailRotor`, `Afterburner`, `CamTarget`, `Exhaust*`, `EngineFire`.
- Armour: `armor` = [front, side, rear, top] mm (`turret_armor` too). A round goes through when
  `pen >= armour / cos(angle)`; armour-piercing rounds and bullets bounce off below ~70 degrees; big rounds
  through a tank have a 7% chance to set off its ammunition (turret flies off). Splash damage is cut by side
  armour. No friendly fire.
- Ballistics are real: rounds keep their muzzle speed, fall with gravity, slow with drag; turrets lift their
  guns for the range (`vehicle.gd ballistic_dir`), so the HUD shows two marks: where you aim, and where the
  barrel points right now (green when they meet).

## Wi-Fi
- Host-authoritative: the host runs physics, bots and damage. Friends send `ctl` 30 times a second
  (`_rpc_ctl`) and get binary snapshots 20 times a second (`_rpc_snap`: chunks of up to 20 units so a packet
  fits one network frame; `vehicle.gd/soldier.gd pack()/unpack()` must stay byte-for-byte in step), names and
  scores once a second (`_rpc_roster`), and shots / kills / flags as events. A friend's copies are frozen
  bodies moved by interpolation (100 ms behind).
- The host only sends to friends whose battle has loaded (`players[pid].ready`, set by `_rpc_hello`).
- Everything a friend sends is checked (types, finite numbers, clamps, known ids, the team rule, air limits);
  everything the host sends is checked by friends (sizes, finite numbers, known kinds). Keep it that way for
  any new message.
- Ports: game 24680 (ENet), discovery 24681 (UDP broadcast, "here's a game" once a second). Tests use
  `--port=24690`. Up to 16 people.

## Testing
- Flags after `--`: `--solo` (quick battle now), `--map=valley|dunes|swamp|steppe|pass|atoll`,
  `--campaign=N`, `--autodeploy --team=0|1 --vehicle=mbt|... --class=assault|...`, `--difficulty=`,
  `--host --autostart=S`, `--join=IP`, `--port=N`, `--name=X`, `--profile=X` (separate save: use it for
  every test so the real profile isn't touched), `--probe` (a status line every 4 s), `--probe-detail=1|mbt|...`
  (every unit), `--exit-after=S`, `--end-after=S`, `--screenshot=path.png --shot-delay=S --quit-after-shot`,
  `--page=campaign|quick|wifi|garage|settings` (menu screenshots), `--rich`, `--quality=0..2`,
  `--no-fx` / `--no-models` (stand-ins, to test the game while art files are being changed).
- Fast headless battles: `godot --headless --fixed-fps 60 --path . -- --solo --profile=test --probe --exit-after=240`
  (4 game minutes in ~45 s). A 2-player Wi-Fi test on one Mac: a `--host --port=24690` copy in the background
  and a `--join=127.0.0.1 --port=24690` copy.
- Screenshots need a window (not `--headless`); each art helper has its own showcase scene in `scenes/dev/`.
- `tools/build_mac.sh` builds the double-clickable Mac app (export templates for 4.7.2 are installed).

## Backups
- Local git only (the owner chose "this Mac only" for now). Commit after each finished, tested change.
  Commits use the GitHub noreply address set in this repo's git config; end commit messages with the
  Co-Authored-By line from the system reminder. Before anything goes public: scan for private details
  (home Wi-Fi addresses, network names, the home location, emails, keys) and ask the owner.
- License: MIT (`LICENSE`, Mark A. Nakasone), like the family's other games.
