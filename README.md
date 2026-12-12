# Jacob's War Front

A 3D battle game with tanks, helicopters, jets and soldiers. **Red against Blue**, 16 on each side: pick
your team, your soldier and almost any military vehicle, and fight over five flags on a big open map. Bots
fill every seat nobody has taken, so a battle is always full, alone or with friends on the same Wi-Fi.

Made with [Godot](https://godotengine.org) 4.7. Every model, texture and sound is made by code.

## Play

- **The app:** `tools/build_mac.sh` makes `builds/Jacobs War Front.app` (Apple chip and Intel Macs) and
  `builds/WarFront-mac.zip` to copy to another Mac. The first time, right-click the app > Open (macOS asks
  because it isn't from the App Store; on newer macOS: System Settings > Privacy & Security > Open Anyway).
- Or double-click **Play War Front.command** (the first time: right-click > Open). It needs Godot
  (`brew install --cask godot`).
- Or run `godot --path .` in this folder.

## How a battle works

- **Teams:** you choose Red or Blue when the battle starts. You can't join the team that already has more
  people: you'll be sent to the other one, to keep it fair. Bots fill the rest, 16 per team.
- **Flags A to E:** stand near a flag to capture it (more of your team there = faster). The team holding more
  flags drains the other team's tickets. Every time a soldier or vehicle is lost, its team loses a ticket.
  A team at 0 tickets loses.
- **Coins:** for kills, captures and winning. Spend them in the **Garage** on Armour, Engine and Firepower
  upgrades for each vehicle.
- **Campaign:** a tournament against six factions, each on its own home ground: Desert Scorpions, Jungle
  Vipers, Iron Bears, Sky Hawks, Steel Legion and the champions, Black Tide. Beat them all to win.

## Soldiers

| Class | Health | Armour | Speed | Weapons |
|---|---|---|---|---|
| Heavy Trooper | 250 | full body armour | slow | machine gun, anti-tank rockets |
| Rifleman | 150 | plate carrier | medium | assault rifle, grenade launcher |
| Scout Sniper | 100 | light | very fast | sniper rifle, SMG |
| Engineer | 150 | medium | medium | carbine, repair torch, guided anti-tank missiles |

## Vehicles

Main Battle Tank, Light Tank, Infantry Fighting Vehicle (swims), 8x8 Armoured Car (swims), Light Utility
Vehicle, Anti-Air Tank, Attack Helicopter, Scout Helicopter, Fighter Jet, Ground Attack Jet. Each team can
have 3 helicopters and 3 jets in the air at once.

**Realistic weapons:** rounds fly with real speeds, drop with gravity and take time to arrive, so lead moving
targets. Armour is thicker at the front; angled hits can bounce off. A tank's turret turns at its real speed:
the green circle shows where the gun points right now, the cross where you aim. Guided missiles follow your
crosshair; anti-air missiles lock on (keep the aircraft in your sights) and can be fooled by flares.

## Controls

| | |
|---|---|
| W A S D | drive, walk, fly |
| Mouse | aim (the turret, helicopter and jet follow it) |
| Left click | fire |
| Right click / Z | zoom: gunner's sight, rifle scope |
| 1 2 3, Q, mouse wheel | change weapon |
| E | get in / out of an empty vehicle of your team |
| Space / Shift | helicopter up / down; jump / sprint on foot |
| F | flares (aircraft) |
| R | reload |
| Tab | scores |
| M | big map |
| Esc | menu |

Game controllers work too (sticks, triggers fire and zoom).

## Playing together on the same Wi-Fi

Everyone needs the game on their own computer. One person presses **PLAY ON WI-FI > HOST A GAME**, picks a
map and presses **START THE BATTLE**. The others press **PLAY ON WI-FI**: the game shows up in the list
(or type the address shown on the host's screen). Friends can join a battle that's already going.
Up to 16 people.

## Files

```
scripts/data/game_data.gd   every number: vehicles, weapons, armour, classes, factions, maps, prices
scripts/battle/             the battle: map, vehicles, soldiers, ballistics, bots, camera, HUD, effects, models
scripts/menu/menu.gd        main menu, campaign, Wi-Fi lobby, garage, settings
autoload/                   settings and controls, the player's save, sounds, Wi-Fi
tools/build_mac.sh          builds the double-click Mac app
```

## License

[MIT](LICENSE): free to play, share and change.
