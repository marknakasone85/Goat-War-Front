# Goat War Front: improvement plan

Based on a read of v2.1.6 on 25 December 2026. The code and screenshots were reviewed, but the game was not run.
Items marked **(guess)** need measuring before anyone relies on them.
Checked against the code on 25 December 2026: corrections are marked **Checked:**.

## How to use this plan

1. Read `CLAUDE.md`, `GOAT_DESIGN.md`, this file and everything in `feedback/` (if it exists).
2. Do **one phase at a time**. Stop at the end of each phase and wait for the owner's approval. **Checked:** this project
   commits to `main` and releases from it. Small tested changes stay on `main`; use a branch for anything bigger.
3. For every change, show before and after screenshots and benchmark numbers, and run `tools/check_build.sh`.
4. Revert anything that is neither faster nor clearly better.
5. Add no new levels, vehicles or weapons until this plan is finished.
6. Check the docs for the installed Godot version (4.8) before using a rendering API.

## Rules that always apply

### Gameplay comes before graphics

**Graphics settings must never change what a player can see, hit or identify.**

- Do not touch hitboxes, ballistics, bot vision, spotting or Wi-Fi sync for the sake of graphics.
- Players zoom to 3x, 6x and 10x (**Checked:** really 3.4x, 6.9x and 11.4x) and shoot across the map. The 120 mm gun has a 2,500 m range and enemies are marked
  out to 1,600 m in plain sight (and anywhere within 400 m of a teammate). At 10x, a tank 1,000 m away looks as big as one at 100 m.
- Base every detail level and cutoff on **apparent size** (distance divided by current zoom), never distance alone.
- Add **no extra haze inside the battle area**. Only scenery beyond it may get more.
- Fog, grass and smoke must not hide an enemy on one setting but not another.
- **Checked:** the settings broke this rule in 2.1.6 (near fog, smoke, snow, bushes). Fixed in 2.1.7; `fair_test` measures it.
- The thermal sight (Phase 4B) is the one planned exception to "graphics never change what you see": it is a game
  feature, and works the same on every setting.

### Do not change without asking

Owner: edit this list.

- Tank handling and long-range shooting
- Explosions, fire and smoke style
- The silly, kid-friendly tone
- The human side (soldiers and vehicles)

### Target machines

Starting goals, not measured results.

| Machine | Setting | Goal |
|---|---|---|
| Basic laptop, integrated Intel or AMD graphics, 8-16 GB | Low, 1080p window | Steady 30 fps |
| M1 or M2 MacBook Air | Medium (new) | 45-60 fps |
| M3 and M5 MacBook Air | High | 60 fps |
| Gaming laptop, RTX 3050-4060 class | High or Ultra | 60 fps or more |

The M3 Air is the main test machine. Any visual change costing more than 1 ms per frame there goes on High or Ultra
only. Do not tune on the A6000 workstation. Test at least one ordinary Windows laptop.

---

## Phase 1: Wi-Fi joining

2.1.6 did not confirm why a second Mac can see a game but not join it. The suspect is macOS's Local Network permission.

**Checked:** the code side is done in 2.1.6 (both Macs log every try, the joining Mac says how to switch Local Network on,
the tests press a child's buttons). The two Macs did connect on 21 December after the game was reopened on both. Still
open: proof on the two real Macs, and whether Tailscale matters (the message says to switch off any VPN, but the owner's
games have worked with it on). Logs hold home network addresses: only ever in `feedback/`, which git ignores.

- [x] **First launch after an install** (2.1.9: scripts/menu/get_ready.gd)**:** the first battle can take over a minute to appear (macOS compiles the shaders; 67 s
      measured on the M3 Air with 2.1.6) and the window looks frozen. A host stuck there can't answer a friend. Not proven to
      be the joining problem, but both show up right after installing. Get the shaders ready in the menu, with a message.
- [ ] Reproduce it on two Macs and collect the logs from both.
- [ ] Confirm or rule out the permission before changing code.
- [ ] Fix the confirmed cause. If it is the permission, tell the player in plain words how to turn it on.
- [ ] Test by pressing the same buttons a child would press.

**Done when:** a second Mac joins and deploys five times in a row.

## Phase 2: Measure before changing anything

- [ ] **`--benchmark`**: a fixed 90-second run with the same seed and camera path through a forest, a city, a 32-unit
      battle and heavy smoke. Save JSON with average fps, 1% low, CPU and GPU ms, draw calls, triangles, memory, chip
      and settings. **Checked:** maps are seeded but battles are not, so bots and spawns need a fixed seed first. Build on
      `look_test --perf`, `models_showcase --perf`, `fx_test` and `cine.gd`.
- [ ] **`--long-shot-test`**: a tank at 300, 800, 1,200 and 1,600 m, front and side on, in every biome plus London and
      Moscow. Take screenshots at 3x, 6x and 10x on every quality setting.
- [ ] Check that identical shots hit the same spot on every setting.
- [ ] Turn off each expensive effect one at a time and rank them by GPU ms saved. **Begun (2.1.7, `look_test --ab`), High on
      the M3 Air:** shadows 3.5, MSAA 3.5 (now off on High), SSAO 2.4, SMAA 1.0, glow 0.8, near fog 0.7 (now gone).
- [ ] Run for 15 minutes on a fanless MacBook Air and compare the first and last minute. Repeat on battery.

**Done when:** the "before" numbers and pictures are saved. Every later phase is compared with them.

## Phase 3: Quick wins

- [ ] **Mac default.** Every Mac starts on High since 2.1.7 (it was Ultra, about 25 fps in a battle on the M3 Air, less when it's hot). Use Medium for base M1 and M2 chips and
      High for M3 and later (the table above), and keep any setting the player has already saved.
- [ ] **Medium setting** between Low and High, without breaking saved settings (0 low, 1 high, 2 ultra today). Use the
      Phase 2 ranking to choose what goes in it.
- [x] **Frame cap:** 30, 60 or unlimited (2.1.7; unlimited is the default, as before). **Checked:** vsync already holds a 60 Hz screen to 60.
- [ ] **Background limit:** about 10 fps when the window loses focus, in solo games only. Never slow a Wi-Fi game.
- [x] **Low frame rate tip**, shown once: "Close your browser and video calls for a smoother game."
- [ ] **Missing options:** key remapping and HUD size. (Fullscreen: done in 2.1.7.)
- [ ] **HUD clutter** in `scripts/battle/hud.gd`:
  - Show the ENEMY label only on the nearest enemy; the crosshair names its target. (Done in 2.1.7.)
  - Use small unlabelled markers for the others. **Checked:** hiding all but the 5 nearest changes what a player can
    identify, so ask the owner first.
  - Merge clusters into one marker with a count. (Done in 2.1.7, on foot and beyond 80 m.)
  - Never draw markers over panels, and fade them near the crosshair.
  - Shrink the bottom panel once the player knows a weapon. **Checked:** it holds HOW IT WORKS, which the owner asked
    for, and the kill count. Keep GO HERE obvious for kids.
  - Compare screenshots at the hostage pen.

**Done when:** the hostage-pen goats are easy to see and a new player still knows where to go.

## Phase 4: Ground, fog, grass and zoom

- [ ] **Zoom first.** While a sight or scope is up:
  - use full vehicle models and animation (**Checked:** always the case today)
  - longer shadows (**Checked:** they end at 320-500 m on every setting, so this is new work)
  - keep render scale at 0.85 or higher (**Checked:** Retina Macs draw at 0.6-0.8 everywhere, so this is new work and costs
    about twice the pixels on Low)
  - hide nearby grass and mist
  - switch without a stutter
- [x] **Trees:** the flat cut-outs switch by distance alone (from about 120 m on Low). Make them respect zoom. (2.1.7)
- [ ] **Ground shader:** `terrain_material()` has no quality setting, so Low runs the full `terrain_ground.gdshader`.
      On Low, use fewer noise layers and no triplanar detail beyond 60 m (apparent distance).
- [ ] **Mountains:** haze the scenery beyond the battle area to hide the smooth clay look.
- [ ] **Mist:** a few soft sheets as scenery, below hull height, faded out in the sight. `fog_height_density` is 0 in
      every biome; only use it if the long-shot test still passes.
- [x] **Volumetric fog:** removed in 2.1.7: it added little and broke the gameplay rule.
- [ ] **Grass:** it is one clump every 2.2 m on all settings. Make it denser within 25 m, with varied clumps and no
      straight edges, blending into the ground colour beyond. Scale it by quality.
- [ ] **Cheap depth:** darken building bases, corners and tree undersides through vertex colours.

**Done when:** it is faster on Low, looks better in screenshots, and every long-shot picture is at least as clear.

## Phase 4B: Thermal sight

A "HEAT VIEW" in the gunner's sight that sees through smoke. Nothing like it exists today. Bots and enemy markers
already ignore smoke (`bot.gd` never mentions it; `_update_spotted()` only checks terrain and trees), so smoke mostly
blinds the human player.

**How it plays**

- [ ] First version: helicopters and the gunship. Add tanks once it feels right. Not on foot or in fighter jets.
- [ ] One key switches it on and off, only while the sight is up. T and D-pad right are free in `BINDINGS`; check for
      other uses. Show the key in the sight and the help box.
- [ ] White-hot greyscale. Living soldiers and goats, running engines and fresh wrecks are bright; ground, trees and
      buildings are dark. Wrecks cool down over about a minute.
- [ ] It sees through smoke, dust, mist and haze. It does **not** see through hills, buildings or trees.
- [ ] Fires and explosions show as bright blobs that can still hide a target.
- [ ] Keep friend and enemy marks: greyscale loses the team colours. Keep the tank's shape clear enough to tell front
      from side.
- [ ] It changes the view only. No change to damage, range, lock-on, spotting or bots, and nothing sent over Wi-Fi.
- [ ] Same picture and same reach on every quality setting.

**How to build it cheaply**

- [ ] Put smoke, dust and mist on their own render layer and leave that layer out of the camera's cull mask in heat view.
      Not drawing smoke should also save GPU time **(guess)**. Keep fire visible.
- [ ] Turn off volumetric fog and distance haze in heat view, and restore both exactly on leaving.
- [ ] Give the shared vehicle and soldier materials a heat value, switched by one global shader setting. Do not swap
      materials one unit at a time.
- [ ] One simple full-screen pass under the HUD for greyscale, slight grain and contrast. No second camera.
- [ ] Clear it on death, leaving the vehicle, the killcam, the pause menu and the end screen.

**Tests**

- [ ] `--thermal-test`: a tank and a goat squad behind thick smoke at 300, 800 and 1,200 m, in normal and heat view, on
      every setting, in the desert, snow and London.
- [ ] A target behind a hill or building stays hidden.
- [ ] Heat view is no slower than the normal sight in heavy smoke.
- [ ] Is it still worth using the normal view? If players never switch back, narrow heat view or make it grainier.

## Phase 5: One great goat

Rebuild **only the Goat Gunner**. Leave the others until the owner approves it.

- [ ] Rigged Blender model: goat proportions, digitigrade legs, barrel chest, long muzzle, horizontal pupils.
- [ ] Layered fur cards up close, with normal and roughness maps. One shared material.
- [ ] Two or three detail levels, chosen by apparent size.
- [ ] Keep the skeleton interface, hitboxes and network codes. **Checked:** goats are moved by code on the people's leg bones,
      so digitigrade legs need new animation code or a mesh that fakes them. Decide which first.
- [ ] Give it a clear outline, its own sound, and a visible warning before it attacks.
- [ ] Show old and new side by side at 3, 15 and 60 m, with frame time for 16 on screen.

This breaks the "everything is made by code" rule on purpose. Update the README when it ships.

## Phase 6: Only if the benchmark says so

- [ ] **Auto quality:** a short first-launch test, then a render scale between 0.6 and 1.0 (never below 0.85 in a sight).
- [ ] **Smoke:** scale particle pools by quality. **Checked:** puff counts already scale (55 / 80 / 100%). Larger puffs cost
      as much to draw as more puffs, so keep the size and make each puff denser.
- [ ] **Shadows:** a shorter distance on Low in the normal view only, with soft blobs under distant units.
- [ ] **Cities:** add occluders to large buildings. **Remove a building's occluder the moment it collapses**, or it will
      hide the tanks behind it.
- [ ] **Distant soldiers and vehicles:** simpler models by apparent size. Never slow vehicle animation, or anything
      in a sight.
- [ ] **MetalFX** on Macs, compared with the current FSR 1.
- [ ] **Mobile renderer** on Low: report speed and what breaks. Do not switch without asking.
- [ ] **SDFGI** on Ultra only **(guess)**.

## Phase 7: Play and polish

- [ ] **First five minutes:** in a tank and smashing a statue within about 60 seconds, learning one control at a time.
- [ ] **Surprises inside existing levels:** a goat ambush, a runaway hostage truck, a statue that wakes up.
- [ ] Make the other goat types easy to tell apart by outline and sound.
- [ ] Repeat the playtest with the same players and compare notes.

## Housekeeping

Do these between phases, on their own branches.

- [x] The README says thirteen levels but lists 14. It also says every bleat is made by code, but real recordings are used.
- [ ] `CLAUDE.md` is about 72 KB. Move the version history to `CHANGELOG_DEV.md` and keep only rules and current facts.
- [ ] `battle.gd` is over 4,000 lines. Split it into smaller files with no change in behaviour. **Checked:** leave every `@rpc`
      function where it is: moving one stops older versions joining.
- [ ] Scan the full Git history for keys and private details. Only the current files have had a quick check.
- [x] Add `feedback/` to `.gitignore`. This repo is public.

---

## What the owner provides

Put these in `feedback/`, with no children's names or faces.

- **Playtest notes:** watch 2-3 kids for 15 minutes without helping. Note where they got stuck, laughed and stopped.
- **Screenshots**, each with one specific comment.
- **2-3 reference images** each for goats, grass and mountains.
- **Logs from both Macs** after a failed Wi-Fi join.
- **A final check by hand** after Phases 4 and 6: take a tank on Low, zoom to 10x and hit something across the map. If it
  feels worse than before, undo the change, whatever the frame rate says.

## First message to paste into the session

> Read CLAUDE.md, GOAT_DESIGN.md, IMPROVEMENT_PLAN.md and everything in feedback/ if it exists. Don't write code yet.
> Check the plan's claims against the current code and tell me anything that is wrong, out of date or already done.
> Then tell me how you'll do Phase 1, what you need from me, and how we'll know it worked. Stop there and wait.
