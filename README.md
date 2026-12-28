# Goat War Front

![Goat War Front: our army faces the Horned Horde and their glowing goat statue](screenshots/goat/home-screen.jpg)

**Jacob's War Front, part 2.** One night a glowing comet fell on a mountain farm. The goats that ate the glowing
grass stood up on two legs, learned to use tools, then learned to use *ours*. Now the **Horned Horde** holds city
after city: they keep the people in pens, make them build giant goat statues, and while a statue stands, the goats
around it **evolve**. Lead what's left of the army and take the world back.

**It started with real goats headbutting kids at a farm, for no reason at all.** So the kids (8 years old) dreamed up this
game, and their family built it. It's free: no ads, no accounts, nothing to buy.

[![Watch the trailer: goats headbutted my kids, so we made a game](screenshots/goat/trailer.jpg)](https://youtu.be/BJgwqv6CE5M)

**[Watch the trailer](https://youtu.be/BJgwqv6CE5M)** (1 minute), **[see how it plays](https://youtu.be/VlrKS6pfS8E)** (6 minutes),
**[see how we made it](https://youtu.be/9yqJFTmM-5M)** (4 minutes) or **[download the game](https://github.com/marknakasone85/Goat-War-Front/releases/latest)**.

Tanks, helicopters, jets and soldiers against cartoon-evil goats: Billy Grunts with slingshots and cooking-pot
helmets, Goat Gunners, Bazooka Billies and Bleaters with war horns. Play alone or together on the same Wi-Fi.
Every model and texture and nearly every sound is made by code with [Godot](https://godotengine.org) 4.8: no asset
packs. The one exception: the bleats are real goats (public-domain recordings).

<table>
<tr>
<td width="50%"><img src="screenshots/goat/goat-squad.jpg" width="100%" alt="Goat soldiers with glowing green eyes"><br><b>The Horned Horde:</b> Bazooka Billy, the Goat Gunner and a Bleater</td>
<td width="50%"><img src="screenshots/goat/goat-statues.jpg" width="100%" alt="Giant goat statues on glowing pedestals"><br><b>Goat statues:</b> while they stand, the goats evolve. Smash them!</td>
</tr>
<tr>
<td><img src="screenshots/goat/sector-push.jpg" width="100%" alt="A tank advancing on a goat statue"><br><b>Sector by sector:</b> the evolution bar, the sectors to take, GO HERE</td>
<td><img src="screenshots/goat/hostage-pen.jpg" width="100%" alt="A hostage pen guarded by goats"><br><b>Free the hostages:</b> take out the guards, stand by the pen</td>
</tr>
<tr>
<td><img src="screenshots/goat/ammo-airdrop.jpg" width="100%" alt="A green-beamed ammo airdrop"><br><b>Ammo airdrops:</b> press G and a crate comes down by parachute</td>
<td><img src="screenshots/goat/goat-war-page.jpg" width="100%" alt="The Goat War campaign page"><br><b>The campaign:</b> from Green Valley to the Comet Crater</td>
</tr>
</table>

## Play

- **Easiest:** download the zip for your computer (`GoatWarFront-mac.zip`, `GoatWarFront-windows.zip` or
  `GoatWarFront-linux.zip`) from the [Releases page](https://github.com/marknakasone85/Goat-War-Front/releases)
  and follow [INSTALL.md](INSTALL.md). Macs, PCs and Linux computers can play together.
- **From the code:** `git clone https://github.com/marknakasone85/Goat-War-Front.git`, then double-click
  **Play War Front.command** (the first time: right-click > Open) or run `godot --path .` in the folder. Both need
  [Godot 4.8](https://godotengine.org) (`brew install --cask godot` on a Mac).
- **Building the downloads:** `tools/build_all.sh` makes all three zips in `builds/`.

## Goat War

Main menu **GOAT WAR**. The first time you press PLAY, a short opening (about 50 seconds, SPACE skips it) tells **how it all began**: three
kids, three ice creams, and the goats nobody was watching. **WATCH THE STORY** on the Goat War page shows it again, and
friends waiting in the Wi-Fi lobby can watch it too.

Each level is a line of **sectors** from our landing zone to the goats' HQ:

- **Smash the goat statue** with tank shells, rockets, missiles or bombs (bullets bounce off). While it stands, the
  green **EVOLUTION** bar fills and the goats get tougher and hit harder; a statue down knocks it back.
- **Free the hostages:** take out the goats guarding the pen (they bonk the prisoners on the head!), then stand next
  to it with no goat close by. The people run to our lines.
- Statue down and hostages free = **sector liberated**: the goats' flag comes down, ours goes up, you can deploy
  there, and the goats fall back to their next statue. Liberate their HQ to win.
- **The goats fight like goats:** Billy Grunts charge and headbutt, Gunners pin you down, a Bleater's war horn sends
  the whole squad charging, and hurt goats run back to their statue. You'll hear them coming: *BAAAAH!*
- **Ammo:** your base, sectors you hold, your armoured cars and IFVs refill you, and **G** calls an ammo airdrop.
  When you're low the screen says where to go, with a green marker.

Fourteen levels around the world, each a different kind of fight and climate:

| # | Level | Where | The fight |
|---|---|---|---|
| 1 | The Farm Where It Began | Comet Farm | First battle: a gentle start where the comet fell |
| 2 | Operation Pitchfork | Green Valley | Combined arms (it started on a farm, with goats headbutting kids) |
| 3 | Dune Stampede | Scorpion Dunes | Tank battle against the goats' stolen tanks |
| 4 | Hawk Pass Airstrike | Hawk Pass | Air assault; their anti-air fires back |
| 5 | Downtown Goat York | New York | City fight: goats at every window, crumbling towers |
| 6 | Fog over London | London | City fight in the old streets |
| 7 | Highland Ambush | the Scottish Highlands | Mountain assault: goats hold the high ground |
| 8 | Jungle Patrol | the Amazon | Rivers and jungle: swim the armoured cars across |
| 9 | Shadow of the Pyramids | Cairo | **The traitors**: the Horned Brotherhood, people who sided with the goats |
| 10 | Arctic Station | the Arctic | Tank battle on the ice |
| 11 | Winter Siege | Moscow | City fight in the snow |
| 12 | Bay Landing | Tokyo Bay | Coastal assault: air power, then the streets |
| 13 | Neon Showdown | Las Vegas | City fight and air war: the goats fly stolen jets |
| 14 | The Comet Crater | where it all began | The final battle: the whole Horde, fully evolved |

The goats sound like goats: real public-domain recordings ([sounds/goats/CREDITS.md](sounds/goats/CREDITS.md)).
The radio speaks real English with your computer's own voices ("Contact front! Goats, 150 meters!").
The plan for what comes next is in [GOAT_DESIGN.md](GOAT_DESIGN.md).

Everything from part 1 is still here: Quick Battle, the faction campaign, Monster Hunt, City Assault, the Garage and
Wi-Fi play. Part 2 doesn't play over Wi-Fi with part 1 (everybody needs the same version).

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
- **Steady guns:** your turret keeps up with where you look and stays there while you drive over bumps, tilt or fly
  past, and the sight holds the spot you're looking at. The small ring shows where the round will land: green = on it.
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
- **Last stand:** in a tank, car or helicopter, get close to the enemy, press **B** (ARMED!), then press **B**
  again. It blows itself up and badly hurts every enemy inside the red ring. Wait 8 seconds to cancel.
- **Attack dive:** a jet's autopilot pulls it up 30 m above the ground. Press **B** to switch the autopilot off
  and fly into the target; press **B** again to switch it back on.
- Both cost your vehicle and one of your team's lives. One for one doesn't win a battle: go for a group, a barn
  or a statue, or save it for when you're ahead.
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
| Up / down arrows | in a jet: nose up (climb) / nose down (dive). W and S are the throttle: a slow jet turns quickest |
| Left / right arrows | in a jet: a hard, banked turn (A and D too). The fighter turns tightest, then the ground attack jet; the gunship is the slowest |
| F | flares (aircraft) |
| R | reload |
| B, then B | get close and blow up (tanks, cars, helicopters); in a jet: autopilot off for an attack dive, and on again |
| B | set off your satchel charge (Engineer) |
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
(or type the address shown on the host's screen). Their PLAY ON WI-FI button turns green when it sees the game; they press JOIN. No code, nothing to type.

New to flying? **GOAT WAR > FLIGHT SCHOOL** is a battle with no enemies: practise the jets and helicopters on empty targets. Friends can join a battle that's already going.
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

[MIT](LICENSE): free to play, share and change. Made with [Godot Engine](https://godotengine.org); its licence and everybody
else's are in the game under **SETTINGS > CREDITS AND LICENCES**. The goat sounds are
["Herd of goats bleating"](https://commons.wikimedia.org/wiki/File:Herd_of_goats_bleating.ogg) by stephan (public domain).
