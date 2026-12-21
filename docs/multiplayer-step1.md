# Multiplayer step 1: from one player to a list of players

No networking yet. The goal is a game where several Player entities can exist in one world and the
game logic never assumes there is only one. After every step below the game plays exactly as it does
now with one player, and the tests pass. Each step is its own commit.

## Where things stand

The global `player` is read directly in about 60 files. Sorted by what each use really means:

| Kind | Meaning | Where |
|---|---|---|
| **View** | what this screen shows | uiHandler, HUD, character screen, spell editor, minimap, item tooltip, lighting, camera, debug text |
| **Anchor** | the world stays loaded and alive around the player | manageHitbox, Map:update (chunk unloading), Simulation, Spawner |
| **Target** | an enemy picks someone to chase or shoot | Enemy, Zombie, Slime, Bat, Skeleton Archer, Apprentice Mage, Unicorn, EnemyCasting, Enemies (echo sight) |
| **Credit** | who gets XP, kill events, runes | Entity:die, GlyphWall, Structures (cleared lairs and camps) |
| **Actor** | who is doing this action | Building, Crafting, Drops (pickup), Torch and Conduit pickup, Summoning Altar, spell editor ink |
| **Side** | is this creature on the player's side, can it be hurt by this | Entity (allies), Form, BlockForm, ManaBlock, Statuses (burn), Area, Projectiles |
| **Mana** | the player's mana in the network | ManaNetwork (regen into batteries, beam from the player) |
| **Save** | the player's files | Scene (player, spellbook, inventory, equipment) |
| **Input** | keys and mouse read inside game logic | Player:update (movement keys, mouse for digging), PlayerCasting (aim keys and mouse), main.lua (cast and place buttons) |

`Entity:damage(damage, power, kind, source)` already carries who did it, and `Map:updateHitboxes`
already keeps a hitbox window for each owner. Most of the work is using those everywhere.

## The new module: `entities/players.lua`

```lua
Players.all             -- every player in the world, in join order
Players.localPlayer     -- the one this computer controls and shows (the UI, camera, HUD)
Players.add(player)     -- also gives it its own hitbox window owner
Players.remove(player)
Players.alive()         -- the ones not dead
Players.nearest(x, y, filter)  -- closest living player (filter optional), and its distance
Players.isPlayer(entity)
```

During the move the global `player` stays as the local player, so nothing breaks halfway. The last
step renames it to `localPlayer`, and from then on any game logic reading it is easy to spot.

## Steps

1. **Players module.** Add the module and create the player through `Players.add`. The global
   `player` points at `Players.localPlayer`. Nothing else changes.
2. **View uses → the local player.** UI, HUD, minimap, tooltip, lighting, camera, debug. Same player
   as now, the code just says so.
3. **Anchors loop over every player.** Each player gets a hitbox window (owner = the player).
   Chunks unload only when far from every player. The spawner tries spots around each player.
   Simulation measures from the nearest player.
4. **Enemies pick a target.** Every `player.body:getWorldCenter()` in an enemy becomes
   `self.target`, chosen with `Players.nearest` and kept for a while so enemies don't flip between
   two players each frame. Echo sight is drawn for the local player only.
5. **Credit goes to the source.** `Entity:die` gives XP and the kill event to whoever dealt the
   killing blow (the `source` passed to `damage`, or the caster of the spell that did it).
   Glyph walls credit the player touching them, structures the players near them (see questions).
6. **Actions name their actor.** `Building.place(who, x, y)`, `Crafting.craft(who, ...)`,
   pickups go to the player that reaches the drop, the altar and ink use the player using them.
   Many of these already take a player argument and only fall back to the global.
7. **Side checks know every player.** "Is this on the player's side" becomes
   `Players.isPlayer(entity)`, arrows and areas hit any player, burn spreads to every player.
8. **Mana network per player.** (Done) Each full player fills the batteries around them, and the beam is
   kept for each player that has one. Decided: every network has an owner, and only the owner fills it. Only the owner can connect
   new blocks to it (another player placing a block that would join it is refused, so networks never
   overlap), and only the owner's hits break the mana blocks it protects.
9. **Input becomes commands.** (Done, see entities/playerInput) Each frame the local keyboard and mouse are read into one plain table:
   `{left, right, jump, aimUp, aimDown, aimX, aimY, cast, use, place, keys = {quick-cast key = held}}`.
   `PlayerInput.apply(player, command, dt)` moves, casts and places from only that table; the player keeps it
   as `player.command`, which movement and aiming read. Casts are named by input (the cast button, a key),
   not by spell, so the spells are looked up in the player's own spellbook on the side that runs the game.
   Hotbar and spell picks still change the player directly (key presses, not held input).
   This is what a network client will later send instead.
10. **Fixed tick.** (Done: `TICK`, `MAX_TICKS_PER_FRAME`, drawing smoothed by world_utils/smoothing) `love.update` collects `dt` and runs the game in steps of 1/60 s (at most a few a
    frame). Drawing stays every frame. Timers already use `dt`, so they keep working.
11. **Saves per player.** (Done) `saves/<world>/players/<name>/` holds each player's player, spellbook,
    inventory and equipment files. Old saves load their single player as the host.
12. **Rename and check.** (Done) There is no global `player` anymore: view code uses
    `Players.localPlayer`, game logic the player acting. Reading the old global stops the game with a
    message saying what to use (see main.lua), so nothing can quietly assume one player again.

## Testing without a network

- New tests with two players in one world: an enemy chases the nearer one, a kill credits the right
  player, a drop goes to the player that reaches it, chunks near either player stay loaded, two
  players save and load their own files.
- A dev key that drops a second, standing player at the mouse, so targeting, drops and hitboxes can
  be tried in game.
- The benchmark before and after, to be sure one-player speed doesn't change.

## Questions for later steps

- Step 5: when a lair or camp is cleared, does the XP go to every player near it, or the one who
  broke the seal / took the chest?
- Step 5: does a kill give XP only to the killer, or is it shared with players nearby?
- Step 6: should picked-up drops go to whoever reaches them first, or should each player see their
  own loot?
- Step 8: with two players at one network, do both fill the batteries, or only its owner?
- Decided in step 7: friendly fire is a world setting chosen when making a world, off by default.
