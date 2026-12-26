# Multiplayer: the network layer

The game is ready for more than one player (see docs/multiplayer-step1.md): there is no global player, every action
names the player doing it, players act on commands, the game runs in fixed steps of 1/60 s and every player saves in
their own folder. The multiplayer screen (ui/multiplayerMenu.lua) fills in what to host or join but connects nothing.
This plan connects it.

## Decisions

- **The host runs the game, clients draw it.** Only the host runs the world: enemies, spells, damage, drops, blocks,
  the mana network, the clock. A client sends its commands and draws what the host reports. Nothing can drift apart,
  a player can join late, and the host is the only one who saves.
- **Characters live in the host's world.** A joining player gets `saves/<world>/players/<name>`, a new character the
  first time and the same one after (step 11 already saves them there).
- **Connecting by address.** On a home network, or over the internet with a forwarded port (the game asks the router
  itself, see "Opening the port") or a VPN tool such as Tailscale. No server of ours to run.
- **Milestone 1 is move, fight, build.** Join, see each other, walk, cast, dig and place, enemies and drops in sync,
  tried with launch options.
- **Milestone 2 is the menu and a dedicated server.** The multiplayer screen hosts and joins for real, and a server
  runs a world without a game window or a player of its own.
- **Milestone 3 is screens for joiners:** inventory moves, chests, stations, the spell editor.

## What we build on

- **lua-enet**, built into LÖVE (`require "enet"`, checked: a localhost round trip works). It is UDP with reliable and
  unreliable channels. Channel 0 is reliable and ordered (joins, block changes, events), channel 1 is unreliable
  (snapshots, commands: only the newest one matters).
- **binser**, the serializer saves already use (see writeData), for every message. `love.data.compress` for chunk data.
- **PlayerInput** (entities/playerInput.lua): a command is already a plain table. The host already applies
  `remoteCommand` to players that aren't local (see gameStep in main.lua).
- **Smoothing** (world_utils/smoothing.lua): blending between two known positions is how a client shows a body
  between snapshots.
- **encodeChunk** (world_utils/map.lua): the compact chunk format saves use is also what a client is sent.

## The shape of it

`network/net.lua` holds the connection: `Net.role` is `"offline"` (today's game, unchanged), `"host"` or `"client"`.
`Net.update()` runs once a frame before the game step and handles what arrived. Every message is `{type, ...}` and goes
to a handler by type, so each part of the game adds its own messages (`Net.on(type, handler)`) rather than one file
knowing them all, like the registries.

**Net ids.** Everything a client draws (players, enemies, drops, arrows, spell forms) gets a number from the host,
`entity.netId`, the same on every computer. Snapshots and events name things by it.

**On the host**, nothing about the game changes: it runs gameStep as now. Around it:
- commands from each client go into that player's `remoteCommand`;
- 20 times a second each client gets a snapshot of what is near their player (players, enemies, drops, arrows: id,
  position, velocity, facing, health, animation state);
- events go out as they happen, reliable: a block set, something spawned or removed, a spell cast, a hit (popup),
  a player's stats or inventory changed.

**On a client**, the world isn't simulated:
- the world comes in the welcome, the way a save holds it (`map:toData`, compressed: the seed, the settings, every
  changed chunk, the drops), so the terrain is the host's. A world's map save is under 100 KB before compression, so
  sending it whole is simpler than asking for chunks; a much bigger world could ask for chunks later;
- enemies, drops and arrows are *replicas*: the real entity, with its body, look and animations, but `remote = true`,
  so its update doesn't think, move or deal damage. Snapshots set its position and Smoothing blends between them;
- spells are cosmetic copies: a cast event carries the spell, the place, the aim and the caster, and the client runs
  the same forms for their looks only. Damage, block breaking and statuses only happen on the host, which says so with
  events;
- the client's own player moves at once on its own computer (see "Own player" below).

**Own player.** Waiting for the host to answer every key press feels like lag. In milestone 1 a client moves its own
player itself and sends the position with each command; the host takes it if it is close enough to where that player
could be. That is trusting friends, fine for co-op, and much simpler than replaying commands. Everything else the
player does (casting, digging, placing, picking up) is decided by the host.

**Joining.**
1. The client sends `hello {name, version, mods}`.
2. The host answers `refused {reason}` (another version, other mods, full, that name is playing) or
   `welcome {seed, settings, time, structures, netId}` and loads that player from their folder.
3. The client builds the map from what the welcome holds and starts drawing.
4. Everyone else gets `joined {netId, name}`.

**Leaving.** The host saves the leaving player's folder and removes them; everyone gets `left`. If the host leaves or
stops answering, clients go back to the multiplayer screen with the reason.

**Pausing.** A world with other players in it doesn't pause: Escape opens the pause menu over the running game.

## Milestone 1 steps

Each step is committed on its own, with tests, and the game plays as today offline.

1. **Connect.** `network/net.lua`, hello, welcome and refused, launch options `--host <world>` and
   `--join <address>` so two windows can be tested on one computer (the menu comes in milestone 2).
   Done when two windows say who is connected. **Done:** `lovec . --host "World 1" --name Ada` and
   `lovec . --join localhost --name Bo`, both show the connection and the names at the top of the screen.
2. **Join the world.** The welcome holds the world and the joiner's player, the host makes that player from their
   folder and saves it there when they leave. Done when the client stands in the same world, alone. **Done**
   (network/worldSync.lua): a client doesn't run enemies, the spawner, the simulation or the mana network, and can't
   save; a host can't load the last save while players are connected.
3. **Players move together.** Commands to the host, snapshots of players back, remote players drawn smoothly, own
   player moving at once. A player list on a held key. Done when both see each other walk and jump. **Done**
   (network/playerSync.lua): a joined computer sends its command and position every step and only moves itself, the
   host acts on the command and believes the position within `TRUSTED_MOVE` tiles, snapshots go out `SNAPSHOT_RATE`
   times a second with each player's movement command so the others walk on their own in between. Names over the
   other players, and the list on `PLAYER_LIST_KEY` (O, Tab is the character screen). Other players don't show their
   gear yet (step 7).
4. **Blocks.** Digging and placing go to the host as commands, block changes come back as events. Done when one digs
   and the other sees the hole. **Done** (network/blockSync.lua): `Map.onChange` notes every cell placed, removed or
   damaged on the host, and at the end of the step each changed cell goes out once, as a save keeps it
   (`Map.blockEntry`), so damage cracks show too. A cell in a chunk unloaded that step is read back to be sent.
5. **Enemies and drops.** Spawn and remove events, replicas, snapshots of what is near each player. Done when both
   fight the same zombie and see the same drops, and the drop goes to whoever reaches it first. **Done**
   (network/entitySync.lua): no separate spawn and remove events, each joined computer gets a snapshot of the living
   enemies and drops within `NET_VIEW_DISTANCE` tiles of its player, and makes or drops its copies to match. A copy
   takes the enemy's look from `Enemy:netState` (facing, hit flash, health, level, a zombie's swing) and animates
   with `Enemy:remoteUpdate`; its touch does no damage. Drops on a joined computer are copies too (`drops.remote`),
   never picked up there, and a joined map spawns no structure guards. Still to come: a dying enemy's fall (its copy
   just goes), bats', slimes' and unicorns' own animations on copies, and a player's knockback (step 7).
6. **Spells.** Cast events, cosmetic forms, hit events and popups, arrows. Done when both see each other's spells and
   damage numbers. **Done** (network/spellSync.lua): rather than running a cast again on each computer, the host sends
   the spells near each joined player 20 times a second, each as `Form:netState` (every plain field of the instance,
   so a new form needs no network code), and the joined computer draws a *ghost*: the form's own class with a stand-in
   body, whose draw and light are the form's but whose update is not. A cast's circle (the spell's data sent once per
   version) and the caster raising its hands come as a reliable event, and so do popups (a shield's "Blocked"). Arrows
   ride in the enemies snapshot and only fly on a joined computer. The game has no damage numbers yet, so the enemies'
   health bars (step 5) show the hits.
7. **Your own state and the others' looks.** Health, mana, XP, level, the hotbar, equipment and the inventory sent to
   their owner when they change, death and respawn. Every player's look (armor and what they hold) sent to everyone
   when it changes, drawn on their copy with the armor and held item code. Done when a client's HUD and screens show
   the truth, and each player sees the others' gear. **Done** (network/stateSync.lua): the host's copy of a joined
   player is the one hurt, levelled and killed; 10 times a second, when they changed, its health, mana, level, XP,
   stats and death go to its computer, and 4 times a second, when they changed, its bag and gear (filled in place, so
   an open screen sees it). Knockback on a joined player is passed on to its computer (`Entity:push` calls `onPush`),
   since that computer moves it. Every player's gear goes to everyone when it changes and is put on their copy, which
   draws it like its own; the players snapshot also carries each player's health and death. Screens that change items
   on a joined computer (moving items, spending stat points) are milestone 3: until then the host's next word wins.
8. **Hardening.** Timeouts, the host leaving, a fake lag option for testing (delay and drop messages), bandwidth
   numbers in the debug overlay, the benchmark with two players. **Done**: a connection silent for `NET_TIMEOUT`
   seconds is lost; a host that stops disconnects its players with a code (`HOST_STOPPED`) so they go back to the
   menu with "<host> stopped playing" (a message sent right before a disconnect can be lost with it, the number on the
   disconnect isn't); `--lag <ms>` and `--loss <percent>` hold back and drop what this computer sends; with `DEBUG`
   the status line shows KB/s up and down; the benchmark has "Hosting a second player" (a second player far away with
   its own enemies, and its snapshots packed 20 times a second). A world with other players in it no longer pauses
   when someone opens a menu. Tried with two windows at 150 ms and 10% loss.

## Milestone 2: the menu and a dedicated server

1. **Host from the menu.** Host on the multiplayer screen sends `MultiplayerMenu.request` to the network layer: it
   loads the world, starts listening on the port and plays it, with the name typed as the host's player name. The
   pause menu says who is connected and on which port.
2. **Join from the menu.** Join connects, and the screen shows what is happening ("Connecting to ...", "Loading the
   world", or why it was refused or timed out) with a Cancel button. Once in, the joiner plays as the name typed.
   Leaving goes back to the multiplayer screen.
3. **A dedicated server.** The same game started as `--server`, with no window: it loads a world and runs it for the
   players who join, saving on its own every few minutes and when it stops.
   - The host side has no local player of its own. Code that reads the first player as "the world's" player (the
     spawn point in Levels.forPosition, the spawner, chunk loading with nobody online) gets a world spawn point and
     does nothing while the world is empty.
   - No window means no `love.graphics`: conf.lua turns the window and graphics modules off for `--server`, and
     everything the world loads on its own (images, sprite batches, fonts, canvases, rigs) is skipped or made on
     first draw. A test starts the game with `--server` and runs a few minutes of world to prove nothing draws.
     If that turns out too wide, the fallback is a hidden window, with the same "no local player" work.
   - Settings come from `server.txt` next to the saves (world, port, max players, friendly fire for a new world) and
     launch options override them. A missing world is made from the settings.
   - The console prints joins, leaves and problems, and takes commands: `players`, `save`, `kick <name>`, `stop`.
4. **Ship it.** The build adds `Magiam fac Server.bat` next to the game's exe, which starts the server in a console,
   and the tester README says how to run it and forward the port.

**Done** (network/session.lua, network/server.lua):
- The screen and the launch options start games the same way, through `Session.start(request)`. Hosting loads the
  world and shows the host by the name typed; its files stay in the owner's folder (`OWNER_NAME`, `who.folder`),
  whatever name it hosts under, and no joiner may take that folder's name. Who is connected and the port show in the
  line at the top of the screen, in the world and its menus alike.
- Joining shows the connection's line with Cancel; a refusal, no answer, a lost host or a kick lands back on the
  multiplayer screen saying why.
- `--server` took the fallback: a 1 pixel borderless window off the screen, because the game's images are loaded when
  their files are required. Nothing is drawn. The owner's player is removed (its files are kept), so the server has no
  player; joined players are never made the local one (`Players.add(who, false)`).
- `server.txt` is written with the defaults the first time; `players` there counts those who may join. Typed commands
  are read on a thread, so the world doesn't wait for the keyboard. Joins, leaves, refusals and saves go to the
  console and to `server.log`. `kick` disconnects with its own code, so the kicked player reads "The host sent you
  away".
- Tried: a dedicated server with a joiner, `players` and `kick Bo` typed in; the built exe as a server with a second
  built copy joining (a dev copy is refused for its version, as it should be).

### Opening the port

Hosting asks the home router to forward its UDP port with UPnP (network/portForward.lua, portForwardThread.lua,
upnp.lua), from the checkbox on the host screen or `openPort` in `server.txt`, both on by default. `--host` doesn't ask.
- The asking takes seconds, so one thread does it, one command at a time. Hosting never waits for it or fails with it.
- The router keeps the port open for an hour and is asked again every 20 minutes, so a crash doesn't leave it open.
  A router that only knows permanent forwardings gets one; the next time that port is hosted the game takes it over.
  Stopping removes it, and closing the game waits up to 3 seconds for that.
- A forwarding that leads to another computer is never replaced, and one made by hand is used but never removed.
- When the router's own outside address is a private one (a second router, or a provider sharing one address between
  homes), forwarding can't work and the host is told so.
- Only an address inside the home network that answered the search is spoken to, whatever its description says.
- The chat says how it went without the address, so a stream doesn't show it; the player list and the log have it.
- A rule made on the router's own page may not be listed over UPnP, the router then only answers "conflict" (718). The
  host is told a rule exists and that friends can join if it leads to this computer.
- Tried on one router (Sagemcom F@ST 5670): it is found in well under a second, says its public address, opens port
  22123, lists it as ours and closes it again; for 22122 it answers 718. Joining from outside still has to be seen
  working.

## Milestone 3: screens for joiners

What a client changes through screens goes to the host as requests: moving items, chests and stations (who has a chest
open, its contents), crafting, the spell editor and spellbook, the mana network screens. Chat.

**Done** (network/screenSync.lua, ui/chat.lua): no screen was changed for it.
- A joined computer's screens work on its own copy as before. Ten times a second it compares its player's bag, gear,
  spellbook, known runes and stats, and the open block's contents, with what the host last agreed to; a difference is
  sent with what it started from. The host takes it only when its copy still matches that (nobody else used the chest,
  nothing was picked up, the furnace didn't finish meanwhile), and always answers with how things stand, which undoes a
  refused change. Nothing is sent while a stack is in the hand.
- A block's contents are its save data without where it is, its health, and what it changes itself (`netVolatile`: a
  furnace's progress, a battery's mana), so a block of a new kind works joined with no network code. While a joined
  player has a block open, the host sends its contents when they change.
- What a block changes itself is sent to everyone four times a second when it changed(network/liveSync.lua): a block type
  names those fields in `netLive`(a battery's mana, a forge's progress and state, whether an anchor runs or an automaton rests).
  Whether a network works is the host's word too(`networkOn`), its Mana Controller can be too far away to be loaded there.
  A player changes their own controller from any distance(`near` in `network/screenSync`), they walk to the places they pick for its cores.
  A joined computer links the mana networks itself(`ManaNetwork.follow`), so beams, totals and the owner rules show there too.
- Crafting is asked of the host (`Crafting.askHost`), because it takes from every chest nearby. Using a block that opens
  no screen (an altar, a glyph wall, picking up a torch) is done by the host for that player (`Player.askHost`,
  `Player:interactAt`).
- It trusts a joined computer's own bag: the check guards against two players changing the same thing at once, not
  against cheating. For playing with friends.
- Chat: Enter opens a line, Enter sends, Escape closes. The host names the sender. A dedicated server logs chat and
  can `say`.
- Fixed on the way: smoothing kept bodies in weak tables, and Lua 5.1 can release a body before taking it out of one,
  which crashed hosts now and then (`Cannot use object after it has been released`). It now keeps the latest step's
  bodies only, as normal references.
- Tried: a joiner opened a chest the host placed, took 7 Dirt, crafted a Blank Scroll from the chest's Plant Fiber,
  picked up a torch, and chatted. The host agreed on all of it, and the joiner's chest updated after the host's
  crafting took from it.

## Testing

- Message handlers and the join rules get tests in `--test` (two enet hosts in one process can talk over localhost).
- Each step is tried with two windows on one computer (`--host` and `--join localhost`), then on two computers.
- A fake lag option shows what a real connection does to it before friends try.

## Risks

- **Code that assumes it runs the world.** On a client, the spawner, the Simulation, structures and the mana network
  mustn't run; the step that makes something a replica also checks what its update does.
- **Spells.** Forms do a lot (chains, triggers, block forms). Cosmetic copies must never change the world; a test
  runs every form on a client and checks the map and the enemies are unchanged.
- **Bandwidth.** About 40 things near a player, 20 snapshots a second, ~20 bytes each, is ~16 KB/s per client: fine
  for a home connection. Snapshots only carry what is near the player, so the world's size doesn't matter.
- **Player names.** Today every player is named "snaposaurus"; the name typed on the multiplayer screen becomes the
  player's name, and two players with the same name can't be in one world.
