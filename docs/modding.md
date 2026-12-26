# Modding

A mod is a folder in `mods/`. The game loads every mod after its own content, and a mod's files register content
the same way the game's do: they call the same `register*` functions. Nothing in the game has to change for a mod.

## Where mods go

- **Playing a build:** `%APPDATA%/Magiam fac/mods/<your mod>/` (the save folder).
- **Developing the game:** `mods/<your mod>/` next to `main.lua`. This folder is ignored by git and left out of builds.

LÖVE reads both places as one `mods/` folder. The main menu lists the mods in use, bottom left.

## What a mod folder holds

Laid out like the game:

```
mods/myMod/
  blocks/       registerBlock(...)
  entities/     registerEntity(...)
  runes/        registerRune(...)
  biomes/       registerBiome(...)
  structures/   registerStructure(...)
  items/        registerItem(...), registerArmorSet(...), registerPotion(...)
  jobs/         registerAutomatonJob(...)
  art/          pictures, laid out like the game's art (assets/art32)
  sounds/       sound effects, by name (see Sounds)
```

- **Load order:** kind by kind. All the game's blocks load, then every mod's blocks, then the game's entities, then every
  mod's entities, and so on to items and jobs. Mods load in name order. A mod's item can use a block from any mod, and a mod's
  block gets its item automatically, like the game's.
- **Files run as plain Lua files.** They can `require` the game's own modules (`require "blocks.block"`). Within a
  folder they load by file name.
- **Registering a name the game already has replaces it,** since the registries are tables keyed by name. That's how a
  mod changes something of the game's.

## Content describes itself

Everything about a thing goes on the thing. The game's systems collect it:

| Field | On | Does |
|---|---|---|
| `recipes = {{station, tier, category, inputs, count}}` | item or block | Crafting. Leave out `station` for by hand. Add `time` (seconds) for a process at a working station (one input) |
| `generates = {{biome, order, minDepth, threshold}}` | block class | Placed in the world like an ore. Leave out `order` so it comes after the game's ores |
| `spawns = {{biome, where, weight, group, time}}` | entity class | Spawns as an enemy |
| `loot = {{item, min, max, chance}}` | entity class | Drops on death |
| `teaches = "Lightning"` | boss class | A rune only this boss teaches, mage towers skip it |
| `guides = {"Fire", "Area"}` | boss class | The runes whose tracing guides beating it gives. For a new rune, add it here or to a boss of the game: `table.insert(ENTITY_REGISTRY.Unicorn.guides, "MyRune")` |
| `holdsStorm = true` | entity class | A thunderstorm goes on while it lives |
| `precipitation = "rain"`, `"snow"` or `false` | surface biome | What falls there in bad weather, rain when left out |
| `drizzle = 0.6` | surface biome | How often it rains there while the rest of the world is clear |
| `pools = {top, deep, threshold}` | surface biome | Pools in its flat ground, of these two blocks |
| `mire = {speed, jump}` | walk-through block | Slows whoever stands in it to this part of their speed and jump |
| `wears = {set, chance, perLevel, max, drop}` | humanoid entity class | Wears each piece of an armor set with `chance` at level 1 plus `perLevel` a level, up to `max` (shown, real defense), each worn piece drops with `drop` |
| `holds = {tools = {{kind, level, weight}}, chance, perLevel, max, drop}` | humanoid entity class | Holds a wand or staff built from random parts of its level. Poses for it are in `entities/apprenticeMage.lua` |
| `part.enemyLevels = {from, to}` | wand or staff part item | Enemies of those levels can have it in the tool they hold. Leave out `to` for no end |
| `lookKind = "wave"` or `"rock"`, `prism = true` | a spell a boss casts | Its bullets are drawn as a wave along the floor or a burning rock, plain magic in every color (see `entities/unicorn.lua`) |
| `look = {stretch, heat, point, rings, weight, grit, push}` | rune | How it shapes the spells it is in, each a number, leave out what it doesnt do (see `magic/spellLook.lua`). A new element without a body of its own is drawn as a plain spell in the color of its runes |
| `panel = "ui.chestPanel"` | block class | The screen it opens (a module with `:new(screen)` and `:update(x, y, w, h, block)`) |
| `fuel = seconds` | item | Burns in a station with no mana |
| `bindsInto = "ItemName"` / `boundSpell = true` | item | Takes a spell at the Scribe's Desk / holds one |
| `trinket`, `offHand`, `effect` | item | Gear (see `items/sets.lua` for the effect format, with perks like `airJumps` or `light`). Gear stacks to 1 unless it sets `maxStack` |

Armor sets are one call each: `registerArmorSet(name, {tint, pieces, tiers})`, see `items/armor.lua`.

## Jobs for automatons

What a bound automaton can do is one call each, `registerAutomatonJob(kind, job)`. The controller's screen lists it, its owner orders it and
turns it off, and it is saved, without anything else knowing about it. The game's own are in `jobs/`. One that polishes forges:

```lua
local Hands = require "entities.automatonHands"

registerAutomatonJob("polish", {
    title = "Polish", order = 45,       -- Its name, and where it comes in a new core's list(the game's are 10 to 50)
    uses = function(spell) return spell:getParams().grow > 0 end, unlock = "Grow to polish",
    seeks = {forges = function(block) return block.name == "Forge" end},
    find = function(automaton, places)
        for i, forge in ipairs(Hands.open(automaton, places.forges)) do
            if not forge.shiny then
                return {stage = "rub", block = forge}, "Polishing", "good"
            end
        end
        return nil, "All shiny", "good"
    end,
    stages = {rub = function(automaton, job, dt)
        local how = Hands.goTo(automaton, job.block, dt)
        if how == "there" then
            job.block.shiny = true
        end
        return how == "going"
    end},
})
```

- **`uses(spell)`**: a spell like that unlocks it, `unlock` says so in words. `can(core)` instead for any other reason. Without either every
  automaton can.
- **`find`** is asked about once a second when it is free. It returns what to do(a table with a `stage`), or `nil`, then what the screen says and
  `"good"`, `"wait"` or `"bad"`.
- **`stages`** are called every step and return whether to go on. `fetch`(takes `job.needs` from the chests, then goes to `work`),
  `collect` and `put` are there for every job.
- **`Hands`** has `goTo(automaton, block, dt)`(`"there"`, `"going"` or `"never"`), `castAt(automaton, block, spell, dt)`, `move` and `open`(leaves
  out what it found no way to).
- **`gathers(item)`**: whether an item comes from this work. Its owner can then pick a chest for it.
- **`orders = true`** makes a job that is told what to make on the Orders page. `makes()` lists `{output, count, inputs, station, category}`
  and `plan` says what to do at the station, see `jobs/brewing.lua`. A block that isnt a station but a place to make things at
  sets `workplace = true`.
- **`chosen = true`**: off until its owner turns it on. The others are on once unlocked.

A potion registered with `registerPotion` can be ordered at once.

Element reactions are a list: `table.insert(require("magic.reactions").LIST, {name, elements, color, text, run})`, see the top
of `magic/reactions.lua`. The first one in the list that fits two elements is used.

## Art

Pictures are looked up in the mods' `art/` folders first (the last mod to load wins, mods load by folder name), then in
the game's `assets/art32`. So a mod can restyle anything the game draws:

- `art/tiles/<tile>.png` and `art/icons/<icon>.png`: a block's `tile` and an item's `icon`. A new name gets a new cell.
  A name the game already has is drawn over the game's picture. Any size is stretched to a tile.
- `art/skins/`, `art/armor/<set>.png`, `art/creatures/`, `art/machines/`, `art/backgrounds/<folder>/`: by name, like
  the game's.

## Sounds

Sounds are `.wav` or `.ogg` files found by name, in the mods' `sounds/` folders first (the last mod to load wins), then
in the game's `assets/sounds`. A file with a game sound's name replaces it. One channel files are heard from their side.

- `sound = "Glass"` on a block plays `breakGlass` when it is dug and broken. `voice = "crab"` on an entity plays
  `crabHurt` and `crabDie`. A spell form plays `cast<Rune>`, an element's impact `hit<Element>`.
- Steps are `step<Ground>1`, `step<Ground>2`...: `step = "Glass"` on a block plays `stepGlass1` and so on, as many as there
  are. Without it the block's `sound` is used, then stone. `footstep = {length = 1.4, volume = 1, pitch = 1}` on an entity
  gives it steps, `length` is the tiles between them.
- `require("world_utils.sound").at(name, x, y)` plays one in the world for every player near it.

## When something goes wrong

A file that errors is left out, and the rest of the game and the mod still load. The problems are printed to the console
and written to `mod_errors.txt` in the save folder, and the menu says how many there were. A file that errors halfway
keeps whatever it registered before the error.

Saved worlds that used a mod still load without it: its items, blocks and enemies are left out.

## Example

`docs/modding/exampleMod` is a working mod: Moss Stone, a block with its own tile that generates in the Plains, and
the Spore Charm, a trinket with its own icon, crafted from it at the Woodworking Station. Copy it into `mods/` to try it.
