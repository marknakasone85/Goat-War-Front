# Goat War Front (Jacob's War Front, part 2) - project guide

**Read this part first.** Started 2026-12-14 as a copy of Jacob's War Front v0.10.2 (history kept; the old repo is
the remote `war-front-1`, pushes to it are disabled on purpose; its main is the local branch `war-front-1`). Branch `main` is Goat War Front; the public repo is https://github.com/marknakasone85/Goat-War-Front. Godot **4.8** here (the
project says so too). Everything below the line is part 1's guide and still applies.

- **The story and plan:** `GOAT_DESIGN.md` (the owner's requests: evil goats that evolved and took over the world,
  statues they worship, hostages, sector by sector, mission types per level, cities, cartoon-evil but kid-friendly,
  a melee finale against the Grand Billy, phones later). Keep it up to date as the plan changes.
- **The human side stays as it is** (the owner: "the whole human side is pretty good").
- **GAMEPLAY COMES BEFORE GRAPHICS** (the owner's rule, from `IMPROVEMENT_PLAN.md`, 2026-12-25): **graphics settings must
  never change what a player can see, hit or identify.**
  - Don't touch hitboxes, ballistics, bot vision, spotting or Wi-Fi sync for the sake of graphics.
  - Players zoom in and shoot across the map (the 120 mm reaches 2,500 m, enemies in plain sight are marked out to
    1,600 m). Base every detail level and cutoff on apparent size (distance divided by the real zoom), never on distance
    alone. The sight divides the field of view, so x3 / x6 / x10 are really about 3.4 / 6.9 / 11.4 at 70 degrees.
  - No extra haze inside the battle area; only scenery beyond it may get more.
  - Fog, grass, smoke and snow must not hide an enemy on one setting but not on another.
- Goat soldiers: classes `goat_grunt`, `goat_gunner`, `goat_bazooka`, `goat_bleater` (`GD.GOAT_CLASSES`, squads in
  `GD.GOAT_SQUAD` or a level's `squad`), drawn on the people's skeleton (`models_soldier.gd goat_*`), only the
  goats' team (`battle.goats_team`) uses them; Wi-Fi class codes come from `GD.NET_CLASSES` (only ever append).
  `soldier.gd`: bleats / battle cries (`_goat_voice`, cosmetic, every computer), hurt and death bleats, Grunt
  headbutts (`_headbutt`, host). `bot.gd`: goat tactics (charge, Gunners hold, Bleater horn -> `goat_war.horn`,
  hurt goats fall back to `goat_war.guard_pos()`); goats with a `post` (pen guards) hold it.
- The campaign: `GD.GOAT_LEVELS` (`ready` false = COMING SOON), cfg mode "goat" + "level", `--goat-level=N`.
  `scripts/battle/goat_war.gd` (`battle.goat_war`): sectors on the map's flag spots (statue, pen, goat flag), the HQ
  by the goats' base, evolution (`damage_mul`), freeing, liberating (the sector's flag becomes ours: soldiers can
  deploy there), goat spawns behind the sector they guard, pen guards (`post_guards`, in `battle.garrison`), the
  cartoon bonking, Wi-Fi state (`state()/apply_state()`, `battle._rpc_goat`). Art: `goat_props.gd` (statue,
  rubble, pen, people, flags). HUD: `hud.gd` `_draw_goat_top / _goat_mission / _draw_goat_markers / _draw_pen_bar /
  _how_to_goat`. Radio `on_goat()`. Profile `goat_stage()/beat_goat()`. Menu page "goats"; the live 3D picture
  behind the menu is `scripts/menu/menu_scene.gd` (`--no-menu-scene` skips it).
- Ammo: `scripts/battle/resupply.gd` (`battle.resupply`, every mode): ammo carriers (apc, ifv), airdrops (G, action
  "airdrop"; `_rpc_airdrop`, event "drop", `_rpc_drop_cool`), `nearest_refill()` for the HUD's green AMMO marker
  and bots. `Arms.ammo_mul` (1.5 in Goat War) and `Arms.full(s)` (a weapon's full reserve: use it, not w.ammo).
- Sounds: goat_bleat / goat_baah / goat_hurt / goat_death / goat_horn / headbutt in `scripts/audio/sounds_monster.gd`;
  `scripts/dev/goat_sounds.gd` writes them as WAVs (`godot --headless --path . -s res://scripts/dev/goat_sounds.gd
  -- --out=<dir>`). Battle event "sfx" [name, pos] plays one of a short list on friends' computers.
- Tests: `--goat-level=1 --profile=test --probe` (a GOAT line: sectors, evolution, freed; HEADBUTT / HORN / DROP lines),
  `--near-monster` parks you by the current statue (`--park-pen`: its pen), `--drop-test`, the
  `scenes/dev/goat_showcase.tscn` scene (statues, pen, squad). Bots alone liberate level 1 in roughly 7-12 minutes.
- 13 levels since 2026-12-14 evening (GD.GOAT_LEVELS; README has the table): cities on goat_only town maps
  (london, cairo, moscow on snow, tokyo on island, vegas, nyc), Cairo has `pyramids` and human classes in the squad
  (the Horned Brotherhood, `enemy_name`), the Comet Crater is `final` (+ `comet`; winning it sets Profile
  `world_saved`). Per level: `evo_rate`. Radio: GOAT_INSULTS, traitor lines, real English (system TTS).
  Real goat recordings in sounds/goats/ (public domain; tools/make_goat_sounds.sh). The Ram King (monster "billy") is the city boss
  (`boss` in a level), the Grand Billy melee finale + counterattack + airstrike + `scenes/ending.tscn` are built (see
  GOAT_DESIGN.md "The ending"); Settings.blood (default on: red hits, a bloodied Grand Billy); goat bots have goat
  names (`battle.GOAT_NAMES`, `bot_name`). macOS has no `timeout` command: use `--exit-after`; Freesound has more CC0 goat clips (needs the owner's login to download).
- Levels ready (2026-12-14): 0 Operation Pitchfork (valley, combined arms), 1 Dune Stampede (dunes, TANK BATTLE),
  2 Hawk Pass Airstrike (pass, AIR ASSAULT), 3 Downtown Goat York (town map "nyc", CITY FIGHT: `town: true` levels
  use `GD.TOWNS`, `Town.plan(..., city)` builds a downtown, the goats garrison the buildings via `_spawn_garrison`
  with goat classes, `plaza_sector` puts that sector's statue in the plaza). Each level: `type`, `brief`, `mix`,
  `our_mix`. Bots-alone times: level 0 wins in ~7 min; the others are slower because pen guards hold out (a real
  player clears them). Ideas still open: heliborne raid phases, the other cities, bosses, the Grand Billy melee
  finale, phones.
- Goat vehicles: camo "goat" + `goat_props.vehicle_decor` (horns, flag), added in `vehicle.setup` for the goats' team.
- Victory: `goat_war.celebrate()` fireworks, the end screen waits 6 s (`--win-test` forces a win).
- Vehicles: the stuck helper (vehicle.gd `_ground`, stuck_t) rights tilted vehicles and lifts wedged ones; the
  desert wadi is shallow. Test with `--drive-test --place=dune|river` for every ground vehicle.
- Home-network security (reviewed 2026-12-14): coins per battle capped (`COINS_CAP`), sizes checked before use in
  `_register`, `_rpc_hello`, `_rpc_deploy`, `_rpc_roster`; discovery reads <= 32 packets a frame and lists <= 16
  games. Rate limits: done in 2.1.3. Joining needs no code (the owner's call, 2.1.3).
- 2.1.5 (the owner, two Macs on 2.1.4: "you can join the person's one easily, but that still didn't connect... all the
  screen on the other computer says it's fine"): the green "JOIN X's GAME!" button on the start screen only OPENED
  the Wi-Fi page (the real JOIN button was there). Found with `nettop -p <pid> -L 2 -x -n` on the hosting Mac: the
  answer port had the friend's questions, the game port not one packet from it. Now the green button joins
  (`menu._join_the_one_game`; two or more games: it opens the page), the lobby says YOU'RE IN!, `--find-test` presses
  that button, and Net's events (hosting, joining, found, registered, failed) are always in the log
  (~/Library/Application Support/Godot/app_userdata/Goat War Front/logs). LESSON: a button that names an action must
  do it; test the path a kid clicks, not the function behind it.
- 2.1.6 (the owner, M3 hosting and M5 joining: "you can definitely see the session on the other Mac, but the client
  can't get into the hosted session"): not solved by 2.1.5. Suspect, NOT confirmed: macOS's Local Network switch is
  off for the game on the joining Mac (it still HEARS broadcasts but can't SEND to the host; the app is ad-hoc signed,
  so a new version can leave an old answer behind). The hosting Mac was allowed and got no packet on the game port.
  JOINING RETRIES: a fresh ENet connection every 4 s for 24 s (`Net._try_again`; one connection's tries are 0, 0.5, 1.5,
  3.5, 7.5, 15.5 s apart, useless when the host is stuck loading for longer). check_build "late" kept failing for that reason alone: 17 copies
  at once overloaded the Mac (load 75, 20 s to load a battle); it now runs three cases at a time. Look at `sysctl
  vm.loadavg` before believing a failed Wi-Fi test, and don't run heavy tests while the family hosts on this Mac. Both sides log
  it: "somebody is connecting", "no answer yet, trying again (try N)", "connection failed after N tries".
  (Careful with `nettop` counts on a live game: test copies on `--port` used to ask it questions too; fixed.)
  The game now tells: a host answers "?u" questions (sent straight to it) with "u": true; a game heard for 6 s without
  one shows `Net.CANT_REACH` under its JOIN button and a "NET can hear..." log line. Tests: `--wifi-page`,
  `--press-join` (the page's own JOIN button), `--no-ask` (a computer that hears but can't ask). Is this Mac allowed?
  /Library/Preferences/com.apple.networkextension.plist: MulticastPreferenceSet true + DenyMulticast false = allowed.
- 2.1.6 also: YOUR KILLS (the owner: "when you get a kill, maybe a text could pop up like you killed a heavy tank...
  and having your personal player kill count for each session"): `hud.my_kill(u, how)` pops up YOU DESTROYED / YOU GOT /
  YOU BEAT <what> under the crosshair, over smoke and in the sight (`_draw_my_kills`, x2 for the same again); the count
  is in the bottom panel and on the end screen (`hud.battle_kills`, `Net.session_kills` = since the game was opened).
  Friends: no new message, the host's `_rpc_coins` with kills 1 is followed by `_rpc_kill` (`battle._my_kill_next`);
  a new @rpc function would change the checksum and stop older versions joining. Test `--kill-test` (MYKILL lines).
- 2.1.6 also: Goat War deploy screens always said HOW TO WIN (FORCE ON FORCE) (the HUD is built before `goat_war`);
  `hud.refresh_how_to_win()` sets `_how_to_goat_short()`. The long `_how_to_goat()` pushes DEPLOY off the screen.
  The two Macs DID connect in the end (2.1.4 host, 21 December, over the home Wi-Fi, Tailscale off on the host) after
  the game was closed and opened again on the host and the owner had been told to toggle Local Network on the joining Mac: which step did
  it is not known. If it happens again: quit and reopen the game on both first.
- 2.1.7 (from `IMPROVEMENT_PLAN.md`; the owner: "go ahead with some changes for a slight update"). Same gameplay:
  - THE GAMEPLAY RULE is measured now: `scenes/dev/fair_test.tscn` prints how much of a striped board gets through fog and
    smoke on Low / High / Ultra (the three columns must match; run it after any change to fog, smoke or particles).
    Volumetric fog is gone (it hid up to 31 points more on Ultra than on Low); fewer puffs on lower settings are denser
    and a little bigger (`fx_puff.gdshader` dense / grow, from `effects._q`); the same snow and the same bushes everywhere.
  - Trees and bushes pick their detail by how far away they LOOK (`foliage_leaves.gdshader`, from the projection): through
    a sight they used to be flat cards, and bushes were gone from 170 m on Low.
  - FIRE HAD PALE OCTAGONS round it: engine fog paints its colour over the see-through part of premultiplied and additive
    cards. Any new glowing shader needs `fog_disabled` and the `haze` uniform (`effects._set_haze`).
    That band also made far tracers look wider; the glow itself widens with distance now (`fair_test --only=tracer`: 14
    pixels wide at 100, 600 and 1,200 m, as in 2.1.6).
  - SPEED on the M3 Air at 2560x1500 in a battle: Ultra about 25 fps (2.1.6 the same; 10-20 once the Mac is hot), High about 43 (2.1.6: 26-33), Low about 36-45. New Macs
    start on High (saved settings stay). High uses SMAA only. `--probe-perf` prints PERFMS (median, slowest 1%, GPU ms).
    `look_test --ab` switches each effect on and off within one run: a fanless Mac slows down as it warms up, so separate
    runs differ by 6 ms. Don't time anything while other Godot copies run.
  - HUD: the word ENEMY only over the nearest enemy (`_draw_iff`), enemies on foot beyond 80 m that overlap share a marker
    with a count. Settings: full screen (F11), a frame limit, a tip when the picture is slow (`_update_slow`). Test copies
    (any flag) ignore the saved full screen and limit; `--video-test` checks them.
  - FIRST LAUNCH AFTER AN INSTALL (fixed in 2.1.9, see there): macOS compiles the game's shaders
    for an app it hasn't seen, and the first battle took 67 s to appear on the M3, with the window frozen and the app at
    0% CPU. The next launches take about 10 s. It looks like a crash, and a host stuck in it can't answer a friend who joins.
    To repeat it: copy the app to a new folder and start a battle.
  - A window that is covered isn't drawn on a Mac: a test that waits for `frame_post_draw` must be `always_on_top`.
- 2.1.8 (the owner, after checking the vehicles: the gunship's 40 mm "has a hopper of 5-10 shells", the 105 "should explode
  more", the gunship "more stable when on the sites", jets "getting to 30 m would be cool. still keep the crashing off",
  "the suicide function to blow up is not clear... get close and press b, press b again. for the planes 'Auto pilot pull
  up' then press 'B' to over ride"). The Humvee keeps only its .50 (their call):
  - GUNSHIP: the view stays on the SPOT you look at while the plane circles (`cam._steady`, `_hold`; with and without the
    sight; the crosshair used to slide over the ground at 72 m/s), one height for the whole circle (`_orbit_gh`), the
    circle slides gently (`_orbit_v`), the view starts on the circle's middle, "THE GUNS CAN'T REACH THAT" (`_draw_reach`).
    40 mm: weapon key "burst" 4 (a click; `Arms.burst_on`), 8 in the hopper (pips under the crosshair), 1.6 s reload.
    105: 22 m blast, weapon key "boom" = the explosion's size when it isn't "fx".
  - JETS: a person's autopilot is `vehicle.jet_floor()` now: the lowest slope that rounds out `JET_FLOOR` 30 m over the
    ground AND houses, towers and landmarks (rays down onto layer 1); the camera asks the same function, so view and jet
    agree. (It levelled out at about 70 m before.) Bots unchanged. The bounce is still there.
  - B, B: `vehicle._boom_step`: people arm with B at ANY health (`armed`, 8 s, flag 64 in the snapshot, so a friend's
    screen shows what the host has), the second B is `battle.last_stand()`: everything in the inner half of the ring gets the
    full blast and the enemy vehicle right next to it always dies. In a jet B switches the autopilot off (ATTACK DIVE;
    `_dive_fuse`: what's in front of the nose, or an enemy within 9 m), B again switches it back on. One dive smashes a barn;
    a statue takes about three. Not the gunship. BOTS keep the old rule (40% health, 2 s). It's called LAST STAND / ATTACK DIVE on
    screen; it costs the vehicle and a life, which is the balance the owner wants (one for one doesn't win).
  - Tests: `--ditch-test=stand` (B once cancels by itself, then B B), `--ditch-test=attack [--miss=M] [--at=statue|barn]
    [--by-view]`, `--ditch-test=glide [--by-view]` (GLIDE RESULT: lowest height over anything), `--gunship-test=steady --sight`.
    `--by-view` steers with the camera as a person does: use it, the plain tests never run the camera's half.
- 2.1.9 (the owner picked "the frozen first battle", then, playing 2.1.8: "the sites take so long. those guns move a lot and
  should stay where you look... when you hit q the point of aim and point of impact are close... this happens a lot in the
  tanks and other vehicles"; "modern vehicles don't really do that"):
  - GETTING READY: the game opens `scenes/get_ready.tscn` (`scripts/menu/get_ready.gd`) and goes on to the menu. After an
    install it draws one tiny triangle of every kind of surface in `data/graphics.json`, with a bar. It's skipped when a stamp
    (user://graphics_ready.cfg: version, system, chip, graphics setting, where the app is) says it was done. Picking another
    graphics setting does it again for that one (leaving the Settings page).
    `tools/make_graphics_list.sh` makes the list by playing every level without a window (`--check` = what's missing): RUN IT
    AFTER ADDING A MATERIAL, A SHADER OR A LEVEL. What isn't in the list still works, but freezes the battle a moment.
  - WHY it froze: Godot compiles its shaders on a Mac with every variant (`GODOT_MTL_SHADER_LOAD_STRATEGY` = immediate), and
    macOS compiles only two at a time. The app's Info.plist sets it to "lazy" (LSEnvironment, export_presets.cfg: only what's
    used); that works when the app is opened from the Finder or with `open`, not when the program inside is run directly.
    macOS keeps the result per app id AND place: a new version over the old one in Applications keeps it, moving the app loses it.
    Godot's shader baker would help more but needs Xcode's Metal tools, which this Mac doesn't have.
    To see it as a new Mac does: copy the app to a new folder, give it another CFBundleIdentifier, `codesign -f -s -`, and start it
    with another HOME. (Don't run the project itself like that: macOS asks for access to Documents and the test hangs.)
  - The menu uses the battle's picture settings now (`Settings.apply_render_scale`), or its own would have to be compiled too.
  - GUNS (people only; bots keep the slow real turrets): stabilised, at least `GUN_FAST` 150 degrees a second round AND up (a tank's
    gun rose at 8: driving over bumps it was up to 27 degrees off the crosshair, a 60 degree swing took 1.5 s, now 0.35 s).
    `vehicle.shot_dir()` = the fire computer: with the barrel within `GUN_HELP` 10 degrees the round goes to the crosshair, from the
    muzzle itself; no extra spread on the move; the attack helicopter's nose gun allows for its own speed (it landed 8 m
    wide on the move). The gunner's sight of every turret holds its spot (`cam._steady`, before only the gunship's).
    The HUD ring is `vehicle.hit_point()`: where the round will LAND. It showed where the barrel points, and a barrel is
    lifted for the drop: with the gunship's 105 it hung far above the crosshair for ever, as if the gun never got there.
  - Measured on the M3 as a brand-new install (27 December, test copies): ready about 90 s after opening, the first battle 4 s later and
    smooth (it was frozen for 40 s); a new version over the old one: 2.4 s. Busy Mac: longer.
  - Test: `--aim-test --vehicle=X [--test-slot=N] --sight [--aim-trace]` (with --solo --autodeploy --no-bots; AIMTEST lines, turns the
    VIEW as a mouse does; `scripts/dev/aim_test.gd`).
- 2.2.0 (the owner, after 2.1.9: "the gameplay is good... a small cutscene in the beginning"; then "it's kind of hard to get the
  planes to go even if you slow down"; "the up down arrow should control climb or dive more, mouse look also kinda keep and
  left right arrow could be tighter turn pulling Gs. the gun ship turns the slowest, a10 ground attack is tighter, but the
  fighter is the more manuverable"):
  - THE OPENING: `scenes/intro.tscn`, `scripts/menu/intro.gd` (GOAT_DESIGN.md "The opening"). `menu._play_goats()` shows it before
    the first Goat War battle (`Intro.then` = the battle to start). To film it: `godot --fixed-fps 20 --path . res://scenes/intro.tscn
    -- --mute --shots=<dir> --shot-every=0.4 [--from=statue] [--only]`; `--intro` presses PLAY as a new player, `--watch-story` is a
    friend who presses the lobby's button, `--probe` prints how smooth every shot was. Unshaded StandardMaterials ignore `emission`:
    make the colour itself brighter than 1 to get a glow.
  - JETS (people only; bots keep `pitch_rate`): `vehicle.turn_rate(speed, hard)`, data key `turn` (degrees a second at cruise:
    fighter 95, attack jet 70). A slow jet turns QUICKER (x1.3; it was the slowest then, 90 degrees took 4.8 s, now 1.3 s), flat
    out x0.7, an arrow key held x1.25 (it costs speed). The arrow keys used to be W / S here too: in a jet up / down are now
    `nose_up` / `nose_down` (`cam._jet_help`, view and jet swing together, to 70 degrees down; the mouse stops at 46), left /
    right (and A / D) a hard banked turn, W / S alone the throttle (`battle._local_controls`).
    Looking right behind you, a jet took the shortest way round, which can be straight down: it flew into the ground (2-4 times in
    30 s of the weapon test, in 2.1.9 too). Now it goes round to the side, and never below the autopilot's floor.
    Test: `--ditch-test=turn --vehicle=fighter|attack_jet` (TURN lines, with the real arrow keys). Friends' jets turn as the
    HOST's version does; the arrow keys are the friend's own.
  - Both flags were brown: `MB.dirt` paints mud on whatever is near a mesh's own zero, and a banner hangs BELOW its zero. Set
    `b.dirt = 0.0` for anything that hangs or doesn't stand on the ground.
  - `ONLY=<name> tools/make_graphics_list.sh --add` plays just one entry and adds what's new.
  - Said by the owner about 2.1.9: tanks flicker a little through the sight on Low ("don't worry about that"). Not looked into.
- 2.2.1: CREDITS AND LICENCES (button on the Settings page, `menu._page_licences`, text from `scripts/menu/licences.gd`): Godot's licence and
  those of its parts must go with every copy of the game, and they didn't. The engine hands over its own text, so it can't go out of date.
  `LICENSE` is packed in (`include_filter`), and the Windows and Linux folders also get LICENSE.txt and GODOT_COPYRIGHT.txt (`tools/build_all.sh`).
  Adding a font, sound or model by somebody else? Credit it in `licences.gd ours()`.
  Also: the pens' HELP flag was written backwards for anybody walking up to the gate (`goat_props._fence_mesh`).
- 2.3.0 (the owner, after the videos: "show like the knife stabbing and the soldier actually headbutting the final goat... play that flash of the goats headbutting the
  kids... and then it's over. Maybe it's not like goat genocide... the goats basically just go back to the petting zoo"): see GOAT_DESIGN.md "The ending":
  - The finale's ORDER changed: guard -> counter -> strike -> challenge -> duel -> down -> won (the Horde's charge and the air strike come BEFORE the duel; nine goats are spared and
    run). `PHASES` itself didn't change (its order is the Wi-Fi code), so 2.1.3 to 2.2.1 still play together with it: a friend sees the HOST's order.
  - Hand to hand is animated (`models_soldier._fight`, state keys wind / hit / reach / butt / dizzy, weapons "knife" / "headbutt_h" / "hands"; bone "Knife" on people's models). Before, the
    models didn't know the knife and drew the rifle. `soldier._swing_t` drives it; a friend's copy starts a blow when the snapshot's "firing" begins (`_hand_to_hand`).
  - `finale_show._cut_last` (the last blow) uses ACTORS, not the units: `u.visible = false` for the real ones, given back in `_settle()` (also on skip, or when another cutscene starts).
    `_pick_stage()` turns the scene so it's in the sun with nothing in the way. `hud.cut_picture` / `cut_pops`; the deploy screen is see-through while a cutscene plays.
  - `intro.gd` can be extended now (`shots`, `places`, `lights`, `heading`): `flashback.gd` (a SubViewport in the battle; its 3D is all that's drawn meanwhile) and `petting_zoo.gd`.
  - LESSON: look at a FRIEND's screen too. The deploy screen covered the whole scene for anybody who was down, and somebody who joined late had no flash back.
  - Looking at it without a window in anybody's way: a copy of the project with an autoload that sets `RenderingServer.render_loop_enabled = false`, minimises, and calls `force_draw` every
    frame; then `get_viewport().get_texture().get_image()` works, also while the screen is locked.
- The trailer (public on YouTube since 28 December 2026: https://youtu.be/BJgwqv6CE5M, the Short https://youtube.com/shorts/W9brzEP3olY): `~/Movies/Claude-Ai_GoatWarTrailer/` (outside the repo): NOTES.md, build.py + edit.py (the cut), film.gd + filming.patch
  (the director and test hooks, for a COPY of the project), POSTS.md (the text for each platform). Filmed with `--write-movie`: the picture's size is the
  project's viewport size, not `--resolution`; a square 1920x1920 gives both a 16:9 and a 9:16 version.
- The gameplay video (public since 28 December 2026: https://youtu.be/VlrKS6pfS8E, 5:41, chapters): `~/Movies/Claude-Ai_GoatWarGameplay/`. `film/play.gd` (`--play=<scene>`, for a filming COPY of the project, `film/filming.patch`)
  is a scripted player: it turns the view like a mouse and presses the real buttons, so a film shows what a player sees. `film/play_dbg.sh` runs a scene without a window. Flaws it showed, not fixed yet: the sniper's scope
  isn't dark outside the round lens and the rifle pokes into it (`hud._draw_unit`, the `zoom` >= 3 part; a vehicle's `_draw_sight` does it right); aiming steeply up from a tank puts the camera under the tank (`cam._follow`).
- The making-of video (public since 28 December 2026: https://youtu.be/9yqJFTmM-5M, 3:35, captions only): `~/Movies/Claude-Ai_GoatWarMakingOf/` (NOTES.md). Old versions
  of the game were filmed from the git history (`git archive <commit>` into its own folder + `film/film_auto.gd` as an extra autoload); `film/film_build.gd` shows a model building itself in the
  order its code makes it. Filming works without a visible window and with the screen locked: `render_loop_enabled = false`, `RenderingServer.force_draw` every frame.
- `GD.GAME_VERSION` 2.3.0, `GD.NET_VERSION` 2.1.3 (2.1.3 to 2.3.0 play together, but B, the guns and how fast jets turn follow the HOST's version; older versions can't join: the list says "different version").
- 2.1.3 (the owner: "this hosting thing is terrible. It's very complicated for kids, and I guess they don't need a code.
  They just need to see the whole network, but it's not robust"; "it should be easy for kids to join on a home wifi"):
  - NO JOIN CODE (only a host started with `--code=` asks for one; the 2.0.12 code note below is history).
  - FINDING GAMES no longer depends on broadcasts (Wi-Fi routers lose or block them): a friend also ASKS every address
    of its home network (`Net._scan_targets`, 6 a frame, every 2 s, the text TAG + "?" to `QUERY_PORT` 24682) and the
    host answers straight back (`_responder`, `_game_info()`, which now carries the game's port). Broadcasts twice a
    second; a game stays in the list 8 s (was 3.5: it blinked out). The menu looks all the time (not in test copies:
    `menu._no_looking`), and the PLAY ON WI-FI button turns green: "JOIN X's GAME!" (`_wifi_button`). A game of
    another version is listed with "put the newest version on both".
  - Tests: `--disc-port=N` (own pair of discovery ports, also with `--port`), `--no-bcast` (host: answers only),
    `--find-test` (a friend joins the first game it finds); check_build case "find". The Bash sandbox blocks UDP
    between test copies: run Wi-Fi tests with it off. Headless `--fixed-fps` copies run faster than real time: give
    Wi-Fi tests long `--exit-after` values or leave `--fixed-fps` out.
  - The asking (`Net.scan_on`) runs only on the Wi-Fi page; the rest of the menu just listens for broadcasts.
  - RATE LIMIT: `Net.flood(id)` at the top of every `any_peer` RPC (host): over `FLOOD_MAX` 150 messages a second the
    rest are dropped, three such seconds in a row = dropped from the game. Any new any_peer RPC needs the line.
    Test `--flood-test` (friend), check_build case "flood". It counts game messages, not raw network packets.
  - 2.1.4: Esc puts the gunner's sight away when it opens the menu (the owner:
    "when I hit escape, it just zooms in": the second Esc closed the menu straight back into the zoomed sight); the
    menu's title says Esc goes back, its button says BACK TO THE MAIN MENU. Test `--esc-test` (needs a window:
    ESCTEST lines after Q / Esc presses).
  - Tracers are never thinner than 3-6 screen pixels (`ballistics._draw_tracers`): from the gunship, 600 m up and
    looking along its own rounds, they were under a pixel (the owner: "you can't really see what the gunship is
    shooting at"). Not yet seen on screen: the family was playing on this Mac.
- 2.1.2: EVERY WEAPON TEST: `--ditch-test=guns --vehicle=X --test-slot=N` fires one weapon of any vehicle at a marked
  point and prints how far each round lands from it (ROCKET lines; ground vehicles are moved to open ground with a
  clear line 200 m long, jets dive at a ground point or drop bombs against the HUD ring's prediction, the gunship aims
  at the middle of its circle). Run all 26 vehicle / slot pairs after any change to aiming, firing or flight; expected:
  ground and helicopters within ~10 m at 200-350 m, the gunship 1-5 m, bombs ~17 m from the ring. It found: a person's
  jet began its automatic pull-up 3.5 s before the ground, 600-800 m from a target it dived at, and lifted the nose
  off it (the attack jet's gun landed 205 m away in the middle; now 8 m): people's jets look 2.2 s ahead
  (`vehicle._jet`, `cam._jet_help`); bots keep 3.5 s. The fighter is faster and still pulls up early inside ~650 m.
- 2.1.1 (the owner, testing 2.1.0: "the guided missiles don't work from the attack helicopter"): my 2.0.12 rocket aid
  called `ballistic_dir` for every fixed helicopter weapon; with a missile's gravity of 0 it divided by zero and the
  missile left in a NaN direction. LESSONS: (1) a change to how rounds leave must be tested with EVERY weapon of that
  vehicle: `--ditch-test=rockets --test-slot=N --vehicle=...` prints where each lands; (2) battles without a window
  never draw the HUD, so drawing errors need windowed runs (`--slot=N`, `--sight` + `--screenshot`). Also: the scout
  helicopter's pods count as fixed now (a "gun" that can't turn: it never dipped its nose, rockets flew 1 km long),
  and a round with a non-finite position or speed is never spawned.
- 2.1.0 (the owner picked from a list: "doing number 1 is fine. It's a good opening", "the Goat General and a giant
  tank, and then a different one, Goat Ace Jet", "after the war mode, yeah"; the Ram King "we can keep him in a couple"):
  - 14 levels: level 0 is now "farm" (The Farm Where It Began, map "farm": a gentle first battle, two sectors, few
    goats). Every later level is one number higher (the Comet Crater is 13). Saves from before move one level on
    (`Profile` "goats_v": a save without it gets goats + 1).
  - Vehicle bosses: `GD.GOAT_BOSSES` (general: an mbt x1.75 with 15000 hp in Moscow; ace: a fighter x1.5 with 6000 hp
    in Las Vegas; the Ram King stays in London and Tokyo). `goat_war._spawn_boss` spawns an ordinary goat vehicle,
    `_boss_dress` scales its model and hit boxes (every computer, friends find it by its name), `boss_info()` feeds
    the HUD and radio. A boss ignores crash / bounds / flood / ram damage (meta "boss"); the Ace is steered back when
    it's > 950 m out or > 520 m up (`vehicle._jet`). Test: `--boss-test` (the boss comes out at once, BOSS lines).
  - No aircraft is destroyed for leaving the map any more: bots' jets steer home past the edge, helicopters fly
    themselves back in, people's jets have their view turned (cam.gd). Ground vehicles still get 10 seconds.
  - AFTER THE WAR: `GD.GOAT_DIFF["war"]` (difficulty "war", Goat War only, offered once `world_saved`): the Horde
    starts fully evolved, hits harder, we have fewer lives. Never saved as the default difficulty.
  - Monster Hunt: a few lines of ending on the last stage's victory screen.
- 2.0.13, look and feel (the owner: "we need more radio chatter about the goats... tanks coming from the north", "there's
  no like bah bah", "showing blood is fine", through the sight "it's not really clear if it's red or blue"):
  - GOAT SOUNDS: the recordings were half-second slices cut through the middle of bleats, hurt ones pitched up 30%.
    `tools/make_goat_sounds.sh` now cuts WHOLE bleats (0.6-2 s, found by loudness + pitch). Goats bleat a little more
    often and 3 dB louder; a goat crew complains when its vehicle is hit and lives (`vehicle._crew_bleat`, also on
    friends' copies from the health drop); friends' copies of goats bleat when hit.
  - RADIO (`radio.gd`): ~35 more goat lines (all the old ones kept), `_compass(p)` (north = up the map, the minimap has
    an N) in contact / spotted / destroyed calls, `_sitrep()` every 30-50 s: HQ says where the goat armour or a big
    pack is coming from. Direction is from each player's own position.
  - TIME OF DAY: a level's "sky" dictionary overrides its biome's sun / sky / fog keys (`Look.sky_override`, set in
    `battle._build_world`, cleared in `_exit_tree`); "snowfall" = GPU particles round the camera (`battle._make_snow`).
    `--plain-sky` turns it off.
  - Bullets: your own rounds are always tracers; tracers keep their size on screen out to ~500 m; a duller zip for
    near misses 4-7 m away. Blood (Settings.blood): more drops and a mist on hits, a pool under the fallen.
  - The gunner's sight shows the IFF diamonds and arrows inside the lens (`_draw_iff(u, sz, lens_r)`).
  - SMAA on High / Ultra (`--fxaa` = the old way). Not done on purpose: physics interpolation (teleports everywhere,
    friends' copies moved by hand: too risky), grass further out (little to see, a real stutter risk).
  - FLIGHT SCHOOL (Goat War page): cfg mode "quick" + "practice" (offline only; `battle.practice`): no bots, eight
    empty red target vehicles that come back (`_practice_targets`), never ends. Test: `--solo --practice`.
- 2.0.12 (a whole-game review; the owner: "a lot of small issues kept popping up... multiplayer on Wi-Fi"; "the rockets
  tend to not hit where you're aiming unless you're flying straight"). No new features, same gameplay:
  - WHY the small issues kept coming: tests ran two copies on one fast Mac with perfect networking. Now
    `tools/check_build.sh` also runs a friend on BAD Wi-Fi (`--bad-wifi=JITTER_MS,LOSS%[,STALL_AT,STALL_S]` on a friend;
    the CLIENT NETQ probe line counts movements that go backwards and battlefield wipes), a friend joining after the
    end, and a wrong join code. Add a case there for every new Wi-Fi bug.
  - Wi-Fi: `battle.render_time()` is a steady clock 120 ms behind the host (`_net_clock`, from the quickest packets);
    it used to be re-set by every packet (6600 backward jerks in the test, now 14). Copies past the newest snapshot
    carry on along the last step only. Units are purged after 1.5 s of time WITH packets arriving (`_flow`), not on the clock (a 1.5 s
    hiccup wiped the friend's battlefield). `_rpc_hello` answers once, and sends `_rpc_end` when the battle is over.
    Wrecks that were there before you joined appear silently where they lie. `--net-old` = the old behaviour (tests).
  - JOIN CODE: `Net.join_code`, 4 digits, new for every hosted game, on the host's lobby and Esc menu; friends type it
    on the Wi-Fi page; `_register(..., code)`; 5 wrong tries from one address = a minute's wait. Never in the
    discovery broadcast. Tests: a game on `--port` uses 0000, or `--code=` on both.
  - Bugs: no DEFEAT once the Grand Billy is down (`goat_war.no_defeat()`); deploying during the duel puts you in the
    ring on foot (`join_duel`); Esc on the end screen keeps the mouse; `shoppers` forgets a friend who left;
    `Profile.save()` writes .tmp then swaps, keeping .bak (read when the save is broken).
  - Flying (people only unless noted): the "stall" has a 15% margin (after braking with S a jet sat AT min speed, any
    climb dipped under it and the nose was pushed down for ever); jets start level, level out after a pull-up, a
    level deadband; A/D turn the view (keyboard-only flying), pitch +-0.8; off the map the view turns back and the
    jet isn't destroyed; helicopters land softly (everyone), impact counts the downward speed, and climb over a hill
    ahead; a person's helicopter's fixed weapons go to the crosshair within 15 degrees of the nose and don't inherit
    its slide (`ballistics.fire`); BOMBS LAND HERE ring (`hud._draw_bomb_mark`). Tests: `--ditch-test=climb|rockets`.
  - Graphics: debanding, 16x anisotropy and a mip bias for the FSR scale (High / Ultra), Low has no MSAA and softer
    shadow filtering, integrated GPUs (not Apple) start on Low, leaves use alpha_to_coverage, wider explosion light,
    a little more colour and haze glow, grass isn't rebuilt while the camera moves faster than 60 m/s.
  - Known, not changed: enemy bot jets sometimes collide head-on in the first seconds (it did before too).
- 2.0.11 (the owner: "the other computer can join and see the session, but it can't really deploy into the battle"): ENet
  drops a computer that says nothing for ~5 s, and building a battle blocks the main thread longer than that on a slow
  laptop; the dropped friend still saw the deploy screen and DEPLOY went nowhere. `Net.patience(id, loading)`: 90 s while
  anyone loads, 20 s once the battle runs. `battle.host_quiet()` + the DEPLOY button now say why you can't deploy
  (waiting for the host, pick a team, the host's refusal). Test: `--slow-load=S` (a battle that takes S s more to load).
  Also (the owner: "you have 3,000, you buy upgrades, and then it's still 3,000"): the end screen's coin lines were
  written once; `hud._refresh_coins()` after the garage closes. Test: `--win-test --rich --garage-test` (GARAGETEST ... OK).
- BEFORE EVERY RELEASE: `tools/check_build.sh` (about a minute, on the exported Mac app in builds/next): the host clicks
  NEXT LEVEL and Back to the lobby with a friend connected, a slow friend deploys, bad Wi-Fi, a late joiner, a wrong join code, and the whole finale. It must say ALL GOOD (it says DO NOT
  RELEASE on the code before 2.0.10).
- 2.0.10 (the owner, playing over Wi-Fi: "after we pressed next battle, it got kicked out"; three host crashes): the real
  cause of the NEXT LEVEL crashes since 2.0.0 (2.0.2's fix was a different problem). `change_scene_to_file()` takes the
  old scene out of the tree at once but frees it at the end of the frame. Called from a CLICK, the network messages are
  read in between: a friend's `_rpc_ctl` ran on the battle out of the tree, `multiplayer` was null, and an exported build
  crashes on a null engine object (the debug editor only logs it). The countdown never crashed (it runs in _process).
  Rules: change scenes only with `Net.go_to(scene)` (done in Net._process, after the messages, before the free);
  every `@rpc` function in battle.gd starts with `if not is_inside_tree(): return`. Tests: `--next-test` / `--menu-test`
  now press like a person (`hud._press_like_a_person`: before the messages are read, with some waiting), on the EXPORTED
  app, with a friend connected. A game on its own `--port` no longer shows up in other computers' game lists.
- 2.0.9 (the owner: "the final goat can be shot... not until he demands single combat do we engage with the knife and
  headbutt"; "cut to the goat horde coming and show our air power bombing them"; "a world globe with the places and
  the goats falling after each campaign"): see GOAT_DESIGN.md "The ending". New `scripts/battle/finale_show.gd`
  (`goat_war.show`: cutscenes via `cam.gd cut_to/end_cut` + `hud._draw_cut`, the jets / helicopters / gunship and
  their rounds, events "airstrike" [arena, dir, mid], "horde" [arena, face], "ord" [kind, from, to, uid]), finale
  phases guard/challenge/duel/down/counter/strike/won, `king_hit` (6% a hit, half = the challenge), `people_safe`,
  `duel_open` + bot melee rush. The ending is a globe: `scripts/menu/world_map.gd` (continent outlines -> texture),
  `ending.gd` (GEO per level). The camera after a cutscene: `cam_yaw` meta on a unit sets the view when it's followed.
- 2.0.8 (the owner: "a gunship option with 105 shells, 30 mm and 40 mm", "fighter bombs, infantry with laser designators",
  "maps seem repeated and very mountainous", "the tank dying in water makes little sense, a snorkel in the garage"):
  - GUNSHIP (`GD.VEHICLES.gunship`: kind "jet" + `orbit`, model `models_gunship.gd` via models_air.build): flies
    itself (`vehicle._gunship_fly`: a circle `orbit_r` 520 m, `orbit_h` 420 m above the ground, left wing in, guns
    out of the left side; HOLD W slides `orbit_center` towards your aim). Turret yaw clamped to the left side. Guns
    gun105 / cannon40 / chain30g; its shells don't inherit its speed (ballistics.fire). Camera 70 m back, Q = the
    gunner's sight like a tank (`cam._jetlike`). People only (no bot mix), one a team (`TEAM_LIMITS["gunship"]`,
    by vehicle id). Bot brain `bot._gunship`. Test `--gunship-test` (GUNSHIP lines: radius, height, kills).
  - Air limits: `battle.air_slot_free(team, veh, person)`: a person's request counts only people's aircraft, so bots
    never take every jet from the kids; the gunship doesn't count as a jet.
  - LASER DESIGNATOR (weapon "laser", the scout's 3rd slot; model in models_soldier): hold fire -> `battle.lase()`
    (host): a ray to the aim, `lasers[team]`, event "lase" 4/s, `laser_spot(team)` lasts 2.5 s. Guided bombs "lgb"
    (the fighter's 3rd slot; `guided`, `turn`, `glide`) steer onto the dot (`ballistics._guide_bomb`). HUD
    `_draw_laser` (red LASER dot, the beam, TARGET MARKED for jets), radio `say_lase`. Bots: scouts lase what they
    fight / the statue when `battle.has_bomber(team)`; jets with lgb fly over the dot and drop (`bot.gd` _jet).
    Tests: `--laser-test` (LASERTEST + "LGB landed N m from the laser dot" lines).
  - SNORKEL: `GD.UPGRADES.snorkel` (one level, 200 coins, ground vehicles that can't swim; `GD.upgrade_max /
    upgrade_price / upgrade_fits`). `vehicle.flood_depth()` 1.3 m (`FLOOD_DEPTH`) or 4.5 m (`SNORKEL_DEPTH`).
    HUD `_draw_deep_water`: DEEP WATER AHEAD / TOO DEEP warnings before flooding. Tests: `--snorkel` (as if bought),
    `--drive-test --place=lake`.
  - MAPS: lower hills and edge mountains for every biome but "mountains"; cities' edge x0.3; wide river banks (110 m);
    `shape` "lake" (a lake on a flank, `terrain._plan_features / _features_at`) and "mesas" (desert buttes). Valley and
    Steppe have lakes, Highlands a loch, Dunes six mesas. `scenes/dev/map_stats.tscn` (-- --maps=a,b) prints each
    map's height range, % steeper than 20 degrees, deep water and edge peak (valley 7.9% -> 1.9% steep, cities' edge
    250-310 m -> 45 m).
  - Garage page: two columns of vehicles; WATCH THE ENDING AGAIN at the top of the Goat War page.
- 2.0.7 (the owner: "the Grand Billy... headbutted me like halfway across the map"): soldier.gd added a shove (`nudge`,
  `_push`) to the velocity EVERY frame while it faded, so an 11 m/s headbutt built up to 100+ m/s (161 m thrown in
  `--knock-test`). Now the shove rides on the walking speed and is taken off after the move, fading at `PUSH_FADE`
  14 m/s per second: the Grand Billy's headbutt carries you ~4.6 m. Affects every shove (goat headbutts, yours,
  monster hits). Test: `--solo --autodeploy --vehicle=none --no-bots --knock-test --probe` (KNOCK lines).
- 2.0.6 (the owner, playing 2.0.5: "work on flying and also the scenes to make the maps more realistic of the cities";
  "London looks nothing like London... just a few landmarks"; "guard towers and other buildings should get blown up";
  "a lot of deep valleys"):
  - Jets (`vehicle._jet`): lower min / cruise speeds (fighter 45/160, attack jet 35/110), S is a strong air brake, people's
    jets pull up by themselves when the ground is < `PULL_CLEAR` (85 m) ahead (`auto_pull`), SPACE / SHIFT climb / dive
    (ctl up; `cam._jet_help` also tilts the view and lifts it with the pull-up, `cam.jet_low` -> HUD "GROUND! AUTO
    PULL-UP"), and a person's jet that hits the ground BOUNCES (`_jet_bounce`: up 14 m, nose up, 20-40% damage, message
    via `battle.jet_bounced`). Bots unchanged. Tests: `--ditch-test=glide` (mouse held on the ground: it levels off ~70 m
    up), `--ditch-test=dive` (straight down: it bounces).
  - Landmarks: `scripts/battle/landmarks.gd` (dispatcher) + `landmarks_a.gd` (London clock_tower / big_wheel / dome,
    Moscow onion_church / bell_tower, Tokyo lattice_tower / pagoda / torii) + `landmarks_b.gd` (Vegas needle_tower /
    casino / neon_sign, NYC torch_statue / spire_tower, Cairo goat_sphinx / obelisk, props red_bus / phone_box). Each:
    "Whole" ("Spin" in a wheel), "Body", hidden "Rubble", metas foot/height/title/topple/hp. `GD.TOWNS` "landmarks" /
    "street_props"; `town.plan(..., landmarks)` gives each a whole block (`LM_BLOCKS`), `terrain._place_landmarks`.
  - Breakables (`scripts/battle/breakables.gd`, `battle.breakables`, every mode): every `terrain._put_building` prop
    (watchtower 300 hp, house, barn, ruin, warehouse, hangar, bunker, fuel tanks) and the landmarks / street props.
    Explosions only (`battle.blast` -> `blast`, host; a direct hit does `GD.hard_dmg`). Down: towers topple away from
    the blast and lie there, the rest become rubble; it stops being solid. Wi-Fi events "brk" [i, yaw], "brk_all"
    [indexes] for friends joining late (from `_rpc_hello`). Big landmarks: a message and a `clear_building` reward.
    Test `--break-test=S` (bombs one after another), probe line BREAK.
  - Maps: GD.MAPS "shape" {hills, ridge, mount, river} overrides `terrain._gen_heights`; new maps "highlands" (Misty
    Highlands: Highland Ambush) and "plateau" (Comet Plateau: The Comet Crater), so only Hawk Pass is the deep pass.
  - Wi-Fi tests on this Mac: run only ONE test host at a time (two hosts fight over the discovery port), and don't
    run long battle tests alongside (a loaded host times out the friend's connection: "NET connection failed").
- 2.0.5: the Ram King leapt out to sea on Tokyo (an island map) and froze there: monster.gd's walk stopped any step
  outside the battle area, even from outside. Now leaps land only inside the area and out of deep water
  (`_safe_landing`), a monster outside may walk back in, and goat_war sends a stranded boss (outside / water > 3 m for
  6 s) back to its base. `--goat-level` tests now honour `--difficulty=`.
- 2.0.4 (a bots-only sweep of all 13 levels: Tokyo and Vegas ran out of lives, Highlands and Arctic stalled on a statue):
  - Lives back: smashing a statue +`STATUE_LIVES` (10), every freed hostage +`HOSTAGE_LIVES` (2) (`goat_war._add_lives`).
  - Firing spots (`goat_war._firing_spots`, once per sector): 60-120 m from the statue, dry, not steep, within 14 m of
    its height, a clear ray (layer 1) to the pedestal. Our ground vehicles go to the nearest one; a bot that can't see
    its statue / barn target for 4 s (`bot.gd _los_clear`) gets `close_in` and tries another spot. Ground guns aim at
    the pedestal (a statue up a slope was above their guns' reach). Bots' shell timer always counts down, and they take
    statue turns every other 6 s once the goats have stopped coming. Tests: `--probe-statue` (STATUEBLAST: where shells
    land; STATUEBOT: each nearby bot's aim error and line of sight), `--probe-kills` (TANKKILL: the hits each tank took),
    SPOTS lines with `--probe`.
- 2.0.3 (the owner: "how do you beat the goats, they keep regenerating tanks", "it's hard to rescue the last hostages",
  "there has to be a way to smash their buildings and stop them... if you kill 1024 of them they have to stop"; then
  "30 mm and hellfires should take down a tank... tanks are much weaker on top"):
  - Goat BARNS (`goat_props.barn()`, one per sector behind it, `_barn_spot`): the Horde's reinforcement barn. Explosions
    damage it (`_blast_barns`, BARN_HP 1800, the HQ's x1.5); smashed (`_barn_down` / `_smash_barn`) = no more goats come
    for that sector. RESERVES: each sector can send `RESERVE` 36 more goats (the HQ `RESERVE_HQ` 50; x `GOAT_DIFF.reserve`
    0.6 / 1 / 1.4; a level may set "reserve" / "reserve_hq"); `goat_war.reinforce()` is asked before every goat bot's
    RESPAWN (not their first spawn) in battle.gd. At the HQ the goats also give up once its statue is down (that was
    why the last hostages were so hard: the HQ kept respawning goats right beside its pen). Goats come back slower the
    more their statue is cracked (`respawn_time`). `beaten` counts goats we knock out (BEATEN on the top bar).
  - HUD: the top bar's third row (BEATEN, GOATS STILL COMING / BARN SMASHED / RAN OUT), a GOAT BARN marker, mission
    lines, HOW TO WIN, a "they keep coming back" message + tip 40 s in. Radio "barn" / "no_reserve". Bots: a third of
    our gunners (all once the statue is down) shell the barn (`statue_aim`). Wi-Fi: `state()` grew (STATE_HEAD 5,
    STATE_PER 5: barn hp, reserve, flag bit 8, beaten). Tests: `--park-barn`, `--smash-barns`; the probe's GOAT line
    has barn= res= beaten= stopped=.
  - Anti-tank: a round through the armour does `battle.FACE_MUL` (front 1, side 1.3, back 1.6, roof 1.8) of its damage,
    and the ROOF is never "too slanted" (30mm from above gets through). cannon120 1100, cannon105 800, heli_atgm 2200
    (one hit kills a main battle tank), atgm 1300, atgm_man 1200, chain30 pen 70. Monsters, statues, barns and town
    buildings use `GD.hard_dmg(w)` (the old numbers, "hard_dmg") so their balance stayed.
- 2.0.2 fixes (the owner: "it crashes when they press next level", "it's not saving when they beat the first level"):
  - The CRASH (exported builds only, SIGSEGV; the debug editor just logs "Lambda capture ... was freed"): menu.gd connected
    LAMBDAS to the Net autoload's signals; the menu was freed, the connections stayed, and the next `Net.leave()` emit
    (start_offline: NEXT LEVEL, or a second battle) called into freed memory. Rule: connect autoload signals (and
    SceneTree timers that can outlive a scene) to METHODS, never lambdas that touch `self`. Crash reports are in
    ~/Library/Logs/DiagnosticReports/Goat War Front-*.ips; test the exported app (`BUILD_DIR=... tools/build_mac.sh`)
    with `--next-test` / `--menu-test` (they press NEXT LEVEL / back-to-menu on the end screen).
  - SAVING: `Profile.load_profile()` keeps only keys in `defaults()`; "goats" and "world_saved" were missing, so Goat
    War progress was dropped at every start. Any new save field must go in `defaults()`.
    `scenes/dev/settings_check.tscn` now reloads a save and checks it.
  - Wi-Fi Goat War plays the furthest level anyone in the game has reached (`Net._progress`, `Net.goat_furthest()`);
    the host can pick any level up to it in the lobby (`menu._wifi_level`).
- Between levels (2.0.1, the owner: kids got "kicked out" of Wi-Fi games between levels and the menus confused them):
  the Goat War end screen has NEXT LEVEL / TRY AGAIN (Wi-Fi: the host's starts everyone's next battle by itself after
  25 s, `Net.play_next`; it waits while anyone is in the garage, `battle.shoppers` / `_rpc_shop`, up to 2 min), a GARAGE
  window over the battle (`scripts/menu/garage_panel.gd`), and back to the lobby / menu. A friend's Continue never
  disconnects (they wait for the host); leaving a Wi-Fi game takes a second click; while connected, the menu's
  GOAT WAR / CAMPAIGN / MONSTER HUNT / QUICK BATTLE / WI-FI buttons are greyed out (starting one dropped everyone).
  The final level's win takes everyone to the ending (`Net.return_to_lobby(true)`). Test: the `wifi_next` pattern:
  host `--goatwar --goat-level=0 --win-test --win-at=25`, friend joins; the friend's GOAT lines show `lv=` change.
- Published with GitHub Desktop (the owner's choice); releases carry GoatWarFront-mac/windows/linux.zip (tools/build_all.sh).

---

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
  models built in code, **16 vs 16**. At first kept on this Mac only; on 2026-12-13 the owner asked for a
  **public GitHub repo** (https://github.com/marknakasone85/Jacobs-War-Front). Still no Artifact.
- "Use subagents to look into different aspects and help build and verify. Can use lower models."
- v0.2 (2026-12-12, after the owner read the summary, "fix them first"): a play-together mode (Wi-Fi lobby
  battle types: Red vs Blue / Together vs the bots / Campaign together; `battle.together` puts all people
  on Blue), ammo refills at your base and held flags (`battle._resupply`, jets over their base, helicopters
  landed; bots drive back when their main gun is empty), coins kept when leaving early (`_bank_coins`, also
  on window close and when the host leaves), and spawn protection until you leave the base or fire.
- **On-screen help for kids** (the owner: "explained clearly on the screen... actions as things are
  happening... controls on the bottom... it's for kids and they might get confused"): `hud.gd` draws a
  controls bar per unit type (`_controls_for`), tips as things happen (`tip(key, text, secs, again)`,
  queued one at a time: goal, vehicle intros, weapon tips, no penetration, ricochet, low health, flooding,
  take off, empty vehicle nearby), flag capture progress, PROTECTED / RESUPPLYING / OUT OF AMMO lines,
  "Destroyed by" on the deploy screen and a HOW TO WIN box. H hides it (`Settings.show_help`). Any new
  feature should explain itself on screen the same way.
- v0.3 (2026-12-12, the owner while playing: "I think I got stuck in some sand... we need more on-screen
  controls... at the top something about the general objectives, maybe a map on the screen"; then "they
  shouldn't be getting stuck, and if they do there should be something that pops up to tell them how to get
  out of it. Otherwise they'll just hate the game"):
  - Ground vehicles pull with `power` / speed (game_data `power`, watts), capped by grip, so tanks crawl up
    20-degree dunes at ~10 km/h; rolling resistance is constant (more in sand, snow and mud); Godot's own
    linear damping is off for vehicles (it added ~48 kN of drag). A stuck helper: throttle held without
    moving for 1.2 s = triple pull + a lift (`vehicle.stuck_t`).
  - U = get unstuck (`battle.unstick`, 5 s cooldown, not jets): back on open ground nearby, upright. The HUD
    pops up "STUCK? Press U" after 2.5 s of trying to move without moving, or when tipped over
    (`hud._update_stuck`, worked out from your own keys so Wi-Fi friends get it too).
  - Sandbags and tank traps are on physics layer 5 "cover" (`terrain._cover_only`): soldiers, bullets and
    line of sight hit them, vehicles and their wheels don't.
  - HUD: YOUR MISSION panel (top left, `_draw_mission`), flag markers in the world with distance and GO HERE
    on `battle.objective_flag` (+ an arrow at the screen edge when it's behind you), a HOW TO DRIVE / FLY /
    MOVE box per unit (bottom right, `_draw_controls_box`, replaces the old bottom strip), a bigger
    labelled map with a dotted line to the objective. Tips wrap between the map and the box.
- v0.4 (2026-12-12, the owner while playing: "a way when you have a weapon system like a tank... zoom in on an
  optical viewfinder to the enemies and shoot them", "enemies need to be clearly marked... identify friend
  foe... otherwise you're just shooting at stuff", and "on the Mac mouse pad you have to use two fingers...
  make the other zoom button Q"):
  - Gunner's sight (`cam.gd sight_on`, `hud._draw_sight`): Q or right click switch it ON/OFF (a press, never a
    hold: trackpads can't hold a two-finger click and click to fire), Z steps x3/x6/x10 (`SIGHT_MAG`), your
    own model is hidden while looking through it, the camera sits by the gun. A round lens (dark outside),
    reticle, magnification, rangefinder (`cam.aim_dist`), READY / RELOADING, and the target's identity.
    Weapons moved off Q (1 2 3 and the mouse wheel).
  - IFF: `cam.aim_unit` (what's under the crosshair) drives the crosshair colour and a FRIEND / ENEMY label;
    `hud._update_spotted` (4 times a second: enemies within 400 m of a teammate, or in your line of sight)
    drives enemy diamonds over units and enemies on the map; teammates get a down-arrow and a name.
    YOUR MISSION starts with "You are BLUE. Shoot RED!". No friendly fire (unchanged).
  - Tests must not take over the screen while the owner plays: windowed test copies grabbed keyboard focus
    (the stray PAUSED menus) and the mouse. Screenshots no longer capture the mouse; while the owner is
    playing, test headless only (`--probe-iff` prints spotting and the crosshair target).
- v0.5 (2026-12-12, the owner: "ambient music or communication between the players... like they're moving
  forward, they're shooting, radio calls, I'm down, I'm hit... generated automatically"):
  - `scripts/battle/radio.gd` (`battle.radio`): your own team's radio calls from real events: kills
    (`on_kill`, host and friends), flags (`on_flag`), teammates near you losing health fast, missiles on our
    aircraft, newly spotted enemy armour/aircraft (from `hud._spotted`), bots heading for flags, capturing,
    HQ lines (start, behind on flags, tickets low). One call every 3.4 s at most, small talk only when the
    radio is quiet, a cooldown per kind. The RADIO box above the map (`hud._draw_radio`); `Sfx.radio(voice,
    text, urgency)` plays a synthesised radio voice (same callsign = same voice). `--probe-radio` prints calls.
  - Killcam (the owner: "when the player dies... show whoever killed them in a slow motion of it
    happening, the last shot that took them down"): every hit stores `last_shot` = [from, to, weapon,
    clock] on the unit (`hit_unit`, and `blast` with `battle.blast_from` set by ballistics); `unit_killed`
    stores `killer`/`how`; `_killcam_data` goes to `hud.on_my_death(kc)` (Wi-Fi: `_rpc_you_died(...)`,
    checked). `cam.gd start_killcam`: KC_REPLAY s riding beside a glowing round with a smoke trail from
    `from` to `to` (an explosion on arrival), then KC_KILLER s from where you were, zoomed on the killer
    (FOV from distance) with a frame round them; `hud._draw_killcam` shows REPLAY / DESTROYED BY... Space
    or a click skips. Offline only, `Engine.time_scale` = 0.3 during the replay (restored on deploy, leave
    and exit). `--die-test` (the nearest enemy vehicle "kills" every player 6 s in) + `--probe-killcam`.
  - Music: `Sfx.music_play("menu"/"battle")`, `Sfx.music_intensity()` 4 times a second from `battle.heat`
    (shots and explosions within 450 m, damage to you; decays), `Settings.music_volume` (Settings page and
    the Esc menu).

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

- v0.6 (2026-12-12, the owner after playing: "it's a very hard game, the kills come fast. Can we have a mode
  that is just force on force, with bases and a straight fight without capture? That makes more sense for
  the campaign"):
  - Force on Force (`battle.force`; cfg "fight": "force" / "flags", checked in `Net._clean_cfg`; the
    campaign always): no flags (placeholder nodes, `_draw_flag` skips), `GD.FORCE_TICKETS` (100) each, only
    losses cost tickets, 20-minute limit. Bots head for `battle.front_goal()` (the nearest enemy on the ground
    within 1.5 km, or the enemy base). HUD: mission "DESTROY THE ENEMY", one THE FIGHT / ENEMY BASE marker
    with an edge arrow (`_draw_front_marker`), no flag letters, a map line to the front. Radio says where
    things are from your view ("ahead of you, 400 m", `radio._where`); ticket warnings at 33% / 15% of the
    start. Quick Battle and the Wi-Fi lobby have a FORCE ON FORCE / CAPTURE THE FLAGS row (default Force).
  - Easier: every unit's health x1.5 (soldiers x1.3); people take `battle.people_damage` of the damage
    (`GD.PEOPLE_DAMAGE` easy 0.5 / normal 0.7 / hard 0.95, campaign `CAMPAIGN_PEOPLE_DAMAGE` 0.5..0.8 by
    faction); bots wait 0.5 + (1 - skill) x 1.4 s before firing at a new target (`bot._react`) and spread
    their shots more (`spread_mul`, x up to 1.9 for weak bots). `--fight=force` for tests.

- v0.7 (2026-12-13, the owner: "how to use guided missiles and things? I don't understand some of the weapon
  systems"; then "yes, add both"): `GD.WEAPON_HOW` / `GD.WEAPON_GOOD` (every weapon id: how to use it, what
  it's good against) and `GD.WEAPON_KINDS` (the four ways weapons aim, armour, missile warnings). The panel at
  the bottom (`hud.PANEL_H`) shows HOW IT WORKS + Good against for the selected weapon; WEAPONS GUIDE page in
  the main menu (`menu._page_weapons`) and in the Esc menu (`hud._build_guide`, `guide_text()`). A new weapon
  needs lines in both tables.
- v0.8 (2026-12-13, the owner: "a fun mode where you're assaulting like King Kong with your force... another
  campaign where your force of 16's assaulting different monsters... obviously we don't want to violate
  copyright... no monsters in the water, this is mainly combined arms land warfare"; then "Monster campaign
  first, animals run away, crumbling buildings yes" — the last two are for the City Assault mode, still to come):
  - Monster Hunt (`battle.monster_stage`, cfg mode "monster" + "stage", `--monster=N` for tests): everybody on
    Blue (bots fill it to 16), no Red bots, the stage's monsters (`GD.MONSTER_STAGES`, data in `GD.MONSTERS`)
    come out of Red's base. Win when every monster is down (4 s later, to watch it fall); lose when the stage's
    lives (Blue tickets) or 25 minutes run out. A stage's prize the first time it's beaten; `Profile.monster_stage()`
    / `beat_monster()`. Main menu MONSTER HUNT page (`menu._page_monsters`), Wi-Fi lobby MONSTER HUNT TOGETHER.
  - Original monsters only (names and looks are ours: never film monsters): Thunderback (ape), Scorchjaw (fire
    lizard), The Burrower (sand worm), Duskwing (moth: flies, lands to rest), Old Granite (rock giant: bullets
    do nothing); the final stage is Scorchjaw + Duskwing. All on land (the moth flies).
  - `scripts/battle/monster.gd`: a unit with `is_monster` (+ `is_vehicle`, team 0): brain, attacks with a
    wind-up (`act_wind`: the model shows it, `danger_zone()` → the HUD's red ground circle + DODGE!, bots get
    out of the way), area hits (`_area`, vehicles are shoved with impulses), fire breath, thrown boulders /
    spit (ballistics kinds "boulder" / "spit"), the moth's dust clouds, the worm under the sand (can't be hurt).
    Its body is capsules on physics layer 6 (bit 32, "monster") that follow the model's `Hit_` nodes: rounds and
    the camera's aim hit it, vehicles and soldiers pass through. Weak-spot shapes (`Hit_` meta weak) take
    `weak_mul` (x3; `hud.weak_hit()` shows WEAK SPOT x3!), bullets only `bullet_mul`. Rage at half health.
    Wi-Fi: kind code 200 + `GD.MONSTER_ORDER`, `pack()/unpack()` (39 bytes): position, health, action and its
    timing, the attack point; friends play the same animation, effects and sounds.
  - Models: `scripts/battle/models_monster.gd` (API + shared kit: `build(id)`, `animate(model, st, dt)` → events
    "step", "hit", "release", also "land", "roar", "beat") and one file per monster,
    `models_monster_<id>.gd` (`build_tree`, `bind`, `pose`; the ape is the template). Showcase
    `scenes/dev/monsters_showcase.tscn` (`-- --check` headless: names, metas, events, and rays proving the weak
    spot is hit first from the side HOW TO BEAT IT names). The models are built smaller and drawn
    `GD.MONSTERS[id].scale` (1.3-1.4) times bigger: monster.gd scales the model, the hitbox radii, attack
    offsets, and divides the walk speed it sends. `height` in the data is the drawn height. monster.gd falls
    back to simple shapes for a monster without a model file. In battle they're often half hidden by hills and
    smoke at 150-300 m: that's the terrain, not a bug (check with `--probe-model`).
  - Balance (bots alone, 16 on Blue): every stage is won in 4-7 minutes; lives lost 38-52 of 80 on stages 1-4,
    42 of 90 on Old Granite, 93 of 130 on the final. People take less damage than bots. Effects: `fx.monster_fire`, `shockwave`, `sand_trail`, `shake_ring`,
    `glow_dust`. Sounds: roar_<id>, monster_step/slam/whoosh/hurt/death, rock_throw/smash, wing_beat, spit,
    dust_cloud, shake_warning, monster_emerge, loops fire_breath / burrow_rumble via `Sfx.loop3d(key, ...)`.
  - HUD: the monsters' health bars replace the top bar (`_draw_monster_top`), YOUR MISSION says who to beat, its
    weak spot and a hint for what it's doing now, markers over the monsters, red circles where an attack will
    land, HOW TO BEAT IT on the deploy screen and the Monster Hunt page. Radio: `radio.on_monster()`.
  - Version 0.8.0: Wi-Fi friends need the same version (the snapshot has the new kind).
- v0.9 (2026-12-13, the owner: "an assaulting elimination mode where your force of vehicles tries to go into a
  city and destroy every enemy in every building... even the camels and animals and donkeys"; their choices:
  "animals run away, crumbling buildings yes"):
  - City Assault (cfg fight "assault" on a town map, `GD.TOWNS`: Dune Town (desert), Valley Town (temperate);
    `battle.assault`; Quick Battle and the Wi-Fi lobby fight row; `--fight=assault --map=dunetown` for tests).
    Everybody on Blue (`ASSAULT_LIVES` 120). Red has no bots: `_spawn_garrison()` puts soldiers at the
    buildings' posts (windows, roofs; meta post/look/bld/floor) and six vehicles in the plaza and crossings
    (meta post). They're in `battle.garrison` (their brains run there), hold their posts (`bot.gd`: no
    strafing; range x2) and never come back: Red's tickets = how many are left. `town_hold` (building id ->
    defenders left) drives "BUILDING CLEAR!" (`_building_cleared`, reward clear_building). Blue bots go to
    where a defender in the nearest held building is looking out (`front_goal`), and shell it when they
    see nobody (`assault_aim`, `bot._fire_at_point`). Blue loses on lives or 25 minutes.
  - Towns: `scripts/battle/town.gd` plans the street grid (6x6 lines, 70 m apart), the plaza, plots
    (footprints `FOOT`), vehicle spots and animal spots; `terrain.gd` (town maps: `town` non-empty) flattens it,
    paints the streets as roads, keeps trees/rocks/grass out, uses low dunes and wide gentle road cuts (tanks
    got stuck in steep road trenches through the dunes), and `Town.place()` puts the buildings up
    (`terrain.town_buildings`).
  - Crumbling buildings: `scripts/battle/city_buildings.gd` (by a helper; showcase `scenes/dev/city_showcase.tscn`
    `-- --check`): panels with ids, `damage()` -> {broken, collapse_from}, `break_panels`, `collapse`, `update`
    (debris + collapse events "dust"/"rumble"), `posts`, `get_state/set_state`. Explosions near a building
    (`battle.blast` -> `_blast_buildings`: radius blast_r/2, damage (dmg + blast_dmg) x 1.4; never bullets)
    break panels; a floor that loses about half its walls comes down with everything above it and kills the
    defenders posted there (`_collapse_kill`, weapon b_collapse). Wi-Fi: events "bhit" / "bfall" / "hold",
    `_rpc_cleared`, and `_rpc_town` (the whole state) for friends who join late.
  - Animals: `scripts/battle/animals.gd` (wander, graze, flee from shots via `add_heat`, explosions via
    `shake_at`, and moving vehicles; no physics layer, never hurt; every computer runs its own), models
    `scripts/battle/models_animal.gd` (camel, donkey, goat, chicken, cow; showcase `animals_showcase.tscn`).
  - HUD: `_draw_assault_top` (buildings held, enemies left, lives, time), red markers over held buildings
    with how many are inside (NEXT on the nearest, an edge arrow), CLEAR, map squares red/green, YOUR
    MISSION and HOW TO WIN text, a tip the first time you knock a wall out. Radio `on_town()`.
  - `--probe` prints a TOWN line (held buildings, defenders left, collapses, broken panels); `--probe-ground=x,z`
    prints the ground heights around a point.

- v0.10 (2026-12-13, the owner: "a suicide mode so that the vehicle or the player with the vest can run into another
  vehicle just to take others with it... a final mode of attack... in certain situations, doing that sacrifice could
  work"). **No suicide vest** (a kids' game; the vest is the image of attacks on civilians, next to our desert town):
  the owner agreed to these four "last-ditch moves" instead ("Yes, build those"):
  - Ramming (`vehicle._ram`, every non-remote vehicle has contact monitoring; enemy, alive vehicles only): each
    vehicle takes damage from its own speed change, closing speed x the other's share of the two masses x 1.2;
    above `GD.RAM_SAFE` (2.5 m/s), ((dv - 2.5) / `RAM_FULL` 13)^2 of its health; the other's driver gets the credit
    (wid/how "ram"). `battle.rammed()`: sparks (boom event), messages to both drivers, a tip. Friendly vehicles and
    wrecks: no ram damage (aircraft still crash).
  - Last stand (`vehicle.can_last_stand()`: ground, someone inside, health <= `LAST_STAND_HP` 40%): ctl `boom` (B,
    joypad d-pad down) held `LAST_STAND_HOLD` 2 s -> `battle.last_stand()`: `blast(..., heavy=true)` with
    `GD.last_stand_blast(mass)` (MBT 16 m / 1810), then the vehicle dies (how "last_stand", turret off). HUD: LAST
    STAND READY line, a filling ring while B is held (`hud._boom_hold`, from your own keys), a controls-box row.
  - Satchel charge (`GD.WEAPONS.satchel`, engineers' 4th slot, `weapon4` = 4): a press throws it (ballistics kind
    "satchel", 15 m/s, aim clamped to 20 m); it sticks where it lands (`battle.satchel_landed`: parented to a
    vehicle or monster); a press with one out, or B, sets it off (`satchel_detonate`: 1500 straight through any
    armour to what it's stuck on, blast 9 m / 700 heavy, the thrower too if closer than 9 m). One out at a time,
    two a life, refilled like ammo; it goes when the thrower dies. HUD marker YOUR CHARGE + SAFE / TOO CLOSE.
  - Exploding wrecks: `unit_killed` -> `_wreck_blast` 0.6 s later (`GD.wreck_blast(mass, big)`, hurts the dead
    vehicle's enemies, its driver gets the credit); falling aircraft when they hit the ground (`wreck_crashed`,
    never the town's buildings). `blast()` now takes `heavy` (armour stops less) and `buildings`.
  - Wi-Fi: `_rpc_ctl` has a 9th argument `boom`; events "boom" [pos, size, kind] (BOOM_SATCHEL / LAST_STAND / RAM /
    WRECK, drawn by `_boom_fx`), "satchel" [id, owner, team, pos, normal, on_uid], "satchel_gone" [id].
  - Bots: a badly damaged heavy vehicle rams a much lighter enemy close by; nearly destroyed and surrounded, now
    and then a last stand (rare by design); engineers throw a satchel at a ground vehicle within 18 m, back off,
    then set it off. Weapons guide: LAST-DITCH MOVES in `GD.WEAPON_KINDS`. Version 0.10.0.
  - Tests: `--ditch-test=ram|stand|satchel` (with `--autodeploy`, `--no-bots` for clean numbers; in "stand" a
    Wi-Fi friend's vehicle is put at 30% and the friend holds B), `--probe` prints RAM / LASTSTAND / SATCHEL /
    WRECKBLAST lines. `--no-bots` = only the units a test places. A friend's `--autodeploy` waits 3 s (the host
    must register it first) and must pick the team with fewer people.
  - v0.10.1 (the owner, playing: the jet "just seems to be like hung there"): a person's jet that dove nose-first into
    the ground slowly survived the bump (people take less damage) and then stood frozen on its nose for good (its
    controller sets the velocity every frame; the ground stops it; body_entered fires once). Now a jet that moves
    less than a quarter of its speed for 0.5 s has crashed (`vehicle._jet`, `_jet_blocked`). `--ditch-test=dive
    --vehicle=attack_jet` reproduces it.
  - v0.10.2 (the owner: "clicking the bottom to deploy of the menu in full screen is not so easy... you have to really
    adjust the window"; "make sure that it can interact with all the important buttons in the menu"): the deploy
    screen hung from the middle at a fixed offset and grew with its text, so DEPLOY sat at or past the bottom edge
    (off screen in Monster Hunt). Now `hud._fit_deploy()`: never taller than the window, the choices scroll, DEPLOY
    stays at the bottom of the panel, kept `DEPLOY_BOTTOM` (72) clear of the edge (a Mac's full screen pops the Dock
    up when the mouse reaches the bottom). Menu: FIGHT / HUNT at the top of Campaign and Monster Hunt, START and LEAVE
    at the top of the Wi-Fi lobby (the people list grew it), map buttons wrap, no sideways scrolling. Tests:
    `--probe-deploy=WxH` (window size; DEPLOYUI lines with the button's rect) and `--probe-menu` (every page, and
    with `--host` every lobby type: MENUPAGE lines list buttons you'd have to scroll to). Keep both at need_scroll=0
    / button_on_screen=true when changing a page.
  - Builds: `BUILD_DIR=builds/next tools/build_all.sh` builds elsewhere. Never rebuild `builds/Jacobs War Front.app`
    while the owner is playing it: Godot reopens the .pck by path for every resource it loads.
- README screenshots (2026-12-14, the owner: "make sure the GitHub has some badass and hardcore screenshots"):
  `screenshots/` holds the README's banner and gallery (JPGs, 1920 wide; `.gdignore` keeps Godot out). They were
  filmed with `scripts/dev/cine.gd`, a screenshot director (dev only: export presets exclude `scripts/dev/`):
  `--cine=<folder>` hides the HUD, mutes the sound, and jumps the camera to the action as battle.gd reports it
  (`signal cine_event`: "fire" big guns and missiles, "blast", "kill", "collapse"; emitted only while `battle.cine`
  is set), then saves JPGs. Options: `--cine-mode=armor|air|monster|town|all`, `--cine-stage=S` (lines up 7 ground
  vehicles a team 300 m apart on open ground: a tank battle in frame), `--cine-sun=elev,az` (a low warm evening
  sun), `--cine-count`, `--cine-gap`, `--cine-start`, `--cine-quit`. Needs a window: `godot --path . --resolution
  1920x1080 -- --solo --map=dunes --fight=force --profile=cinetest --render-scale=1 --cine=<dir> --cine-stage=5
  --cine-sun=12,200 --cine-quit`. Explosions far from the camera draw fewer particles, so it sets `fx.full_detail`.
  The banner: `godot --path . --resolution 1920x720 -s res://scripts/dev/banner.gd -- --in=<shot> --out=<jpg>`.
  Pick shots from contact sheets (`ffmpeg ... -vf scale=480:270,tile=4x4`); most frames are duds.

## The art made by code (built by helpers on 2026-12-12; each has a showcase scene in scenes/dev/)
- **Models** (`models.gd` API + `models_mats.gd` shaders/materials/mesh builder, `models_ground.gd`,
  `models_air.gd`, `models_soldier.gd`): `build_vehicle(id, team, camo)`, `build_soldier(cls, team, camo)`,
  `animate_vehicle(model, st, dt)`, `animate_soldier(model, st, dt)`, `set_wrecked(model)`. Each id is built
  once and kept as a PackedScene (copies share meshes). One paint shader: camo from position (six schemes:
  woodland, desert, jungle, winter, grey, black), team colour stripes, mud low down, dust, worn edges.
  Soldiers are one skinned mesh (`Skeleton` with bones Hips, Leg/Knee/Foot L/R, Spine, Aim, Recoil, Arm/
  Elbow L/R...); `Muzzle1/2` are root children that animate_soldier moves to the barrel. Ground vehicles'
  hull + wheels are one skinned `Body`; `Wheel0..N` are plain nodes copied onto bones. `TrackL/TrackR`
  scroll. About 4-22k triangles a vehicle, 5-7k a soldier. Test: `scenes/dev/models_showcase.tscn -- --perf`.
- **Effects** (`effects.gd` + `effects_gen.gd`, `shaders/fx_*`): six particle pools fed with
  `emit_particle()` (smoke 8192, trail smoke 8192, fire 2048, sparks 3072, bits 4096, debris 1024), 12 flash
  lights, 1500 track/tyre decals (laid within 220 m, fade after 150 s), 64 scorches, 192 impact marks, 16
  wrecks. Extras beyond fx_stub: `explosion(..., surface)` and `track_mark(..., surface)` colour the dust and
  marks; `biome` and `wind` properties; `stats()`. Decals skip render layers 2 and 3, so vehicle and soldier
  models are put on those layers (`vehicle.gd set_render_layer`). Test: `scenes/dev/fx_test.tscn -- --case=stress`.
- **Sound** (`autoload/sfx.gd` + `scripts/audio/`): all synthesised on worker threads at start (~0.3 s), 48
  3D voices with stealing, speed-of-sound delay past 60 m, far versions of big bangs, reverb + limiter.
  Warning tones (lock_tone, locking, missile_warning) are loops kept alive by repeated calls; `stop2d()`.
  Fast guns are merged automatically (call per round). Quit through `Settings.quit_game()` (stops sounds
  first, or Godot reports leaks). Test: `godot --headless --path . res://scenes/dev/sfx_test.tscn`
  (`-- --music-out=<folder>` writes the music layers and radio examples as .wav; the test takes ~60 s).
  Music (`scripts/audio/music.gd`, v0.5): original pieces in D minor on a "Music" bus with a hall reverb;
  menu 80 BPM 48 s loop; battle 100 BPM 38.4 s in four sample-locked layers (bed, pulse, drums, brass) in one
  AudioStreamSynchronized, mixed by `music_intensity()`; stings victory/defeat/capture duck the music (the old
  2D jingles are in another key: use the stings). Built on low-priority workers after the effects (menu ready
  ~1 s, all ~1.8 s, ~9 MB). Radio voice (`scripts/audio/radio_voice.gd`): a formant synthesiser driven by
  the text (syllables, letters spoken by name, ? rises, ! louder), 12 voices, radio band + squelch; calls
  never overlap (queue of 3), rendered on a worker ~50 ms each; `radio_stop()` when leaving a battle;
  signals radio_started / radio_finished / radio_dropped. The radio ducks the music 5 dB.
- **World look** (`look.gd`, `props*.gd`, `shaders/terrain_*`, `water_*`, `sky_*`): sky, sun, terrain and
  water materials per biome, trees, bushes, rocks, grass, buildings, flags, base props.
- **Performance:** trees, rocks and bushes are MultiMeshes per 256 m square (`terrain.gd CHUNK_M`) with a
  fade-out range: one map-wide MultiMesh is drawn whole in every shadow cascade (14 M triangles a frame).
  The 3D view renders at a lower scale with FSR on Retina screens and lower qualities
  (`battle.gd _apply_render_scale`, `--render-scale=` to test). `--probe-perf` prints frame time, draw
  calls and triangles. Measure with no other Godot copies running.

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
  `--no-fx` / `--no-models` (stand-ins, to test the game while art files are being changed), `--together`
  (with `--host`), `--ammo-test` (empties your weapons at base, prints the refill), `--leave-test` (earns
  50 coins and leaves: check the profile kept them), `--place=river|dune|x,z` (with `--drive-test`: test
  getting stuck), `--monster=N` (a Monster Hunt stage now; `--host --hunt` for a Wi-Fi one), `--probe-hud`
  (the monster HUD's lines every 4 s), `--probe-model` (where each monster's meshes and hitboxes are),
  `--shots=<dir> --shot-every=S --shot-count=N` (a series of screenshots with the HUD) with `--near-monster
  --park-dist=M --park-yaw=deg --park-pitch=rad` (parks you facing the monster with a clear view first),
  `--ditch-test=ram|stand|satchel|dive` and `--no-bots` (v0.10), `--probe-deploy=WxH`, `--probe-menu` (v0.10.2), `--drive-debug` (driving forces every second), `--probe-perf`
  (frame time, draw calls, triangles), `--render-scale=0.3..1`, `--drive-test` (drives your unit by script:
  forward, right, left, reverse, and prints speed, heading, pitch and roll every second).
- Fast headless battles: `godot --headless --fixed-fps 60 --path . -- --solo --profile=test --probe --exit-after=240`
  (4 game minutes in ~45 s). A 2-player Wi-Fi test on one Mac: a `--host --port=24690` copy in the background
  and a `--join=127.0.0.1 --port=24690` copy.
- Screenshots need a window (not `--headless`); each art helper has its own showcase scene in `scenes/dev/`.
- `tools/build_all.sh` builds every download into `builds/` (or `BUILD_DIR=...`): `WarFront-mac.zip` (via `tools/build_mac.sh`,
  universal, ad-hoc signed), `WarFront-windows.zip` (`JacobsWarFront.exe`, x86_64) and `WarFront-linux.zip`
  (`JacobsWarFront.x86_64`); the PC programs have the game packed inside (export presets "macOS", "Windows",
  "Linux"). The 4.7.2 macOS, Windows and Linux export templates are installed (from Godot's official .tpz,
  checked against its SHA512-SUMS.txt). This Mac can't run the PC programs, but it can load the game packed in
  them: `godot --headless --fixed-fps 60 --main-pack builds/windows/.../JacobsWarFront.exe -- --solo
  --profile=test --probe --exit-after=120`.
- Releases: the owner installs from GitHub Releases on the family's Macs (M3, M5) and PCs. A release carries all
  three zips. `GD.GAME_VERSION` is the app's version (bump it and the export presets' versions for every release);
  Wi-Fi checks `GD.NET_VERSION`, which changes only when the network messages change (then every computer must
  update). v0.10.1 (jet fix) kept NET_VERSION 0.10.0, so it plays with 0.10.0. INSTALL.md has the install steps per system.

## Backups
- Public GitHub repo: https://github.com/marknakasone85/Jacobs-War-Front (`origin`, branch `main`; made
  public 2026-12-13 at the owner's request). Commit after each finished, tested change and push to `origin`,
  so the Mac and GitHub match. Commits use the GitHub noreply address set in this repo's git config; end
  commit messages with the Co-Authored-By line from the system reminder.
- It is public: never commit private details (home Wi-Fi addresses, network names, the home location,
  emails, keys, profile saves). Examples in code use 192.168.1.20 / 127.0.0.1, never a real address.
  `builds/` (the exported app) is not committed.
- License: MIT (`LICENSE`, Mark A. Nakasone), like the family's other games.
