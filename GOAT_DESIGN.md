# Goat War Front: the design

Jacob's War Front, part 2. The human side stays as it is: the same soldiers, vehicles, controls, on-screen help,
map, radio, killcam and Wi-Fi play. What's new is the enemy and the story: **the goats have evolved, and they've
taken over the world.**

## The story: the Goat Uprising

One night a glowing green comet falls on a mountain farm. The goats that eat the grass around the crater start
to change. They stand up on their back legs, they learn to use tools, then they learn to use *our* tools. They
call themselves the **Horned Horde**, and their leader is **the Grand Billy**, the first goat to evolve and the
cleverest.

In a few months the Horde takes city after city: New York, London, Edinburgh, Warsaw, Moscow, Tokyo and Las
Vegas. They round up the people and keep them in pens. They make them build **giant goat statues**, which the
goats worship. Each statue glows with the comet's light, and the light makes the goats around it **evolve
further**: tougher, faster, cleverer.

You lead what's left of the human army. Take the world back, city by city: smash the statues, free the people,
destroy the goat bases, and in the end find the Grand Billy at the comet crater.

The tone is **crazy and funny**: the goats are evil, but they're goats. They wear helmets and goggles, drive
junkyard tanks with horns welded on, ride rocket packs made of fireworks, launch goats from catapults and bleat
on the radio. The human army and the battlefields keep the first game's realistic look, so the goats stand out.

## Evolution: the big new idea

The goats get stronger over the campaign and during each battle.

- **Across the campaign:** each city meets a more evolved Horde. In New York they're mostly goats on foot with
  slingshots and pitchforks, plus a few junk buggies. By Tokyo they fly goat-copters and drive heavy Ram Tanks.
  The Grand Billy's own guard at the crater has everything.
- **During a battle:** every statue still standing fills the **EVOLUTION meter** at the top of the screen. At
  each level of the meter, the goats near a statue level up (more health, better aim, faster), and their glow
  gets brighter. Destroying a statue knocks the meter back down and weakens every goat that was worshipping it.
  So the first job in any sector is: **smash the statue.**

## How a level works: push the front forward

Each city is one level, laid out as a line of **sectors** from our landing zone to the goats' headquarters.
You move across the map one sector at a time, the way a real army advances.

1. **Sector objectives** (YOUR MISSION shows them, the map marks them):
   - **Destroy the goat statue** (it takes tank shells, rockets, missiles or bombs; bullets just chip it).
   - **Free the hostages:** reach the pen, break it open (shoot the lock, drive through the fence, or hold **E**),
     and the people run to your nearest vehicle or back to our lines. Don't shoot the pen with big guns: people
     are inside.
   - **Clear the goat base:** its guns, its goats, its vehicles.
2. When a sector is **LIBERATED**, our **forward base** moves up: you can now deploy right there, with ammo and
   repairs, and the next sector opens.
3. The last sector is the **goat HQ**: a fortress with the city's biggest statue and, in later cities, a **giant
   boss goat**.
4. You lose if our lives (tickets) or the time run out. Hostages lost (shot by goats while escaping) cost stars,
   not the level.

**Stars:** each level gives up to three stars: win it, free every hostage, win quickly. Stars and coins buy
Garage upgrades like before.

## The Horned Horde (the enemy)

They're organised: squads with a leader, and they use tactics.

**Goats on foot** (evolved goats, standing up, about the size of a person):

| Goat | What it does |
|---|---|
| **Billy Grunt** | The basic goat soldier: slingshot or pitchfork. Charges in herds and headbutts. |
| **Bleater** | The squad leader: blows a goat horn that makes the squad charge together. Take it out first. |
| **Rocket Goat** | Fireworks strapped to its back: flies in arcs over walls and lands on you. |
| **Goat Gunner** | A goat with a real rifle or machine gun (they learned). |
| **Bazooka Billy** | A goat with a rocket launcher: the danger for tanks. |
| **Snatcher** | Runs off with hostages (or tries to grab your soldiers). Stop it before it gets home. |
| **Shaman Goat** | Stands by the statues and chants: makes the goats around it evolve faster. |

**Goat vehicles** (built from junk, horns welded on, goat paint):

| Vehicle | What it does |
|---|---|
| **Hay Buggy** | A fast junk buggy with a goat gunner on the back. Raids and flanks. |
| **Ram Tank** | A junkyard tank with a giant battering ram. Its gun is weak, but it rams. |
| **Goat Catapult** | Launches goats (and boulders) over walls into your lines. |
| **Goat-copter** | A wobbly gyrocopter with a goat on a machine gun. |
| **Horned Jet** | Late game: the goats steal our jets and paint horns on them. |

**Tactics:** squads flank instead of charging straight in, fall back to their statue to heal, set ambushes in
buildings, and push hostages to the back of their base. Bleaters call the charge; Snatchers try to drag hostages
away when a base is about to fall.

**Giant boss goats** (built on Monster Hunt: wind-ups, red danger circles, weak spots):

| Boss | Where | What it does |
|---|---|---|
| **Big Nanny** | London | A goat as tall as a house that headbutts tanks across the street. |
| **The Ram King** | Moscow | Armoured horns: charges in straight lines and knocks buildings down. |
| **Gruff the Mountain** | Edinburgh | Climbs the castle rock and kicks boulders down. |
| **Mecha-Billy** | Tokyo | A goat in a giant robot suit that it built itself. |
| **The Grand Billy** | the crater | The final boss: a huge glowing goat on a throne-tank, surrounded by statues. |

## The levels (cities)

Every city is generated in code like the first game's towns, with a few landmark-style buildings so it feels like
the real place (all built from simple shapes, our own versions).

| # | City | The ground | Goats there have | Boss |
|---|---|---|---|---|
| 1 | **New York** | Skyscrapers, avenues, a harbour, a park | Grunts, Bleaters, Hay Buggies | - |
| 2 | **London** | A river with bridges, a clock tower, terraced streets | + Goat Gunners, Catapults | Big Nanny |
| 3 | **Edinburgh** | A castle on a rock, steep old streets, hills | + Rocket Goats, Shamans | Gruff the Mountain |
| 4 | **Warsaw** | Wide squares, an old town, a river | + Bazooka Billies, Ram Tanks | - |
| 5 | **Moscow** | Onion-dome towers, a big square, snow | + Snatchers, more Ram Tanks | The Ram King |
| 6 | **Tokyo** | Neon streets, a tall red tower, a bay | + Goat-copters | Mecha-Billy |
| 7 | **Las Vegas** | The desert strip, neon signs, casinos | + Horned Jets, everything | - |
| 8 | **The Comet Crater** | The farm where it started, glowing green | Everything, at full evolution | The Grand Billy |

## What carries over, and what changes

- **Kept as it is:** every human soldier class and vehicle, the controls, YOUR MISSION, the map, tips and HOW TO
  boxes, gunner's sight, killcam, radio, music, the Garage, coins, Wi-Fi (playing together on the same team
  against the goats), last-ditch moves, crumbling buildings.
- **Changes:** the main menu becomes the Goat War Front menu (title, the campaign as a world map of cities). The
  enemy team is always the Horde. The radio gets goat sightings ("Goats on the roof!", "Statue destroyed! They're
  losing their glow!"). Goats bleat instead of shouting.
- **Phones and tablets:** the game is planned to run on iPhone, iPad and Android as well as Mac, Windows and
  Linux: on-screen touch controls, the Mobile renderer, and a graphics-quality setting. This comes after the goats
  work, so the game itself is built first.

## Build order

1. **Goats on foot** (the soldier rig with goat heads, horns, fur, hooves; bleats) and the **goat statue** (breaks
   apart when destroyed, the evolution glow).
2. **New York, sector by sector:** the sectors, the forward base moving up, hostage pens, goat bases; the new menu
   and the campaign map. *First playable level.*
3. **Goat vehicles** (Hay Buggy, Ram Tank, Catapult, Goat-copter).
4. **The bosses**, one by one, and the other cities.
5. **Phones:** touch controls, the Mobile renderer, graphics settings, iPhone and Android builds.
