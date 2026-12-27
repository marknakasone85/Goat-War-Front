# Installing Goat War Front

There's a download for **Mac**, **Windows PC** and **Linux**, all on the
[Releases page](https://github.com/marknakasone85/Goat-War-Front/releases) under **Assets**. Nothing else
needs installing. Macs, PCs and Linux computers can play together on the same Wi-Fi.

## On a Mac (Apple chip or Intel)

1. Open the [Releases page](https://github.com/marknakasone85/Goat-War-Front/releases) and, under **Assets**,
   download **GoatWarFront-mac.zip**. Nothing else needs installing.
2. Double-click the zip to unzip it, then drag **Goat War Front** into your **Applications** folder.
3. The first time you open it, macOS blocks it, because it isn't from the App Store:
   - Press **Done**, open **System Settings > Privacy & Security**, scroll down and press **Open Anyway**.
   - On older macOS you can instead right-click the app and choose **Open**.

## On a Windows PC (64-bit Windows 10 or 11)

1. Download **GoatWarFront-windows.zip**, right-click it and choose **Extract All** (don't run the game from inside
   the zip).
2. Open the **Goat War Front** folder and double-click **GoatWarFront.exe**.
3. The first time, Windows says **"Windows protected your PC"**, because the game isn't from a big company.
   Press **More info**, then **Run anyway**.
4. When Windows Firewall asks, tick **Private networks** and press **Allow**. That's what lets friends on your
   Wi-Fi find your game.

It needs a graphics card from about the last eight years (Vulkan or DirectX 12); updating the graphics driver
helps if it won't start. On a slower laptop, lower the quality in **SETTINGS**.

## On Linux (64-bit)

1. Download **GoatWarFront-linux.zip** and unzip it.
2. Run **GoatWarFront.x86_64** in the **Goat War Front** folder (double-click it, or `./GoatWarFront.x86_64`
   in a terminal). If it won't start, make it runnable with `chmod +x GoatWarFront.x86_64`.
3. It needs Vulkan graphics drivers (most Linux systems have them). If your firewall is on, let the game in:
   `sudo ufw allow 24680:24681/udp`.

## The source code

The green **Code > Download ZIP** button gives you the source code instead, which needs
[Godot 4.8](https://godotengine.org) to run.

## Playing together on the same Wi-Fi

- Every computer needs the **same version** (shown on the title screen). When a new version comes out,
  update every computer.
- The host presses **PLAY ON WI-FI > HOST A GAME**. If the computer asks whether to accept incoming network
  connections, press **Allow** (on a PC: tick **Private networks**, then **Allow**).
- Everyone else presses **PLAY ON WI-FI**. If macOS asks to find devices on your local network, press
  **Allow**. The game shows up in the list, or you can type the address shown on the host's screen.
- **Not showing up?** Check that everyone is on the same Wi-Fi (not a guest network), then check
  **System Settings > Privacy & Security > Local Network**: it should be switched on for Goat War Front.
  If the host said **Don't Allow** to incoming connections, change it in
  **System Settings > Network > Firewall > Options**.
  On a PC, also check that the Wi-Fi is set to **Private network** (Settings > Network & internet > Wi-Fi >
  your network): Windows hides games on a **Public** network.

## Updating

Download the new zip and unzip it. On a Mac, drag the app into **Applications** again, replacing the old copy;
on a PC or Linux, replace the old folder. Your coins, upgrades and campaign progress are kept: they're saved
separately from the game.

## Playing safely on your home Wi-Fi

- The game only talks to computers on your own network, and only while someone is hosting or looking for a game.
  It sends a player name (it starts as "Soldier"; any nickname is fine, it doesn't need a real name) and nothing
  else about you or your computer. Nothing from the network is ever saved except the coins you win.
- **Never set up port forwarding** for ports 24680 or 24681 on your router: the game is for the home network only.
- Anyone on the same Wi-Fi can see and join a hosted game (no code since 2.1.3: it was too fiddly for kids). Nobody outside your Wi-Fi can. So play on your family network, not a café's.

## GETTING THE GAME READY

The first time you open the game (and sometimes after a new version), it spends a minute or two getting its graphics
ready for your computer, with a bar that moves in little jumps. Let it finish: after that, battles start quickly. It
does the same once when you pick another graphics setting.
