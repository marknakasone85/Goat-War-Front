# Jacob's War Front

![Jacob's War Front: a desert tank firing at sunset](screenshots/banner.jpg)

A 3D battle game with tanks, helicopters, jets and soldiers. **Red against Blue**, 16 on each side: pick
your team, your soldier and almost any military vehicle, and fight on a big open map: a straight fight
between two bases (Force on Force) or over five flags. Bots fill every seat nobody has taken, so a battle
is always full, alone or with friends on the same Wi-Fi.

Made with [Godot](https://godotengine.org) 4.7. Every model, texture and sound is made by code: no asset
packs, nothing downloaded.

## Screenshots

All taken in the game itself, from real battles between the bots (the HUD is hidden except in the gunner's
sight).

<table>
<tr>
<td width="50%"><img src="screenshots/tank-battle-sunset.jpg" width="100%" alt="Two tanks burning in a fireball at sunset"><br><b>Scorpion Dunes at sunset:</b> two tanks locked together in a fireball</td>
<td width="50%"><img src="screenshots/burning-tank-valley.jpg" width="100%" alt="Tanks firing in a green valley, wrecks pouring smoke"><br><b>Green Valley:</b> armour trading shots, wrecks pouring black smoke</td>
</tr>
<tr>
<td><img src="screenshots/winter-battle.jpg" width="100%" alt="Winter-camouflage tanks in a firefight in the snow"><br><b>Frozen Steppe:</b> winter-camo armour in the middle of a firefight</td>
<td><img src="screenshots/desert-fireball.jpg" width="100%" alt="A vehicle exploding in the desert"><br><b>Direct hit:</b> a vehicle goes up, and its ammunition goes with it</td>
</tr>
<tr>
<td><img src="screenshots/attack-helicopter-rockets.jpg" width="100%" alt="An attack helicopter firing rockets over a tropical island"><br><b>Black Island:</b> an attack helicopter ripple-fires its rockets</td>
<td><img src="screenshots/fighter-missiles.jpg" width="100%" alt="A fighter jet on afterburner with missile trails"><br><b>Fighter jet:</b> afterburners lit, missiles away</td>
</tr>
<tr>
<td><img src="screenshots/jet-flares-ocean.jpg" width="100%" alt="A jet dropping flares over the ocean"><br><b>Flares!</b> A jet shakes off a heat-seeking missile over the sea</td>
<td><img src="screenshots/helicopter-vs-scorchjaw.jpg" width="100%" alt="A gunship hunting a giant fire lizard in the mountains"><br><b>Monster Hunt:</b> a gunship stalks Scorchjaw through Hawk Pass</td>
</tr>
<tr>
<td><img src="screenshots/thunderback-over-tank.jpg" width="100%" alt="A giant ape towering over a tank"><br><b>Thunderback</b>, the giant ape, towers over a tank</td>
<td><img src="screenshots/thunderback-weak-spot.jpg" width="100%" alt="The giant ape's chest scar glowing as a tank fires"><br>Hit the <b>glowing scar</b> on Thunderback's chest: triple damage</td>
</tr>
<tr>
<td><img src="screenshots/scorchjaw-fire.jpg" width="100%" alt="A giant fire lizard spitting fire in the mountains"><br><b>Scorchjaw</b> spits fire, its spines glowing</td>
<td><img src="screenshots/gunner-sight.jpg" width="100%" alt="The gunner's sight on the giant ape with the target named"><br><b>Gunner's sight:</b> rangefinder, zoom, and it tells you who's a friend and who's an enemy</td>
</tr>
<tr>
<td><img src="screenshots/building-collapse.jpg" width="100%" alt="A town building collapsing in a cloud of dust"><br><b>City Assault:</b> knock out enough walls and the floor comes down</td>
<td><img src="screenshots/town-under-fire.jpg" width="100%" alt="A tall desert town building under fire"><br><b>Dune Town</b> under fire: every building has to be cleared</td>
</tr>
</table>

## Play

- **Easiest:** download the zip for your computer (`WarFront-mac.zip`, `WarFront-windows.zip` or
  `WarFront-linux.zip`) from the [Releases page](https://github.com/marknakasone85/Jacobs-War-Front/releases)
  and follow [INSTALL.md](INSTALL.md). Nothing else needs installing, and Macs, PCs and Linux computers can play
  together.
- **From the code:** `git clone https://github.com/marknakasone85/Jacobs-War-Front.git`, then double-click
  **Play War Front.command** (the first time: right-click > Open) or run `godot --path .` in the folder. Both
  need [Godot 4.7](https://godotengine.org) (`brew install --cask godot` on a Mac).
- **Building the downloads:** `tools/build_all.sh` makes all three zips in `builds/`; `tools/build_mac.sh` makes
  only the Mac app (`builds/Jacobs War Front.app` and `builds/WarFront-mac.zip`).

## How a battle works

There are two kinds of battle (pick in Quick Battle and in the Wi-Fi lobby):

- **Force on Force** (the campaign always uses it): no flags, a straight fight. Both armies start at their
  bases; every soldier or vehicle a team loses costs it one ticket (100 each), and a team at 0 loses. The
  yellow arrow points to where the fight is (the nearest enemy, or their base).
- **Capture the Flags:** the rules below.

People take less damage than bots (about half on Easy, 70% on Normal; in the campaign, gentler against the
first factions), and bots take a moment to react to a new target, so you have time to fight back.

- **Teams:** you choose Red or Blue when the battle starts. You can't join the team that already has more
  people: you'll be sent to the other one, to keep it fair. Bots fill the rest, 16 per team.
  (In a **Together vs the bots** or **Campaign together** Wi-Fi game, all people are on Blue instead.)
- **Flags A to E:** stand near a flag to capture it (more of your team there = faster). The team holding more
  flags drains the other team's tickets. Every time a soldier or vehicle is lost, its team loses a ticket.
  A team at 0 tickets loses.
- **Ammo:** your base and any flag your team holds refill ammunition (about 8 seconds from empty). Jets
  reload by flying over their base, helicopters by landing there or at a held flag.
- **Safe at base:** after you deploy, nothing can hurt you until you leave your base, fire, or 10 seconds
  pass (jets: 4 seconds).
- **Coins:** for kills, captures and winning. Spend them in the **Garage** on Armour, Engine and Firepower
  upgrades for each vehicle. Coins you earn are kept even if you leave a battle early.
- **Help on screen:** YOUR MISSION (top left) says what to do now ("TAKE FLAG C, 300 m away"); every flag
  shows in the world with its distance, the one to go for says GO HERE (and a yellow arrow points to it when
  it's behind you, plus a yellow line on the map). A box at the bottom right shows the keys for whatever
  you're in (HOW TO DRIVE / HOW TO FLY / HOW TO MOVE), and tips explain what just happened ("No damage! Hit
  the sides or back", "Hold SPACE to take off"). Press **H** to hide or show the help.
- **Friend or enemy:** your teammates have a down-arrow over them (with their name up close); enemies your team
  can see get a diamond with "!". The crosshair says FRIEND (don't shoot) or ENEMY + what it is + how far.
  YOUR MISSION says which team you're on and who to shoot. Your own team can't be hurt by your shots.
- **Killcam:** when you're destroyed, a slow-motion replay follows the shot that got you, then the camera
  zooms in on whoever fired it ("DESTROYED BY Viper: ENEMY Main Battle Tank, 120mm Gun, from 840 m").
  Space or a click skips it. (On your own the whole battle slows down for the replay; on Wi-Fi only your view.)
- **Team radio:** your team talks on the radio by itself about what's happening ("Enemy tank spotted near
  flag C!", "I'm hit!", "Flag B is ours!", "Missile! Popping flares!"), shown in the RADIO box above the map
  with a crackly radio voice. **Music** follows the battle: quiet and tense when nothing's happening, drums
  when the fighting is close. The music volume is in Settings and the Esc menu.
- **How each weapon works:** under the weapon list, a line says how the weapon you've picked works ("GUIDED:
  fire, then keep your crosshair on the target until the missile hits") and what it's good against. The
  **WEAPONS GUIDE** (main menu, and in battle from the Esc menu) explains every weapon of every soldier and
  vehicle.
- **Gunner's sight:** press **Q** (or right click) to look through the optics of a tank, armoured vehicle or
  helicopter, and again to leave; **Z** zooms x3 / x6 / x10. It shows the range to the target, whether the gun
  is ready, and what's in the crosshair ("TARGET: ENEMY MAIN BATTLE TANK"). On foot, Q is the scope.
- **Stuck?** Vehicles get an extra shove when they're pushing but not moving, and if you're still stuck a box
  pops up: press **U** to get unstuck (it puts you back on open ground nearby, upright). Vehicles drive
  over sandbags and tank traps (soldiers can still hide behind them).
- **Campaign:** a tournament against six factions, each on its own home ground: Desert Scorpions, Jungle
  Vipers, Iron Bears, Sky Hawks, Steel Legion and the champions, Black Tide. Beat them all to win.

## City Assault

A third kind of battle (Quick Battle or the Wi-Fi lobby, **CITY ASSAULT**): your whole army, people and bots
all on Blue, storms a town: **Dune Town** in the desert or **Valley Town** in the green hills. The enemy hides
in the buildings (at the windows and on the roofs) and has tanks in the streets, and they don't come back:
destroy every one of them to win, before your 120 lives or 25 minutes run out.

- Red markers over the buildings show where enemies are hiding and how many; the nearest says NEXT, and a
  building turns CLEAR when its last defender is gone.
- **Buildings crumble:** tank shells, rockets, missiles and bombs knock holes in the walls, and a floor that
  loses its walls comes crashing down, with the enemies inside. Bullets don't hurt buildings.
- **Animals:** camels, donkeys, goats, chickens and cows wander the town and run away from the fighting.
  They're never targets: shots go straight through them.

## Monster Hunt

A second campaign (main menu **MONSTER HUNT**, or **MONSTER HUNT TOGETHER** in the Wi-Fi lobby): your whole
army, people and bots all on Blue, against our own giant monsters, one map each:

1. **Thunderback**, the Giant Ape (Green Valley): throws boulders and leaps onto tanks.
2. **Scorchjaw**, the Fire Lizard (Hawk Pass): breathes fire 90 m ahead, swipes with its tail.
3. **The Burrower**, the Sand Worm (Scorpion Dunes): swims under the sand and bursts up under you.
4. **Duskwing**, the Giant Moth (Viper Swamp): flies, drops glowing dust, dives; lands now and then to rest.
5. **Old Granite**, the Rock Giant (Frozen Steppe): bullets bounce off; quakes that throw tanks around.
6. **Fire and Wings** (Black Island): Scorchjaw and Duskwing together.

Each monster has one big health bar at the top of the screen and a **glowing weak spot** that takes triple
damage (WEAK SPOT x3! by the crosshair). Its attacks wind up first: a **red circle on the ground** shows where
it will land and DODGE! tells you to get out. Every soldier or vehicle we lose costs a life (80-110 per
stage); bring the monster down before they run out. HOW TO BEAT IT for each monster is on the Monster Hunt
page and the deploy screen. The first time you beat a stage you win its prize coins.

## Soldiers

| Class | Health | Armour | Speed | Weapons |
|---|---|---|---|---|
| Heavy Trooper | 250 | full body armour | slow | machine gun, anti-tank rockets |
| Rifleman | 150 | plate carrier | medium | assault rifle, grenade launcher |
| Scout Sniper | 100 | light | very fast | sniper rifle, SMG |
| Engineer | 150 | medium | medium | carbine, repair torch, guided anti-tank missiles, satchel charges |

## Vehicles

Main Battle Tank, Light Tank, Infantry Fighting Vehicle (swims), 8x8 Armoured Car (swims), Light Utility
Vehicle, Anti-Air Tank, Attack Helicopter, Scout Helicopter, Fighter Jet, Ground Attack Jet. Each team can
have 3 helicopters and 3 jets in the air at once.

**Realistic weapons:** rounds fly with real speeds, drop with gravity and take time to arrive, so lead moving
targets. Armour is thicker at the front; angled hits can bounce off. A tank's turret turns at its real speed:
the green circle shows where the gun points right now, the cross where you aim. Guided missiles follow your
crosshair; anti-air missiles lock on (keep the aircraft in your sights) and can be fooled by flares.

## Last-ditch moves

For when nothing else works. They're never the best way to win, but sometimes they turn a fight.

- **Ramming:** drive into an enemy vehicle fast. The heavier one wins: a tank at full speed crushes a jeep
  and hardly feels it, but two tanks hitting head-on both get badly hurt. Ramming hurts you too.
- **Last stand:** when your tank, armoured car or anti-air tank is badly damaged (red health), hold **B** for
  2 seconds. It sets off its own ammunition and badly hurts enemies close by. It costs your vehicle and a
  ticket, so only do it when you're surrounded. Let go of B to cancel.
- **Satchel charge** (Engineer, weapon 4): click to throw it about 20 m. It sticks to vehicles and walls. Run
  back at least 9 m, then click again (or press **B**) to set it off. One destroys a light tank or an armoured
  car; a main battle tank needs two. Set it off too close and you're caught in the blast.
- **Exploding wrecks:** a destroyed vehicle blows up a moment later and hurts enemies right next to it.
  Don't park next to a burning wreck.

## Controls

| | |
|---|---|
| W A S D | drive, walk, fly |
| Mouse | aim (the turret, helicopter and jet follow it) |
| Left click | fire |
| Q or right click | gunner's sight / rifle scope on and off (a press, not a hold: easy on a trackpad) |
| Z | zoom the sight: x3, x6, x10 |
| 1 2 3 (4), mouse wheel | change weapon |
| E | get in / out of an empty vehicle of your team |
| Space / Shift | helicopter up / down; jump / sprint on foot |
| F | flares (aircraft) |
| R | reload |
| B | hold for a last stand (badly damaged vehicle); set off your satchel charge (Engineer) |
| Tab | scores |
| H | hide / show the help and tips |
| U | get unstuck |
| M | big map |
| Esc | menu |

Game controllers work too (sticks, triggers fire and zoom).

## Playing together on the same Wi-Fi

Everyone needs the game on their own computer, **the same version** (it's on the title screen). One person
presses **PLAY ON WI-FI > HOST A GAME**, picks a battle type, a map and the bots' skill, and presses
**START THE BATTLE**:

- **Red vs Blue:** people split into fair teams (nobody can join the team with more people).
- **Together vs the bots:** all people on Blue, against a team of Red bots.
- **Campaign together:** everyone fights the host's next campaign faction; each player's own campaign moves on
  when it's their next faction too.
 The others press **PLAY ON WI-FI**: the game shows up in the list
(or type the address shown on the host's screen). Friends can join a battle that's already going.
Up to 16 people.

## Files

```
scripts/data/game_data.gd   every number: vehicles, weapons, armour, classes, factions, maps, prices
scripts/battle/             the battle: map, vehicles, soldiers, ballistics, bots, camera, HUD, effects, models
scripts/menu/menu.gd        main menu, campaign, Wi-Fi lobby, garage, settings
autoload/                   settings and controls, the player's save, sounds, Wi-Fi
tools/build_mac.sh          builds the double-click Mac app
screenshots/                the pictures on this page (scripts/dev/cine.gd films them)
```

## License

[MIT](LICENSE): free to play, share and change.
