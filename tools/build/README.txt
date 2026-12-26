Magiam fac - test build
=======================

Thanks for testing! This is an early build: things will be missing, rough or broken, and that is what
I want to hear about.


Starting the game
-----------------
1. Unzip the whole folder somewhere (the game needs the .dll files next to it).
2. Double-click "Magiam fac.exe".
3. Windows may say "Windows protected your PC", because the game isn't signed.
   Click "More info", then "Run anyway".


Controls
--------
Press F1 in the game, or "Controls" on the main menu or the pause menu (Esc), for the full list.

  A / D           walk              Space        jump
  Left mouse      cast a spell      Right mouse  place a block
  1-0 or wheel    hotbar            Shift + 1-0  pick a spell
  C               spell editor      B            grimoire (your runes)
  Tab             inventory         E            use chests and stations
  M               map               Esc          pause menu (save, load, quit)

You start knowing three runes: Bullet, Damage and Dig. Open the spell editor (C) and draw them to
write spells. Dig is how you mine blocks.


Playing together
----------------
"Multiplayer" on the main menu: one player hosts one of their worlds, the others join by the host's
address. On the same home network that is the host's local address (like 192.168.1.20).

Over the internet, the game asks the host's router to open the port by itself. The chat says whether
it worked, and holding O shows the host the address to give friends. If it didn't work, turn on UPnP
in the router's settings, forward UDP port 22122 (unless changed) to the host's computer by hand, or
have everyone use a tool like Tailscale. If Windows asks about the firewall, allow the game.
The port closes again when hosting stops. "Open the port to the internet" on the host screen turns
this off.

In a shared world, Enter opens chat and holding O shows who is playing.

To keep a world running without playing in it, double-click "Magiam fac Server.bat". It opens a
console window instead of the game. Its settings are in server.txt in the saves folder below
(written the first time it runs): the world's name, the port, how many may join and
whether to open the port on the router (openPort). Type in its
window: players (who is on), save, kick <name>, stop. It saves on its own every 5 minutes and when
it stops, and keeps a log in server.log next to server.txt.


Your saves
----------
Worlds are saved in:  %APPDATA%\Magiam fac\saves
(paste that into the Explorer address bar to open it)
Worlds from an older build may not work in a new one, so start a new world with each build.


If something goes wrong
-----------------------
When the game crashes it saves a crash log and shows where it is. The logs are in:
  %APPDATA%\Magiam fac\crashes
Please send me the log, and what you were doing when it happened.

The version is in the bottom-right corner of the main menu. Please include it in any report.


What I'd like to hear
---------------------
- Where you got stuck or didn't know what to do next
- Anything that felt too easy, too hard, or too slow
- Bugs: what happened, and what you expected to happen
- What you enjoyed
