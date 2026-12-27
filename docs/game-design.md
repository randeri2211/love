# Game Design

The plan for the game as a whole: what is decided, what is still open, and the order to build it in.
Rune marks have their own file, `docs/rune-marks.md`.

**Vision:** a very sandboxy magic game. Every step should branch into many options to try, and skill at drawing runes is rewarded on top of gear progression.

Status: **Decided** is agreed and ready to build, **Done** is in the game, **Open** still needs a decision.

---

## Rune knowledge and the grimoire

Players can reach the whole skill tree early, but stronger and easier versions open with progression.

### Three states per rune (Decided)

| State | Grimoire | Spell editor | How it is reached |
|---|---|---|---|
| **Unknown** | Not listed | Not in the rune list, **drawing it does nothing** | Start state |
| **Discovered** | Shows the shape (and its marks) | Can be drawn freehand, no trace guide | Reading a glyph wall |
| **Templated** | Shows the shape | The trace guide ("click a rune to trace it") is available | Boss kill or quest |

- **Unknown runes cannot be cast**, even when drawn correctly from a wiki or a friend. The recognizer only matches discovered runes, so glyph walls are a real progression gate.
- The reward for skilled players is drawing a **discovered** rune freehand before its template unlocks.
- **Starting knowledge:** Bullet, Damage and Dig start discovered *and* templated, so the first minutes teach drawing with a guide.
- **Marks:** all marks start discovered for now. Gating them can be added to the plan later.

### Glyph walls (Decided, a tribute to Skyrim's Word Walls)

| Skyrim | This game |
|---|---|
| A Word Wall teaches the word | A glyph wall in a boss arena adds the rune to the grimoire |
| A dragon soul unlocks it | A boss kill or quest unlocks the template |

### Which rune comes from where (Done, the boss gates in part)

| From | Runes |
|---|---|
| Start | Bullet, Damage, Dig |
| Bosses | Laser (Unicorn), Fire (Magma Golem), Lightning (Storm Elemental), Frost (Ice Phoenix), Poison (Marsh Toad), Block (Knight Lord) |
| Mage towers, any level | Speed, Size, Repel, Recoil, Gravity, Light, Decelerate, Weaken, Grow, Harvest |
| Mage towers from level 10 | The ones above, and Area, Self, Trap, Pierce, Rebound, Focus, Split, Repeat, OnHit, OnExpire |

- **A tower's wall teaches each reader one rune they dont know** (`Structures.glyphFor`), and shows every player the one it
  has for them. Every tower is worth climbing, exploring both ways or in a group too: 20 towers for all 20, where a random
  rune in each took about 67. Neighbouring towers start from different runes, so two in a row still differ.
- **A rune's `towerLevel`** is the lowest tower level that teaches it (1 by default, `STRONG_RUNE_LEVEL` for the strong ones).
- **Planned gates:** Repeat (the Echoist), Trap (the Trapper), OnHit and OnExpire (the Binder), Split (a slime boss). Naming the rune on the boss or its lair is enough, towers stop teaching it. Until then high
  towers do.
- **Measured:** the last of the 20 comes from a tower around level 60, too far out. The planned gates leave 14 or 15 for the towers.

### Templates (Decided)
- A traced rune always counts as at least **about 70% quality**. Good freehand drawing can still reach 100%.
  New players get spells that reliably work, skilled players stay ahead before and after the template.
- **Bosses give the tracing guides (Done).** Beating one gives everyone in the fight the guides of its runes (`guides` on its
  class, `Boss:giveGuides`):

| Boss | Tracing guides |
|---|---|
| Unicorn | Laser, Speed, Size, Light, Recoil, Grow, Harvest |
| Knight Lord (optional) | Block |
| Magma Golem | Fire, Area, Gravity, Repel |
| Storm Elemental | Lightning, Pierce, Rebound, Repeat, OnHit |
| Ice Phoenix | Frost, Decelerate, Split, Self, OnExpire |
| Marsh Toad | Poison, Trap, Weaken, Focus |

- **A guide never teaches its rune.** One won early waits until the rune is found, so towers stay worth climbing. The
  grimoire says which boss has the guide of a rune you know. Characters that beat a boss before this get them by beating it again.

### Where the walls go (Decided)
Each rune's wall sits in a structure in the biome that fits it (Gravity in deep caves, Speed on desert plains). Built in two steps:
1. **Now:** shrine structures in world generation holding a wall, maybe guarded by tougher normal enemies.
2. **Later:** bosses move into those arenas.

Structure generation is the dependency (it doesn't exist yet, ruins and loot chests need it too).

### The grimoire screen (Decided)
For every discovered rune:
- its shape and all of its marks
- its state (discovered or templated)
- which forms it works with
- its mana cost and complexity
- where its wall was found
- one line of lore

The shapes can reuse the spell editor's rune drawing code.

### Built (placeholder walls)
- **Done:** the three states(`magic/knowledge`), saved with the player. Unknown runes are not listed or recognized in the spell editor,
  only templated runes can be traced, templated runes never count as drawn worse than `TEMPLATE_QUALITY`.
- **Done:** the grimoire(`ui/grimoire`, key B): every rune as a known glyph or a blank, a page with the shape, state, cost, forms, marks,
  where it was found and its lore. Every rune file carries its own page text: `lore`, `markHelp` and `affectsHelp`.
- **Placeholder:** `GlyphWall` blocks teach their rune when read(interact key). The development key J places one at the mouse and F forgets
  every rune but the starting ones. Real shrines come with boss arenas in world generation.
- For testing `ALL_RUNES_TEMPLATED` is on in development: every rune starts templated. A build for testers has the real
  progression: `STARTING_RUNES`, two spells, the rest from towers and bosses.
- **Done:** bosses unlock the templates, called tracing guides in the game (see Templates above).

### Building notes
- Knowledge is per world: `{runeName = "discovered" | "templated"}` on the player, saved with the world.
- The spell editor's rune list and the recognizer read it. The trace guide only shows for templated runes.
- Walls are something to interact with (`INTERACT_KEY`) inside a generated structure.

---

## Mining progression (Decided)

**Done: only a circle with a Dig rune hurts blocks**(`Form:hit`), so fights leave the world, bases and structures alone. Every
circle counts for itself: a blast set off by a digging bullet needs its own Dig. Conjured walls take damage from any spell
(`ManaBlock.anySpell`). Someone who hits the same block 4 times without one reads "Needs a Dig rune"(`Block:needsDig`).

**Done: only the casting tool decides what can be mined.** A block takes damage when its hardness(`damageThreshold`) is
**below the dig cap** of the wand or staff the spell was cast with(`Block:damage`, `Form:digReach`), bare hands have 10.
The spell itself, its damage and Dig runes, only decides how fast: the HP a hit takes from the block(`damage × terrainDamage`).
Trigger spells inherit the cap from the spell that cast them, so an OnHit chain can't get around it.

**Done: a block shows which of the two is missing.** Cracks appear on it at 75%, 50% and 25% of its health(`BLOCK_CRACKS`,
`Map:drawCracks`), so growing cracks mean the spell works and only needs more hits. A spell with a Dig rune that can't
damage the block shows "Too hard" over it with a clink, at most every 1.2 seconds: a better core is needed, not more
damage. Joined players see both.
A damaged block nobody hits for 10 seconds(`BLOCK_HEAL_DELAY`) heals within 5 more(`Map:healBlocks`), also after its chunk
was unloaded or the world saved. Mana blocks don't heal.

(Before this, hardness was checked against a dig strength made from the spell damage, so stacking Dig runes opened every ore
on day one, and the wand damage multiplier made wands worse miners than staves. Both are gone.)

Tiers (each cap is one point above the block it opens):

| Casting tool core | Dig cap | Newly mineable |
|---|---|---|
| Bare hands | 10 | Dirt, sand, snow, sandstone |
| Wood | 15 | Stone, copper |
| Copper | 21 | Deepstone, iron |
| Iron | 26 | Gold |
| Gold | 31 | Deep gold |
| Boss drop | 36 | Arcanite |

---

## Wands and staves

### Decided
- **Wands and staves go in equipment slots** (main hand and off hand, next to the armor), not the hotbar.
  Left click always casts with what is equipped, right click always places blocks, so building and casting never compete. No wand equipped means casting barehanded (dig cap 10).
- **Dual wielding:** a second wand in the off hand **does not cast a spell of its own**.
  It adds **half of its overall stats** on top of the main wand(`OFF_HAND_SHARE = 0.5`): its wand base and all of its parts, as it would be on its own.
  (Was 1: the balance report showed two Oak wands beating every other setup with no trade-off.)
  A mote does twice as much on a staff as on a wand, so dual wands and a staff cost and give about the same in parts;
  the difference is the base: two wands hit for 0.72x every 0.64x the cooldown(the fast build), a staff 1.3x every 1.25x(the big hits).
- **Wands give mana regen**(+3/s each, `TOOL_KINDS`) instead of cheaper casts, to keep up with casting fast. Staves give none,
  they are the mana efficient choice already(fewer, bigger casts).
- **Wands are modular** and built from parts, and each part is responsible for different stats and optional rune bonuses.
  Plain materials do nothing special (wood), special ones add an effect (a bloodwood rod gives life leech on hit).
- **Staves are slower and stronger, wands weaker and faster** with more mana regen and on-hit bonuses. Staves can favour a form or rune.
- **Wand parts:** rod, magic core, mote (3 parts).
- **Staff parts:** large rod, **2 magic cores**, mote (4 parts). Two cores make a staff cost the same as two wands.
  The staff's dig cap is the **higher** of its two cores, not their sum.
- **Motes** took the place of wand end caps and staff tips: a spark of wood or metal that circles the core (between
  the two cores on a staff) instead of a piece fixed to the rod, so one part fits every rod shape. A mote does twice
  as much on a staff (`staffBonus`). Forge: 3 bars, Woodworking Station: 3 wood.
- A staff is two-handed, so it takes the off hand too and can't be dual-wielded.

### Rod traits (Done)
Every wood gives its rod a small trait (`items/wandParts`), a large rod (staff) has it twice over like the horn rods:
**Oak** (hard) +15% spell damage (staff +32%), the only wood part that adds damage, **Pine** (light) Bullets 15% faster (staff 32%), **Cactus** (thorny, 4
cactus at the Woodworking Station) Bullets pierce one more (staff two). The wood still names the tool ("Cactus Wand").
Wands already made get their rod's trait too (parts are read from the registry).

### Crafting the parts and the wand (Decided)
- **Woodworking station:** makes the rods (and large rods).
- **Arcane table:** puts wands and staves together, and takes them apart.

Arcane table screen:
- Pick **Wand** or **Staff**. The input slots are laid out in the shape of the tool: 3 slots for a wand, 4 for a staff. There is 1 output slot.
- **Assembling:** fill the inputs and the finished tool shows in the output. Taking it from the output uses up the parts.
- **Taking apart:** put an existing wand or staff in the output slot and its parts show in the input slots.
  Taking one part out makes the tool disappear (the other parts stay in their slots).
- Swapping one part is then: put the wand in, take out the old part, put in the new one, take the new wand. Nothing is lost.

### Proposed part roles
Each part answers a different question:

| Part | Answers | Examples |
|---|---|---|
| **Rod** (wood types) | How does it feel? Cast speed and a special effect | Oak: nothing. Bloodwood: life leech on hit. Ironbark: knockback. Frostpine: slow on hit |
| **Magic core** (gems, refined ore) | How powerful is it? **Dig cap**, max complexity, maybe how deep trigger chains can go | Copper core: cap 21. Iron core: cap 26. Arcanite (boss): cap 36 |
| **Mote** (metals, trophies) | What does it favour? Mana cost, cooldown, crit, a rune or form bonus | Gold mote: −15% mana cost. Fang mote: +crit. Prism mote: +laser width |

The dig cap on the core keeps ore progression in one place. Rods and motes are sideways choices, so no tier is just the best one.
A staff being two-handed (no dual wield) gives it a clear identity against wands.

### Decided (details)
- **Dig cap with two wands:** the higher of the main and off-hand cores, like a staff.
- **Staff cores both count at full strength.** It makes up for having only one rod and one mote, against dual wands at 100% + 50%.
  If that turns out unbalanced, a primary and a secondary core can be added later.

### Blocks with item slots keep their items (Decided, applies to every such block)
Items left in a block's slots **stay in the block** when its screen closes, so the block works as a small storage until they are taken out.
This is the same for every block with a screen and slots (arcane table, future stations, chests).

- The arcane table stores what it really holds: either parts in the inputs, or a whole tool in the output (its parts shown are only a view of it).
- Breaking such a block **drops its items into the world** (as dropped items, like the block itself).

### Building notes
- A wand is the first item with data of its own: `{item = "Wand", count = 1, parts = {rod = "Bloodwood", core = "IronCore", mote = "GoldMote"}}`.
  The inventory, saving and display names ("Bloodwood Wand") need to handle stacks with extra fields.
- Equipment gets `mainHand` and `offHand` slots next to the armor (`ARMOR_SLOTS`, `Equipments.fits`):
  a wand fits either, a staff only fits the main hand and needs the off hand empty.
- The arcane table output is worked out from the inputs every time something changes, so assembling and taking apart are one rule.
- Saving is already there: a chunk saves the whole block when `Block:hasOwnState()` is true (damaged blocks use it today, and its comment already names chests).
  A block with slots only has to return true while it holds something.
- **Background blocks** (2026-12-24, `Block.asBackground`): crafting stations, the arcane table, the desk and mana batteries
  are walked, seen and shot through. Spells cant dig them out, Shift+interact picks one up once it is empty (`Block:pickUp`),
  a battery only by its network's owner, and its mana is lost. Whoever stands in front is cut out of a block's glow (`Map:drawGlow`).
- One shared "block with slots" piece (slots data, the screen, `hasOwnState`, dropping on break) keeps every station and chest the same.
- Gear stats need one generic path into the compiled spell (in `compile`/`shoot`), so every new part or trinket is a data line.

---

## Casting

- **Every cast winds up:** the circle builds part by part(`MagicCircle.timeline`): the ring spirals in, then every rune in flow order,
  a trigger rune hands over to its child circle, which builds fully before the parent goes on. The spell goes off when it is done.
  Letting go, switching spells or being frozen solid cancels it, the mana is only paid when it goes off.
- Player times are quick(ring 0.15s, rune 0.07s), enemies slower(0.4s, 0.3s) so their casts can be read and dodged.
- **Cast speed** divides those times: Concentration adds 3% a point, gear(`castSpeed`) can add more later.
- **Laser is held:** it winds up once, then the beam stays while the button is held and follows the aim every frame.
  Its cooldown is how often it hits each thing(and digs each block), the spell mana is paid once per cooldown, Recoil pushes once per cooldown.
  - **It warms up:** a held beam starts at `LASER_COLD` (60%) of its damage to creatures and is at all of it after `LASER_WARM_TIME` (1
    second) of holding, whatever it hits meanwhile. Letting go starts it over. It gets wider as it warms. Blocks take all of it from the start.
  - Balanced against bullets, which wind up again for every shot: at level 10 with two Damage runes about 57 damage a second warm(34 cold)
    against 44, and 2.4 damage per mana against 2.2. The Unicorn's own beam doesnt warm up.
- **Enemies cast too**(magic/enemyCasting): a mana bar and regen, a spell list(one spell for now), the same wind-up in front of them,
  only a full freeze breaks their cast, their spells hit the player and other enemies. The first real casting enemy is still to be picked.

### Quick-cast keys, aim and the cast queue (Done)
(`magic/playerCasting`, `Spellbooks.setQuickKey`, the spell editor)
- **Quick-cast keys:** any spell can be bound to a key the game doesnt use ("Set key" in the editor, refused keys say
  so). Holding it casts that spell, with the normal wind-up, repeating while held, lasers held while it is, besides
  picking spells with the number keys and casting with the mouse.
- **Aim per spell:** Mouse, or WASD: the movement keys and their diagonals, the way the player faces when none is held.
  A held laser aimed by keys follows the keys. Opens movement spells (recoil jets, jump boosts) without the mouse.
- **The cast queue:** every input (the cast button, the scroll button, each quick-cast key) runs a cast of its own. A
  caster has **one cast slot**, more from gear (`castSlots`, the **Twin Sigil** trinket gives +1, a rare
  find in mage towers of level 6 and up and in the phoenix fortress).
  Starting a cast when every slot is taken **halts the oldest**, which stays halted until its input is let go: with two
  slots, click, then Q, then R halts the click.

## Gear

### Ores (Done in part)
Several ores at different depths with different hardnesses. Copper, Iron, Gold, Deep Gold and Arcanite are generated today.

### Armor sets by crafting station (Decided)

| Station | Set focus |
|---|---|
| **Loom** | Mage armor: mana and spell damage |
| **Forge** | Area armor: more resistances, maybe Area form buffs |
| **Tanning table** | Crit and cooldown reduction |
| **Woodworking** | Staves and wands |

- Sets give a **set bonus** plus **individual piece bonuses**: mana regen, health regen, intelligence, speed and so on.
- **Done:** Copper and Iron armor, defense as diminishing damage reduction.

- **Done: recipes live on what they make.** An item or block lists `recipes = {{station, tier, category, inputs,
  count}}` (no station: by hand); a recipe with a `time` is done inside its station over time instead (one input item,
  `needsMana`, `mana`), like smelting. `registerItem` puts them in `RECIPE_REGISTRY` / `PROCESS_REGISTRY`, the index
  each station reads by its own name, so a station knows nothing about items and a new item (or a mod's) shows up in
  its station by itself. Blocks set `Block.recipes`, passed on through their item (`items/blockItems`). The crafting
  list sorts by tier, category, then name.

- **Done: content says where it goes.** Besides recipes on items: an ore lists the biomes it generates in
  (`generates = {{biome, order, minDepth, threshold}}`) and an enemy where it spawns (`spawns = {{biome, where, weight,
  group, time}}`); `placeInBiomes` (registry) adds them to each biome after loading. An ore's `order` only decides who wins
  where two overlap; its noise is seeded by its name, so a mod's ore never moves the game's. A block names the panel it opens (`block.panel = "ui.chestPanel"`), the character
  screen just opens it. A new tile or icon can be its own file, `assets/art*/tiles/<name>.png` or `icons/<name>.png`,
  added onto the sheet when the game loads (a file named after a sheet cell replaces it).
  Smaller ones: resistances, the character screen and "every resistance" bonuses read `Elements.LIST`; an item that
  burns says so (`fuel = seconds`, wood has it); the Scribe's Desk takes anything with `bindsInto` and a scroll holds a
  spell when its item has `boundSpell`; wand and staff are `Tools.KINDS` entries (parts, sockets, `hold` style,
  `twoHanded`, `offHand`, their Arcane Table layout), read by equipment, the body and the table instead of names.
  Mods load the same way after the game's content, folder by folder, with their own art: see `docs/modding.md`.

- **Done: item sets** (`items/sets`): armor pieces name their set, 2 and 4 worn pieces turn on its bonuses.
  A set is one `registerArmorSet(name, {tint, pieces, tiers})` call (`registry.lua`, sets in `items/armor`): it makes an
  item of every piece given (name + the slot's word from `ARMOR_SLOTS`, e.g. BoneHelmet) and registers the bonuses.
  Each piece carries its own `recipes`. The body draws its pieces from `assets/art*/armor/<name lowercased>.png`, so a
  new set (or a mod's) needs only that call and its sheet.
  Copper: +8 every resistance / Area spells 20% bigger. Iron: +4 defense / +12 every resistance and Area spells 30% bigger.
  Tooltips show the set with the tiers you have lit, the character screen lists the active bonuses.
- **Done: Bone armor** (Woodworking Station, bones and plant fiber, 15 bones for the set): the first set, before the
  forge, from skeleton archers. Less defense than copper (5 against 7) and Swiftness instead of Constitution.
  Bone: Bullets 10% faster and 5% more damage / in all 20% faster and 10% more damage, and 25% bigger (crit stays the
  Tanning Table's, Woodworking sets are about Bullets). The first of the **in-between items**:
  every mob drop makes something between two tiers with a trait of its own (like the Slime Core).

### Off hand items (Done)
The off hand holds **one** of: a second wand, a **focus** (spell augmentations), a **tome** (mana shield) or a
**shield** (health). A staff takes both hands, so none of them (`items/offHands`, `Equipments.fits`).
- **Tomes:** `manaShield = {max, rate, cost}`, a **Ward** bar under the HP that hits drain first (after armor), refilled
  `rate` a second for `cost` mana a point, 2 seconds (`MANA_SHIELD_DELAY`) after the last hit (`Player:updateShield`).
  **Tome of Warding** (Woodworking, 4 blank scrolls and 4 slime gel): 25 shield, 8 a second, 1 mana a point. **Arcane
  Tome** (Woodworking, 4 blank scrolls and 6 arcane dust, iron tier): 50 shield, 12 a second, 0.8 mana a point.
- **Shields:** defense like armor, `hp` max HP, `hpRegen` HP a second, `block` a chance to stop a whole hit (capped at
  75%). **Wooden** (12 oak): 2 defense, +10 HP, +0.2/s, 5%. **Copper** (Forge, 6 copper bars, 4 oak): 4, +20, +0.3, 8%.
  **Iron** (Forge, 6 iron bars, 4 oak): 6, +30, +0.5, 12%.
- **Each off hand item has its own picture** on `tools.png`, the wand parts' sheet (`ToolLook.offHand`): every focus,
  every tome open and shut, every shield. It is held in the hand and is its inventory icon (a tome shut). An item with
  no picture of its own uses the plain one of its kind in its color.

### Body and armor art (Done)
- **The body** is slim and rounded (`animations/skinSheet.lua`): a round 8x8 head, a torso tapering from the shoulders
  to the waist, thin arms with rounded shoulders and hands, long legs ending in a foot. Skins are drawn at single art
  pixels, not 2x2 blocks. This is the style going forward.
- **Skins and armor are drawn by `tools/skinart`** (`lovec tools/skinart <game folder>`, into `assets/art32`), from
  smooth shapes with a palette per skin or material. Hand edited skins (`HAND_EDITED`, the player) are kept.
- **Armor shows on the body** (`Humanoid.setArmor`, through `showEquipment`): each material has a sheet
  (`assets/art*/armor/<material>.png`): one row of the five cells the slots use (helmet head, chest torso and
  shoulder, legs leg, boots leg), each a part's cell 2 layout pixels bigger on every side (`skinSheet.armor`)
  so pieces can stand out of the body. `armor/armor_template.png` shows the body in each cell. The helmet covers the head (face open), the chestplate the
  torso down past the belt (the hips too) with shoulder pieces, the leggings the thighs and shins, the boots the ankles and feet.
- **Skins and armor are 64 art pixels a tile** (`Humanoid.PIXELS`), finer than the blocks, like the tool
  sprites. The skin maker draws every folder's sheets at that size; a hand edited skin painted smaller is enlarged by
  whole pixels. Armor gets a rim light, inner shadows, creases where plates meet and a texture per material (pitted
  bone, hammered copper, brushed iron).
- **Every material has its own shapes:** bone is a horned skull cap, a ribcage over the shirt, clawed shoulders,
  lashed splints and clawed boots; copper a crested dome with green patina, scale mail with a sun disc, round
  pauldrons, smooth greaves and curled toes; iron a pointed helm with a mail curtain, a ridged breastplate, a mail
  skirt, stepped pauldrons, winged knees and pointed sabatons.

### Held items (Done)
The wand or staff and the off hand item show on the player (`Humanoid.setHeld`, `Player:updateHeld`): sprites of
`tools.png` (`animations/toolLook`), riding on the arm bones as extra attachments so they move, mirror and layer with
their arm.
- **The main item is in the right arm** (a right handed body): facing right it is behind the body, the off hand item
  in front.
- **Wands and staves are put together from their parts** (`animations/toolLook`): every rod, core and mote has its
  own sprite on `tools.png` (64 to a tile, finer than the world; the storybook parts). One sprite can be a file of its
  own, `tools/<sprite name>.png` beside the sheet, drawn over its place (`ToolLook` ownSprites): the five glyph cores
  are in `assets/art32/tools/`, and are also their own inventory icons. Each rod is a whole wand or staff with a mount for its core (a cage for two on a
  large rod) and marks sockets for its cores and the orbit of its mote (`animations/toolSprites`), so any part fits
  any rod. A wand's head has a style of its own: Oak and Cactus grow tendrils round the core, Pine and the horn hold
  it in a crown of prongs. A hole is cut into the rod where each core sits as the sheet loads, and cores draw behind
  the rod, so the mount's rim holds them like a set stone (`ToolLook`). The mote circles the core while held, in front of the rod half the way round and behind it the other
  half (`ToolLook.orbit`, `Humanoid.updateHeld`), and sits still in front of it on the icon. A part with no sprite of
  its own uses the plain one of its kind in its color. A built tool's inventory icon is the same parts, turned to
  point up and right. Placeholders come from `tools/partart` (run `lovec tools/partart <game folder>`), generated art
  from `tools/artgen/sprites.py`. Every rod comes from `tools/partart/wandArt.py`, each a file
  in `assets/art32/tools/`.
- **Arms bend at the elbow:** every humanoid arm is an upper arm and a forearm (the skin's arm cut at the elbow), held
  items ride on the forearm. Poses that leave the forearm out keep the arm straight, so enemies are unchanged.
- **Always shown,** held while walking (`HELD_POSES.walk`), posed while casting (`HELD_POSES.cast`): the wand
  points at the target, a focus floats above the raised off hand and bobs, a tome hovers open in front.
- **Shield:** held up in front at chest height, the elbow bent so the forearm is level, raised higher while casting;
  drawn over the torso on both sides. That arm keeps the pose instead of swinging (a "hold" pose over the walk).
- **Staff:** walking it is a cane, straight up and gripped near the top, the hand forward, lifted off the ground with
  every step. Casting it is raised up and forward while the circle builds (`STAFF_RAISE`) and thrust at the target
  when the spell goes off, the hand further down it, the other hand lower still (`STAFF_GRIP`).
- The character screen preview holds the same items in the walk pose (`Humanoid.showEquipment`).
- **Enemies hold them too** (`Zombie:rollTool`, done for apprentice mages): the same art and poses as the player.
  - From level 2 a mage can hold a wand, from level 6 a staff too. The chance is 46% at level 2 and grows 6% a level to 95%.
  - Every part is picked at random from its level's pool (`enemyLevels` on the part, `Tools.roll`): wooden cores up to
    level 7, copper 4 to 12, iron 8 to 18, gold from 13, horn rods from 14. No Slime Core, its arc would make them miss.
  - It is a real tool for them: a staff hits harder, a wand rests less between casts, and a better core gives the
    complexity for more runes in their bullet (Damage, Split, Pierce, Speed, Damage, in that order). `--balance` shows it by level.
  - It drops with its parts 10% of the time. A tower's guards keep theirs through a save.
  - Joined computers see the same gear, the circle being built and a skeleton's bow being drawn (`Enemy:netState`).

### Trinkets and focuses (Done in part)
More creative bonuses: laser speed and width, area growth rate, Split amplification and so on.

- **Slots:** two trinket slots (two different trinkets), on a row under the armor and the hands. **A focus goes in the
  off hand** (there is no focus slot anymore), so it takes the place of a second wand, and a staff leaves no room for it.
  Saves that wore a focus move it to an empty off hand, or back to the bag.
- **Effects:** sets, trinkets and focuses carry the same kind of effect (`items/sets` explains the format): stats,
  defense, resistances, crit, cast speed, mana cost, cooldown, complexity, mana regen, and **spell modifiers** that change
  a form's (or any form's) params when it is cast, optionally only when the spell has something (`when`, like Fire).
- **A focus** can be about an element, a form or casting itself.
- **First ones** (`items/trinkets`): Glass Lens (lasers 40% wider), Sand Hourglass (Area grows 40% faster), Prism (Split fans
  one more), Feather Charm (bullets 30% faster); Ember Focus (Fire 30% hotter, burns spread once more), Lancer Focus
  (lasers +25% damage, 20% wider), Arcane Focus (+20% cast speed, 10% cheaper spells).
- **Where they come from** is decided per item as they are added (structure chests, crafting, rare drops).
  For now camp chests can hold the Feather and the Hourglass, tower chests the Lens, the Prism and the focuses.
- **Gel Ring** (crafted, 8 slime gel and 2 wood at the Woodworking Station): every Bullet bounces once more.
- **Echo Charm** (Forge, 4 bat wings and 2 copper bars, copper tier): enemies within 22 tiles that stand in the dark
  (light 0.35 or less) get a pulsing ring, drawn over the darkness (`echoSight`, `Enemies:drawEcho`). **Bat Wings** drop
  from cave bats (50%). `Equipments.has(equipment, flag)` checks any worn effect for a flag like this.
- **Ghoul Charm** (Forge, 4 cured flesh and 2 copper bars, copper tier): heals 5 HP on every kill, the first gear event
  (`on.kill`). **Cured Flesh** is 3 rotten flesh dried in the Forge (a process, it takes fuel), so zombies' flesh finally
  has a use before the cauldron.
- **Cinder Charm / Rime Charm** (Forge, 4 shards and 2 copper bars, copper tier): +15 fire / frost resistance, and
  Fire burns 15% hotter / Frost slows 30% longer. The shards drop from the elemental zombies (35%): **Cinder** from
  Scorched Zombies (desert), **Rime Shard** from Frostbitten Zombies (snow), so each biome's zombie has a reason to hunt
  it. The shard icon comes from `tools/partart/oldArt.py`.
- **Blight Charm** (Forge, 4 blight shards and 2 copper bars): +15 poison resistance, poison stacks once more. **Blight
  Shards** drop from Rotting Zombies (caves, 35%).
- **Siphon Focus** (Forge, 6 arcane dust and 2 iron bars, iron tier): +2 mana when a spell hits (a 0.2 second cooldown,
  so at most 10 mana a second) and -4 mana regen: mana from fighting instead of waiting (`on.hit` mana).
- **Thorn Charm** (Woodworking Station, 6 cactus and 2 bones, basic tier): deals back 50% of the damage the wearer takes
  (after armor) to whoever did it: a touch, an arrow's archer, an enemy spell's caster (`on.hurt` thorns).

### Trinkets with a perk (Done)
(`items/trinkets`, `Equipments.perks`, `Player:perk`)
Every trinket above changes a spell or a combat number. These change how the wearer moves, sees and lives, so with two
slots they are a choice against damage: one of each is a build. None makes a spell stronger.

| Stage | Trinket | Perk | From |
|---|---|---|---|
| Start | **Firefly Lantern** | Gives off light | Woodworking: 4 fireflies, 2 wood, 2 plant fiber |
| Start | **Magpie Charm** | Items fly to you from 2.5 times as far | Camps up to level 9 |
| Start | **Marsh Treads** | Bog doesnt slow you | Woodworking: 4 willow, 6 plant fiber |
| Copper | **Wing Brace** | One more jump in the air | Forge: 8 bat wings, 3 copper bars |
| Copper | **Drift Seed** | Hold jump to fall slowly (4 tiles a second) | Camps from level 5 |
| Copper | **Plumb Line** | Place blocks 4 tiles further | Forge: 4 copper bars, 3 plant fiber |
| Copper | **Prospector's Loupe** | Ores 12 tiles around you glint through the rock | Slime pits |
| Iron | **Scholar's Lens** | +20% XP | Mage towers |
| Iron | **Stillwater Pendant** | Mana comes back 2.5 times as fast after a second standing still | Mage towers |
| Iron | **Anchor Stone** | Pushes move you 70% less, your own recoil too | Forge: 5 iron bars, 10 stone |
| Gold | **Blood Quill** | Out of mana, spells cost 0.6 HP a point, never the last 20% | Forge: 3 gold bars, 6 cured flesh, 2 bone ink |
| Gold | **Clear Bell** | Burns, poison and frost leave twice as fast | Forge: 5 gold bars, 4 arcane dust |
| Arcanite | **Undying Coal** | A killing hit leaves you at 30% health, once every 3 minutes | Forge: 3 arcanite bars, 8 cinders |
| Arcanite | **Metronome** | Every 5th spell costs no mana | Forge: 3 arcanite bars, 8 arcane dust |

- **Made to meet:** the Anchor Stone weakens the toad's tongue, the Clear Bell its poison, the Marsh Treads cross its
  bog; the Metronome rewards casting four cheap spells and then the expensive one; the Blood Quill goes with the Ghoul Charm.
- **In multiplayer** movement perks run on the wearer's own computer, the rest on the host, light shows for everyone and
  the loupe only for its wearer.
- **Placeholder art:** the icons (`tools/partart/trinketArt.py`).

### Gear events (Done)
Gear can react to what happens, not only change numbers: an effect's `on = {hit, kill, hurt}` (`magic/gearEvents`).
**hit** fires when a spell of the wearer hits a creature (`Form:hit`, the hit before armor), **kill** when an enemy dies
(the same deaths that give the player XP, so burns, automatons and lightning count), **hurt** when the player takes damage
(`Player:damage`, with the source when known: a touch, an arrow's archer, a spell's caster). An entry has a `chance`, a
`cooldown` and what it does: `heal`, `mana`, `leech` (part of the damage as HP) or `thorns` (part of the damage taken dealt
back to the source). Not counted yet: status ticks and lightning jumps as hits.

### Structure loot by level (Done)
A structure's `loot` is a list of **level bands** (`Structures.lootBand`): `{levels = {min, max}, always, pools}`.
`always` entries roll their own chance, a **pool** gives one (or `picks`) of its entries by weight when its chance comes
up, so a chest never holds two of a pool's rare items. A pool with `biomes` is only in structures that stand in one of them.
- **Camp:** levels 1-4 copper, supplies, and in 60% something to wear or hold (a charm, a Copper Mote, a Wooden Shield,
  bone armor), no core and no iron (they would open iron before the forge). 5-9 a Copper Core, copper gear and some
  iron, 10+ iron gear and a little gold. Desert, tundra and marsh camps also hold what their elemental charm is made of,
  from level 5 sometimes the charm.
- **Slime pit:** a miner's chest: gel, torches, sometimes ink, wings, a Gel Ring or an Echo Charm. From level 4 iron and,
  rarely, a Slime Core.
- **Tower:** always one iron part, one trinket or focus and some of the mages' supplies (scrolls, dust, ink), sometimes a
  tome. From level 6 more gold, a Gold Mote and the focuses more often.

`tools/lootGraph` draws every item's sources and uses.

### Boss drops (Open)
Some set items and trinkets are boss drops. Which ones and why is decided once bosses exist.

---

## Still missing (from the planning review)

| # | Gap | Why it matters |
|---|---|---|
| 1 | **Raw materials:** trees (wood), plants or silk (fibre), enemy drops (hides), gems | Every crafting station needs inputs, and they give biomes a reason to visit. **Done:** oak, pine, cactus and tall grass (see `world_utils/flora`), enemy loot tables (empty for now). Still to come: hides, gems |
| 2 | **Crafting core:** recipe registry, a "near a station" check, a crafting screen | Stations do nothing without it. **Done:** recipes on the items (`item.recipes`, see below), stations within interaction distance, a crafting list in the Tab screen by tier and category, Woodworking Station and Forge, bars and rods |
| 3 | **Damage types, crit and status effects** | Forge resistances and tanning crit have nothing to work on yet (elements are decided, see below) |
| 4 | **Light:** torches and light from spells | Night and underground are dark, and deep ores are planned. **Done:** tile light (see Light below). |
| 5 | **Storage and home:** chests, spawn point or bed, the respawn timer | Basic sandbox loop (death itself is decided, see below). **Done:** chests (see Storage below) and the respawn timer. The bed is done too, see Death |
| 6 | **Spawner and enemy roster:** biome and depth buckets, night spawns, enemies that cast runes | Materials and bosses depend on enemy variety. **Done:** spawner(off screen, biome lists, cap, calmer days, temporary spawns), Scorched, Frostbitten and Rotting zombies. Still to come: day animals for hides, enemies that cast runes |
| 7 | **Consumables:** potions from an alchemy station | Mana economy, and a second use for plants |
| 8 | **Sound and onboarding** | Sound effects, music and the first steps are in, with a walkthrough of the first drawn spell |

### Damage types (Done): element runes
Elements are **modifier runes**, by the rule in `rune-marks.md`: a new behavior that makes sense on 2+ forms is a modifier rune.
Tying elements to forms would remove a choice, a fire laser and a frost laser should both be possible builds.

| Rune | Effect | Look |
|---|---|---|
| Fire | Burn damage over time | A flame with a whipping tail, a burning beam, a ring of fire |
| Frost (ice) | Slows the target and shatters: hits on it deal +25% (the Decelerate rune slows the spell itself) | An ice shard, a beam grown over with crystals, a ring of ice spikes |
| Poison | Poison damage over time | A wobbling blob that drips, a pumping beam, a boiling cloud |
| Lightning | Chains to a nearby enemy | A crackling ball, a forked zigzag beam, a net of arcs |
| (none) | Plain damage stays the default arcane type | An orb with a short tail in the color of its runes |

- **Every element changes how the spell looks on every form (Done):** it has its own body, not only a color, drawn as moving noise
  in steps of an art pixel (`magic/spellLook`). Several elements in one spell all show.
- **The runes shape it (Done)**, so a spell can be read by looking at it. A rune says what it does as data (`look = {stretch = 1}`),
  the same ones add up: Speed a longer tail, Decelerate a stubby one, Damage a white hot spiky core, Weaken see-through,
  Focus a bit of both heat and length, Pierce a sharp tip, Rebound rings, Gravity a dark core, Dig turning chunks, Repel a wave in front.
- **Every hit has a short impact (Done):** a puff of flame, flying shards, a splat, crawling arcs, a ring for plain spells.
  Looks only: hitboxes and damage dont depend on any of it. Joined computers see the same.
- **Boss attacks have bodies of their own (Done)** in the same style: a wave curling along the floor, a tumbling molten rock
  (`lookKind` on a boss's spell), a column rising from the ground, and the Unicorn's magic runs through every color (`prism`).
  Warnings are drawn over the dark: magma climbing out of the pools, the rock growing over the golem's head, static closing in on
  the spot of a strike, the line of a dash, light gathering on the horn before a charge. Every lightning bolt is a pixel zigzag.
- **Done:** resistances per element, blocking `r / (r + 50)` of that element like defense blocks plain damage(below 0 is a weakness).
  Armor blocks plain damage, resistances block element damage(burn and poison ticks, lightning jumps, elemental touches).
  Armor pieces can carry `resist`, enemies `resistances`, an elemental touch(`contactElement`, `contactElements`) hurts and leaves statuses.
- **Done:** crit, 5% base chance for 200% damage, spell hits, lightning jumps and every burn and poison tick roll.
- Still to come: forge armor with resistances, biome enemies that resist or are weak to elements, tanning table crit sets.
- **Done:** Fire burns 4/s for 3s(refreshes), Frost slows 40% for 3s, Poison 2/s for 8s stacking to x3, Lightning jumps 50% of the hit
  to 2 enemies within 6 tiles. Damage before an element makes it stronger, Size makes it last longer(or jump further), Weaken weakens it.
  The numbers are in `magic/elements`, the status rules in `magic/statuses`, the look in `magic/spellLook`, the particles in `magic/elementFx`.
- **Each element at most once per circle:** a second Fire rune in the same circle is refused (shown as blocked in the editor).
  Each trigger circle counts on its own, so an OnHit child circle can have its own Fire.
- **Two different elements can share a circle** (`MAX_CIRCLE_ELEMENTS`): a Fire + Frost bullet burns and slows. The editor refuses a
  third, and one in an older spell stays drawn but does nothing and costs nothing. More goes in a trigger's circle.
- **Other runes power up elements through the mana flow,** with the rune-to-rune `affects` that Focus already uses on Split:
  a rune affects the elements placed **after** it, so Damage before Fire makes a stronger burn.

### Light (Done in part)
Tile light, colored (`world_utils/lighting`): every tile around the screen gets a light level and the world is multiplied by it.

- **Sky:** open air above the cave walls is as bright as the time of day (`AMBIENT_LIGHT`), the ground right under it too.
- **Spreading:** light keeps 86% of itself per tile of air and 50% per solid block, so a wall's first block is lit and the ground's inside is dark.
- **Sources:** torches (walk-through, 4 from 1 wood by hand, fall off when their block breaks, interact picks one up),
  the Forge, Arcanite ore (a faint blue glow that shows where it is), a dim glow around the player, and spells.
- **Spells give only a faint glow** in their color (Area a bit more while it lasts, Laser along the beam), so a bullet doesnt light a cave.

### Light magic (Done)
Room for magic in the light system, the user's idea:
- **Done: the Light rune** (a sun glyph, 1 complexity and 1 mana, works on every form). It makes a spell a real light source
  in its color, every Light rune after the first reaches further (`LIGHT_RUNE_GLOW`).
  - **Trap + Light** is a magic torch while the trap lasts (15s).
  - **Self + Light** makes its target glow, the caster or, through OnHit, the enemy it hit. Size makes it last longer.
- **Done: the Block form** (two nested squares, 3 complexity and 4 mana) makes a solid **mana block** in the spell color
  (`forms/blockForm`, `blocks/manaBlock`). With Light it is a magic light source you place with a spell.
  - **Cast directly** it appears in the tile just in front of the hands, where a bullet would start (the hands tile when that
    one is solid). Whoever is in that tile is pushed out: onto it first, else a step to either side, a step up to either side,
    or under it. With no tile or no room for them the cast fails before mana or cooldown is paid.
  - **Triggered** (OnHit → Block) it fills the empty tile in front of the hit surface, where an OnHit bullet would start.
  - **Lasts 60s.** Every Decelerate adds 60s, past 180s (three of them) it is **permanent**: a plain block saved with the map.
    Every Decelerate also adds 4 mana until the block is permanent, so a longer block costs more and a permanent one the most
    (4 / 8 / 12 / 16 mana). Decelerate past permanent adds nothing.
    A timed block is not saved, it is gone after loading. The editor shows a permanent one as "Permanent".
  - **1 hp and no hardness**, any spell clears it. Every Dig rune multiplies its hp by 4. It never drops anything.
  - **Enemies claw at it:** an enemy pushing against one hits it with its touch once per contact cooldown, at a tenth of the
    touch damage (a zombie takes 1 hp a swipe, like a plain spell), setting off its onHit.
  - **Triggers on it:** onHit every time it is damaged, onExpire when it is gone (broken or timed out), permanent blocks too.
    OnHit children are aimed at the attacker: the caster of the spell that hit it, or the enemy clawing at it
    (back the way the spell came when its caster is gone). OnExpire children go the way the block was cast.
    They are cast by whoever made the block and paid from their mana like any trigger. A permanent block saves its spell,
    one the player made always casts from the player (after loading or a respawn too).
  - Only Decelerate, Dig and Light work on it (`BlockRune.allows`), the editor shows the rest as blocked.

### Early game: experience, enemies and structures (Decided)
Enemies get stronger the further they are from spawn and the deeper they are, give more experience, and many of them live in
structures placed by world generation.

- **Experience and levels:** XP from killing enemies (scaled by their level), clearing a structure (when its last guard dies)
  and learning a rune you didn't know. A level up gives **stat points to spend** on the six stats.
- **Enemy levels:** from the horizontal distance to spawn and the depth, like ores get better deeper down.
  An enemy follows the player's rules: its level gives it the stat points a player of that level would have,
  spread by a fixed **build** per enemy type, so its stats scale everything (HP, touch, speed, spell damage, mana, cast speed).
- **A range, not one level:** where an area or structure is level 10, its enemies are 6 to 14, any as likely
  (`Levels.roll`, `LEVEL_SPREAD`, at least one level either way). Never under a structure's `minLevel`. Loot and XP for
  clearing still go by the structure's own level.
- **On top of the stat points** (after a level 1 player cleared a level 10 fortress with bare hands) every level past 1
  gives an enemy +12% health, +10% to touches, arrows and lances, +3% to spells (`ENEMY_LEVEL_*`, `Enemy.scales`). Bosses
  keep their own numbers. An enemy that is hit comes after its player from any distance. `--balance` has a guards table.
- **Done (phase 1)** (`components/stats/levels`): XP to the next level is `100 x level^2` (100, 400, 900, 1600..., was `level^1.5`: about 61 same-level zombie kills to
  level 5 felt too fast, now about 100),
  3 stat points a level, spent with the + on the character screen, an XP bar under mana, enemies show their level.
  Enemies are one level higher every 200 tiles from spawn and every 100 tiles underground, a zombie gives 10 XP x its level
  and puts its points 5:3:2 into Constitution, Strength and Swiftness. A new rune gives 50 XP.
  Constitution now gives +5 HP a point, Strength also strengthens a creature's touch (+5% a point).
  Wisdom gives +5 max mana a point (was +1, the balance report showed it did almost nothing): the three caster stats
  each have a role, Intelligence damage per mana, Wisdom a bigger bar for each fight, Concentration refilling it.
- **Done (phase 2)**, in the open world:
  - **Slimes** (`entities/slime`): big, medium and small, all three spawn; a big one splits into two medium, a medium into
    two small (the halves keep its level). They sit, squash and hop at the player. Surface by day,
    colored by the biome (green, sand in the desert, pale in the snow). They glow faintly (`SLIME_GLOW`), so they show in the dark.
  - **Beetles** (`entities/beetle`): the easy creature of the day. They wander, run at a player they notice, and a hit
    throws them on their back for 1.2s, where they hurt nobody. 22 health, 5 damage, half drop a Plant Fiber.
  - **Bars and levels over enemies** are drawn after the light, so they can be read in a cave. Over one in the dark there is nothing,
    it isnt given away (`Hud:drawOverhead`).
  - **Sight:** every regular enemy goes after a player on the same screen as it (`ENEMY_SIGHT`, `Enemy:notices`). Archers,
    bats and castle knights also need a clear line to them.
  - **Day and night on the surface:** slimes and beetles by day (no beetles in the marsh, its bog hides them), up to 6
    around a player. Zombies (every kind) and skeleton archers only at night: a group every 20s, up to 10 at once, from a
    level range at least one higher (`NIGHT_*`). They **hunt**: they come for the player from off the screen
    (`enemy.hunts`), the first after about half a minute, and jump up walls to 3 blocks high (`ENEMY_CLIMB`). One that gets
    no closer for 20s is replaced once it is off the screen. Whoever's half of the day is over leaves once it is off the
    screen. Caves are the same at any hour.
  - **Cave bats** (`entities/bat`): fly at the player in a wavy line, bite, fly off for a moment and swoop again. Caves only.
  - **Skeleton archers** (`entities/skeletonArcher`): the zombie body with a skeleton skin, keep 5 to 11 tiles away,
    draw a bow and shoot arrows aimed for their arc. Surface at night and in caves. Each one wears every Bone armor
    piece with a 30% chance, 4% more a level up to 80% (real defense, shown on the body), and each piece it wore drops with a 12% chance.
  - **Enemy armor** (`Zombie:rollArmor`): any humanoid enemy class can say `wears = {set, chance, perLevel, max, drop}` to put on that
    armor set's pieces when it spawns. A structure guard keeps its armor through a save.
  - **Arrows** (`world_utils/projectiles`) are real projectiles, not spells: plain damage (armor blocks it), stronger with
    the archer's Strength, they stick in blocks for 3s, and a mana block in the way takes the hit and fires back.
    An archer that cant see the player doesnt shoot, so a mana block wall is cover.
- **Done (phases 3 and 4)**, the structure system (`world_utils/structures`, a `structures/` folder registered like biomes):
  - Each type has its own grid of cells along the world; the seed decides if a cell has one, where, and (surface) only on
    ground flat enough. Rarer types are placed first, none overlap, none within 60 tiles of spawn.
    Worlds made before structures (no `structures` setting) never get them.
  - A chunk being made writes in its part of every structure over it, from the blueprint (one character per block,
    `.` air, a space keeps the world, `,` air with a back wall drawn behind it). Ruins lose some blocks, from the top down.
  - Chests get seeded loot, glyph walls a rune the player doesnt start with, guard spots spawn guards with the
    structure's level. Guards are saved, never despawn, and when the last dies the structure is cleared for good
    (a message and 20 XP x its level).
  - New blocks: stone bricks (need an iron dig cap), cracked stone bricks, planks, a campfire (gives light).
  - **Ruined camp** (about one per 340 columns): broken walls, a plank lean-to, a campfire, a wooden chest, 3 guards
    (the biome's zombies or skeleton archers). **Slime pit** (caves 25 to 100 deep, about one per 320 columns): a pocket
    with 6 slimes and a copper or iron vein. **Mage tower** (about one per 940 columns): three floors joined by a
    stairwell of ledges, torches, 4 apprentice mages, an iron chest and a glyph wall at the top.
  - **Apprentice mage** (`entities/apprenticeMage`): the first real caster, keeps its distance and builds a cast circle
    for a fire or frost bullet, its points go into Intelligence and Concentration.
- **New enemies:** Slime (hops, splits into two small slimes when killed), Cave bat (flies in caves, swoops),
  Skeleton archer (keeps its distance, shoots arrows), **Apprentice mage** (the first real caster: builds a cast circle, casts a simple spell).
- **Structures**, placed from the seed per chunk like ores and trees, laid out from blueprints. Their guards spawn once,
  **a cleared structure stays cleared** (saved with the map), the open world spawner keeps making normal enemies:
  - **Ruined camp** (surface): broken walls and a campfire, zombies or skeleton archers around a wooden chest.
  - **Slime pit** (caves): a cave pocket full of slimes with an ore vein.
  - **Mage tower** (surface): a stone tower with apprentice mages on its floors and a glyph wall at the top, clearing it teaches a rune.
  - **Knights' castle** (plains): zombie knights in pairs and the Knight Lord in his hall, see Bosses.
- **Dressed-up early structures**: the camp has a thatched shelter open at the sides, a bedroll, crates and bones, and stands on
  its biome's own ground (`{filler = true}`). The slime pit has slime on the floor and ceiling, glowing mushrooms and an old mine's
  beams. The mage tower has a pointed slate roof, windows, bookshelves, desks and banners. The unicorn lair has pillars, moon
  crystals, tapestries and a round window. The pieces are blocks like any other in `blocks/structureBlock` (`decor = true`), only
  walk-through: Dig spells break them and other spells fly past(`Form:reaches`), they drop themselves, can be placed, and
  Shift+interact picks them up. Nothing can be placed over them. Drawn by
  `tools/partart/structureArt.py`. A blueprint keeps its width when it changes, that decides where it stands in every world. New
  rows go on top.
- **Shapes, not boxes**: a structure can have `layouts`, and each place picks one that fits its
  ground. Camps are a two-floor house, a lookout on stilts or a ruin with a cellar. Slime pits are a winding shaft, two caverns
  joined by a mine or a dome with a rock in the middle. Mage towers are a slim tower with a wide top, two towers with a bridge or a
  stepped keep. Each also comes mirrored. The unicorn, golem, toad and phoenix halls got a vaulted roof over the same floor, so
  their fights have at least the room they had. Every layout has the guards, chests and glyph walls of the first shape. A test
  walks all of them(jumps of 4 up and 4 across) and fails when something cant be reached or left.
- **Late structures stay away from the start** (`away` on the structure): the castle at least 600
  tiles, the phoenix fortress and the toad hollow at least 1000. Measured on 40 worlds, the nearest is usually about 770, 1140
  and 1290 tiles away (before, a quarter of worlds had a fortress within 220).
- **Build order:** 1) XP, levels and enemy levels, 2) slime, bat and skeleton archer in the open world, 3) the structure system
  (blueprints, new blocks, guards and cleared state, chest loot), 4) the camp, slime pit and mage tower.

### Storage (Done)
Chests (`blocks/chestBlock`, `ui/chestPanel`), opened with the interact key next to the inventory, rows as wide as the inventory:

| Chest | Rows | Made from | Station |
|---|---|---|---|
| Wooden Chest | 4 | 12 wood | Woodworking Station |
| Iron Chest | 6 | a Wooden Chest + 8 iron bars | Forge |
| Arcanite Chest | 10 | an Iron Chest + 8 arcanite bars (it glows faintly) | Forge |

- **Names:** Rename on the chest's screen gives it a name (up to `CHEST_NAME_LENGTH` letters, an empty one takes it off). It shows
  over the chest and in a bound automaton's lists of chests, for joined players too, and is gone when the chest is broken.
- **Only an empty chest breaks**, so a stray spell never scatters what it holds.
- **Crafting uses every chest within interaction distance**, nearest first, then the inventory, so what you carry stays with you.
- **Moving items:** Shift+click sends a stack between the chest and the inventory. The chest has Store all, Store matching
  (only items it already holds) and Take all. **Quick stack** on the inventory sends every item to any chest in reach
  that already holds that item and has room.
- **Locked slots:** Ctrl+click locks an inventory slot (saved with the inventory). Storing to chests leaves locked slots and the hotbar alone.

### Caves (Done)
Caves are a network (`world_utils/caveNetwork`), not noise streaks: **hubs** (big lumpy chambers, wider than tall)
joined by winding **tunnels**, **tendrils** curling off the hubs, **entrances** climbing from hubs near the surface up to
it, and small air pockets in the rock.

- The world is cut into regions of 96 tiles. A region's hub comes from the seed and its position only, so neighbors agree
  on the tunnels between them (a tunnel to the right, below or down-right belongs to the region it starts in).
- Each region is carved once into a grid of open cells (its features and its neighbors'), so generating a tile is a lookup.
- Biomes set it in `caves`: `startDepth`, `hubChance`, `hubSize`, `tunnelWidth`, `tendrils`, `entranceChance`, `pockets`.
  Surface biomes have hubs of 7.5 to 13 tiles (desert 6 to 10.5) and entrances (plains and snow 45%, desert 30% of the hubs
  within 80 tiles of the surface), the underground layer 9 to 16, the deep layer 12 to 21.
- Trees and plants only grow on ground: a column where a cave opens to the surface stays bare (`isBare` in
  `world_utils/generator`), like a pool.

### Death (Done)
What dying costs is a rule of the world (`world_utils/deathRules`), picked when it is made and saved in its settings:

| Rule | On death |
|---|---|
| Gentle | Nothing lost, back after the respawn timer |
| Normal (picked at first) | Weakened: back with half health and mana, and mana comes back at half speed for 2 minutes |
| Hard | Weakened, and the bag falls where the player died. What it wears and holds stays on |
| Hardcore | Final: the owner's death deletes the world, a joined player's only their own character |

- **The weakness never stacks**, dying again starts it over. It counts from the moment of death, so quitting doesnt skip it.
- **A dropped bag stays** until someone takes it, unlike other drops (5 minutes). In a shared world anyone can.
- **Hardcore deletes at the moment of death.** "Load last save" is off in such a world. Its joined players can join again as a
  new character. On a dedicated server nobody owns the world, so it is never deleted.
- A world without a rule is Gentle. A server sets it with `death = Hard` in server.txt. A mod adds one with `DeathRules.add`.

**Bed (Done)** (`blocks/bedBlock`): 10 wood and 8 plant fiber at the Woodworking Station. Using it makes it the place that
player comes back to, each picks their own and several can share one. Broken or walled in, they come back at the world's start.
The start itself never moves, as enemy levels grow with the distance from it.

**Sleeping (Done)** (`world_utils/sleep`): using a bed at night also lies the player down. Once half of the players in the world
(`SLEEP_PART`) lie in one for 3 seconds their screens go dark and it is just after dawn for everyone.
- **Getting up:** moving, casting, a hit, a broken bed or using it again. Nobody sleeps by day or during a boss fight.
- **What the skipped night does:** crops and saplings grow over it. Meals, potions and the weakness of dying keep the time they
  had, so sleeping neither wastes nor cures them (`Sleep.TIMERS`, a mod adds its own). Forges, automatons and mana don't work ahead.
- **Shared worlds:** half is enough (decided by the user), so one of two or two of three. Those still up keep
  seeing and are told how many sleep. The host decides and jumps the clock.

### Mana network (Decided, base automation)
Mana powers the base the way it powers spells: a battery stores it, conduits carry it, blocks around them use it.

- **Mana battery** (2x2 tiles): stores mana and shows how full it is (the mana effect filling it up). It is the controller of
  a network and reaches **5 tiles** around it.
- **Mana conduit** (1 tile): extends the network, it also reaches 5 tiles. A battery and conduits within reach of each other
  are one network, linked by **range only** (beams pass through blocks). A beam of the mana effect is drawn between linked nodes.
- **Consumers** connect to the nearest node in reach, with a beam to it.
- **Owner** (multiplayer): a network belongs to the player who placed its nodes (saved on each node by player name).
  Only the owner fills its batteries, is fed by them, and keeps their mana blocks up with it. Placing a node or
  powered station in reach of another player's network is refused ("Another player's mana network"), so networks of
  two players never join. A network nobody owns yet belongs to the first player who connects to it.
- **Filling it, from the player:** while the player is in reach of a node with full mana, the mana they regenerate goes into
  the network instead of being wasted, with a beam from that node to the player.
- **Filling it, from the world: ley lines.** Lines of mana running through the world, made from the seed as random lines
  scattered everywhere (through rock and sky alike). They are invisible unless the player wears **Ley Goggles**, an item that
  shows them. A network node on a ley line taps it and fills the batteries by itself, **wider lines give more mana a second**
  (a range from thin to wide lines).
- **The Mana Controller** (`blocks/manaController`, `ui/controllerPanel`): the heart of a network. Batteries, conduits, powered stations
  and anchors **only work when their network holds a controller** (`ManaNetwork.isOn`), and every player has **one at most**, so one
  network each. Without it nodes keep their mana and do nothing, their tooltips and screens say so, and their links show faintly.
  - Forge tier 2: 20 stone, 6 copper bars, 4 arcane dust. It holds 1,000 mana itself, enough to start with before the first battery.
    All mana fills it before any battery and is taken from it after them, so it stays full the longest.
  - Its slots take **Automaton Cores** (see Bound automatons). Its screen shows what the network holds and what went in and out in the
    last second. Only its owner uses it, and it isnt picked up or broken with cores inside.
- **The Remote Node** (`blocks/remoteNode`, `ui/remotePanel`): placed at a far base it joins its owner's controller **from any distance**, with
  everything linked to it, both ways: the far base uses the network's mana, and its batteries and ley lines feed it.
  - Forge tier 5, after the Magma Golem: 4 arcanite bars, 2 gold bars, 2 mana conduits, 10 stone.
  - It takes `REMOTE_NODE_UPKEEP` (0.01) mana a second for every tile to the controller, so 1 a second for 100 tiles, from the
    controller's network. When that cant be paid the far side goes off, until the controller's own side holds 10 seconds of it.
  - One is enough for a place, more of them there cost nothing. Joined to the controller by conduits it is free as well.
  - It doesnt keep the far base running while its owner is away, a Chunk Anchor there does.
- **Feeding the player** (a toggle in the battery and controller screens): while the player is in reach, spells are paid from the network
  first and from the player's pool when it runs out.
- **First consumers:**
  - **Spell mana blocks** (the Block form) in reach have their lifetime topped up from the network, so a base wall stays up.
    Damage they take is paid in network mana instead of HP, **unless the player dealt it**, which hurts the block as usual
    so the player can still take their own walls down.
  - **Bound automatons** (see Bound automatons): their mana is filled from it, and every one after an owner's first takes upkeep.

### Spell scrolls (Decided)
A spell bound into an item, so a spell can be carried, given to a machine or kept without a spellbook slot.

- **Blank Scroll:** a crafted item, the paper a spell is bound into. (Proposed: 2 Plant Fiber by hand.)
- **Scribe's Desk:** a new station where spells are bound. Its screen lists the player's spells; with a Blank Scroll
  in its slot, picking a spell binds it and gives a **Bound Scroll**. Binding costs nothing more than the blank scroll.
  (Proposed: 10 wood and 4 Plant Fiber at the Woodworking Station. Later scroll features, like copying, can live here.)
- **A Bound Scroll holds a snapshot** of the spell (its data in the stack, like a wand's parts): editing the spell in
  the spellbook later doesnt change scrolls already bound. Its **tooltip shows the spell in it**: its name, form, runes,
  mana cost and complexity.
- **Casting one:** held in the hotbar, **right click** casts the scroll's spell, like the cast button with a spellbook
  spell (wind-up, held to repeat), paid from the player's mana. (Proposed: the scroll is not used up.)
- **Done** (`items/scrolls`, `blocks/scribesDesk`, `ui/scribePanel`, `ui/slotWidget`): Blank Scrolls (2 Plant Fiber by hand), the
  Scribe's Desk (10 wood and 4 Plant Fiber at the Woodworking Station), Bound Scrolls with the spell in their tooltip, cast with
  the place button and not used up.

### Spell Turrets (Retired)
There were 15 blocks that cast a scroll at enemies in sight, paid by the network. Bound automatons with a Damage spell guard
instead, so having both was one system too many.

### Powered stations and the mana effect
- **Powered stations** (done, step 7, see below): processing stations work over time, mana replaces their fuel,
  doubles their speed, unlocks recipes and lets them use the chests next to them.
- **The mana effect:** one shader (`manaShader`) drawn **smooth at screen resolution**, flowing over time, a deliberate
  contrast with the pixel art (a style snapped to 2 pixel blocks with banded colors was tried and dropped). It is reused
  for the battery fill, the beams, and later mana spell effects.
- **Done (step 1):** the mana effect (`world_utils/manaShader`: a filling liquid and a beam, smooth), big blocks (`blocks/bigBlock`: an anchor and parts that point
  back at it, placing checks the whole footprint, breaking drops one item, parts in another chunk save and load on their own)
  and the Mana Battery as the first one: placed, broken and saved with its mana, its window shows the fill and glows at
  night (the `battery 60` dev command fills the one under the mouse).
- **Done (step 2)** (`world_utils/manaNetwork`, `ui/batteryPanel`): batteries within 5 tiles of the player (from their edge)
  are one buffer. A full player's regen goes into the nearest one with room, with a beam from the player. Every spell
  payment goes through `ManaNetwork.available` and `ManaNetwork.pay`, so batteries with **Feed the player** on pay first
  (nearest first, a beam to the player) and the pool pays the rest. Interacting opens the battery screen: a tank of the
  mana effect, the batteries in reach and the Feed toggle (saved with the battery). Recipe: 8 iron bars and 16 stone at
  the Forge.
- **Done (step 3)** (`blocks/manaConduit`): the **Mana Conduit** (1 tile, walk-through like a torch, picked up with the
  interact key, 2 for 2 iron bars and 4 stone at the Forge). Batteries and conduits are network nodes: two link when their
  edges are within 5 tiles, linked nodes are one network. The player joins through the nearest node in reach and its
  whole network's batteries are their buffer, the beam to the player comes from that node. Beams show only the shortest
  links that join every node (a minimum spanning tree), not every pair in reach. The map keeps a list of every node, and a
  chunk holding a node never unloads (the save lists those chunks and loads them with the world), so a network works
  however far it reaches. Nodes are linked again only when one is added or removed.
- **Done: simulated chunks** (`world_utils/simulation`, `blocks/chunkAnchor`, `ui/anchorPanel`): chunks that keep
  **running while the player is away, simulated but not drawn**. A chunk holding a **Chunk Anchor** or a machine
  runs for free. Batteries and conduits only keep their chunk *loaded* (so the network holds together), nothing in it
  runs, otherwise a line of cheap conduits would keep any chunk running. A **Chunk Anchor** (a network node, 6 iron bars, 2 gold bars and 12 stone at the Forge) also runs the chunks around
  its own, a radius of 0 to 2 chunks set in its screen (radius 2 is 5 x 5 chunks), for **0.5 mana a second per extra
  chunk** from its network; without the mana only its own chunk runs. A running chunk stays loaded and has hitboxes of
  its own, so enemies, drops, arrows and spells in it move and collide; **nothing spawns there** (the spawner stays
  around the player, and spawned enemies far from the player still despawn). Blocks with an `update` are ticked near the player
  or in a running chunk, which is how machines (a furnace) will keep working. The **minimap** (M, `ui/minimap`) shows the blocks
  around the player, a pixel a tile in the average color of each tile's art (ores in their nugget color). It shows
  **only what the player saw lit on the screen** (`world_utils/explored`), as it looked last, so digging in the dark or
  standing over a vein gives nothing away. Saved for the world's owner, a joined player's lasts until they leave. Two options: the **chunk grid**, and the **anchor chunks** (the chunks kept running, with the anchors'
  mana a second), which also outlines them in the world.
- **Done (step 4)** (`blocks/manaBlock`, `forms/blockForm`): a mana block within 5 tiles of a network node is a consumer.
  A timed one's timer is kept full while the network pays its upkeep, **about 0.067 mana a second** (the price of the time
  a Decelerate rune buys, `MANA_BLOCK_UPKEEP`), so base walls stay up. Damage a mana block takes is paid **1 mana a point**
  from the network instead of its hp (a short beam from the nearest node shows it), what the network cant pay hits the hp,
  and **the network owner's own hits always hurt it** (other players' hits are paid by the network like an enemy's). onHit still goes off on every hit. Its tooltip says whether it is timed
  (seconds left), kept up by a network or permanent.
- **New engine piece: big blocks.** The battery is the first block bigger than one tile: one block owning several cells,
  placed only where they are all free, broken as one and saved once. Later machines reuse it.
- **Numbers (for now):** a battery holds **10,000 mana**, a point of damage to a mana block costs **1 mana**.
- **Several batteries** in one network are one shared buffer: mana goes in and out through the nearest battery with room
  (or with mana), and the network has the sum of them all.
- **Done (step 7): processing stations** (`items/processing`, `ui/processPanel`, `registerProcess`): *making* things
  stays the instant crafting list, *processing* materials moves into the station and takes time. The Forge smelts: ore in
  its input slot becomes bars in its output slot, 3 ore a bar, 5 s each. **Unpowered** it burns wood from its fuel slot
  (a piece lasts 10 s, two bars). **Powered** (a network node in reach with mana) it uses 1.5 mana a second instead of
  fuel, works twice as fast, can do the processes that need mana (**arcanite only smelts powered**), and takes ore from
  the chests next to it and puts the bars in them, so in an anchor's chunks it runs while the player is away. Its slots
  are saved, it doesnt break while anything is in it. Smelting left the crafting list.
- **Done (step 6): ley lines** (`world_utils/leyLines`): regions of 200 tiles, most with a nexus, lines joining
  nexuses right, under and diagonally in gentle bends, about one line every 200 tiles, through rock and sky alike.
  Thin (60%, 1.5 tiles), medium (30%, 2.5 tiles) and wide (10%, 4 tiles) lines give **2, 5 and 10 mana a second**.
  A network node standing on a line (any tile of it) taps it: the network's batteries fill at the line's rate, **each
  line counted once per network** however many nodes are on it, different lines add up. Tapping is bookkeeping, it
  works wherever the network is loaded. **Ley Goggles** (a trinket, 4 copper bars and 2 plant fiber at the Forge) show the
  lines in the mana effect tinted violet, and conduit tooltips say what line they stand on and what the network gets;
  the battery screen shows the network's ley line mana a second.
- **Build order:** 1) the mana shader with the pixel toggle and big blocks, 2) the battery (storage, fill, screen, player
  overflow), 3) conduits and networks (linking, beams), 4) mana block upkeep and damage, 5) spell scrolls and the Scribe's Desk (and Spell Turrets, retired since),
  6) ley lines from the seed and the Ley Goggles, 7) station crafting and powered stations.

---

## Early game review (up to the first boss)

A new player's first hours, walked through the code as it is (with the testing switches off):

1. **Spawn:** 100 hp, 100 mana, an empty inventory, Bullet, Damage and Dig known. Bare hands dig cap 10: dirt, sand,
   snow, sandstone, not stone.
2. **Wood:** trees for wood, 10 makes a Woodworking Station by hand, torches from wood.
3. **First wand:** rod, Wooden Core, Wooden Mote and the Arcane Table, about 38 wood. Dig cap 15 opens stone and copper.
4. **Night 1:** zombies and skeleton archers, more and stronger than anything by day. Kills give only XP, death sends the player back to their bed or the world's start (see Death).
5. **Day 2:** 20 stone and 4 wood make a Forge, copper from 20 deep, smelted with wood. Copper armor, a Copper Core
   (cap 21) opens deepstone and iron.
6. **Day 3+:** iron armor, the Iron Core (gold), and the whole mana network unlocks (the battery is 8 iron).
7. **Then gold**, the Gold Core opens deep gold. Arcanite needs a cap 36 core, a **later game** core that doesnt come
   from the first boss (it is the Magma Golem's drop, see Bosses).

Gaps found, and what was decided:

| # | Gap | Decision |
|---|---|---|
| 1 | No first boss: arcanite and everything after are blocked | The Unicorn, a ley beast holding Laser (see Bosses) |
| 2 | Rune learning is slow (mage tower glyph walls only) | Glyphs go in **boss arenas**, wait for bosses. Some runes are **boss only** (Laser) |
| 3 | Enemies drop nothing | Slimes: **slime gel** (torches, early ink) and rarely a **slime core**. Skeletons: **bones**. Zombies: **rotten flesh** (healing potions, see Alchemy) |
| 4 | The starting spellbook has spells using runes a new player doesnt know | **Done:** a flag (`TESTING_SPELLBOOK`): the full testing book while on, Bullet + Dig and Bullet + Damage when off |
| 5 | No bed or spawn point, death has no weight | **Done:** Death, above |
| 6 | No guidance for the first steps | **Done:** First steps, below |
| 7 | Long wood grind before the first wand | Tuning, open |

**First steps (Done)** (`ui/goals`, `SpellEditor:lesson`): a new player gets one small goal at a time under the health bars:
wood, Woodworking Station, Arcane Table, wand parts, wand, torches, Forge, Copper Core, a spell of their own.
- **Goals look at the player**, they dont wait for events: any order works, and what is done or stands in a friend's base is
  skipped. The missing ingredients come from the real recipes, so tuning a recipe changes the text too.
- **A new world starts where wood grows** (`START_WOOD`, 40 columns to each side): another seed is drawn until one fits. Where a
  player has no wood around, the first goal says which way and how far the trees are.
- **The first spell** is walked through in the editor once the player has ink(New, a slot, trace Damage, place, write), each
  step read from what is in the editor. Skip ends it.
- Progress is kept with the character's knowledge(`knowledge.goals`), each joined player has their own. "Show first steps" in
  the settings turns it off. A mod adds goals with `Goals.add`.

**Ink (Done)** (`items/inks`, `Spell.inkPower`, `Spell:writeInk`, the spell editor): **every rune has its own ink**
(its drawing's `ink`, the form's too). The editor works on a draft: a rune placed is pending, "Write with ..." gives every
pending rune that ink and uses one ink item, the runes written before keep theirs, so a spell can mix inks. A draft with
only runes taken out is written for free, an unwritten draft is dropped. The info panel lists each rune's quality and
ink. Slime Ink (power 0.8, 2 slime gel by hand) and Bone Ink (power 1.0, 2 bones and 1 gel by hand, a placeholder for
the better inks). Inks are saved with the runes, a copy has none, a Bound Scroll keeps them. Ink changes no costs.
**Split counts are decimal:** a Split adds its gain times its strength (quality x ink), one Split at 70% in Slime Ink
makes 1.56 projectiles, two make 2.43. A cast fires the whole part and the rest is the chance of one more, rolled every
volley. A held laser gets the extra beam every time instead, at that part of the damage and thinner (1.56 is a full beam
and one at 56%), so a hold isnt decided by one roll.
Runes are inscribed with ink. A rune's strength is its drawing quality times the ink's power
(`Rune.strength`), so a 100% rune in slime ink is weaker than a 100% rune in a better ink.
- **Used when inscribing:** saving a spell in the editor costs ink for every rune; the spell keeps the ink it was
  written with until it is rewritten with another.
- **Spells without ink** (existing saves, the starting spells) count as slime ink.
- **Proposed tiers:** Slime Ink (power 0.8, slime gel), a middle ink (1.0, from bone ash), a late mana or arcanite ink
  (about 1.2, from a powered station).
- **Done: Arcane Ink** (power 1.1, by hand: 3 arcane dust and 2 bone ink make 2, iron tier). **Apprentice mages** drop
  **Arcane Dust** (1-2, 70%) and sometimes a **Blank Scroll** (20%), so mage towers feed the ink line between bone ink and
  the late ink.

**Drops (Done):** slimes drop 1 gel (small 60%), medium 1-2, big 2-3; skeletons 1-2 bones (80%); zombies and their
variants rotten flesh (60%). Wood and gel make 8 torches. The Slime Core: dig cap 23, +7 complexity, Gravity and one
more bounce on main circle Bullets, a curve on main circle Lasers (`main` spell modifiers, see `Spell.applyMods`).
- **Slimes:** slime gel. Proposed: wood and gel make 8 torches (wood alone still makes 4), and gel makes Slime Ink.
  Rarely a **Slime Core**: a wand core between copper and iron (dig cap about 23, complexity between), that adds
  **Gravity** to every spell of the main circle (arcing, bouncing shots). Drops from **2% of medium slimes and 1% of
  big ones** (a big slime splits into two medium ones, so it gets more chances that way).
- **Skeletons:** bones. Proposed uses: bone ash for the middle ink, a bone mote with crit chance, light bone armor
  before copper.
- **Zombies:** rotten flesh, for healing potions (see Alchemy).

**Rune pacing (proposed):** until bosses exist, mage tower glyph walls keep teaching the common runes, the strong ones
(Laser, and probably Repeat, Trap and the triggers) are boss only.

## Bosses (design)

**Knockback works on every boss** (`Boss:push`, `BOSS_PUSHED`), by weight: the unicorn takes all of it, the phoenix 80%,
the storm 70%, the Knight Lord 60%, the golem and the toad half. Never faster than 10 tiles a second, and never out of its
arena. Flying ones are shoved up and down too. A charge or a dash with the blade is slowed by hits from the front, to half
at most; leaps, swoops and the storm's dash dont care. Plain bolts slow a walking boss, Repel holds it off.

**Every boss holds a rune.** Each boss fights with one signature rune, so the player sees it at work before learning
it, and its lair has the glyph wall that teaches it. Every boss has:
- **A signature rune:** used in the fight, taught by the lair's glyph wall.
- **A lair:** unbreakable, placed by world generation, with a **summoning altar** inside. The boss only comes when the
  player uses the boss's **summoning item** on the altar, so the player picks when to fight.
- **A set of wand parts:** a core, a rod (for wands and for staves) and a mote, see Boss drops below.
- **Telegraphed attacks:** its casts show a circle before they go off, like the player's.

**Three families:**

| Family | Who | Lair | Teaches | Drops |
|---|---|---|---|---|
| **Ley beasts** | Creatures soaked in ley line mana | Where ley lines cross, each beast has its own crossing rule | **Core and form** runes, things its body does (the unicorn's horn beam is Laser) | Body parts as wand parts |
| **Elementals** | Creatures made of one element | In that element's own ground (the golem's magma hall in the deep layer) | Its **element** rune | Cores |
| **Renegade mages** | Casters who went too far, using the enemy spell system (like the Apprentice) with longer combos | Sanctums, bigger mage towers | **Modifier and trigger** runes (Repeat, Trap, the triggers), the "how to combine" runes | Caster gear (staves, foci, the Twin Sigil) |

Ley beasts come first, mages later: a creature fight is easier to read than a duel, and combining runes is later game
knowledge.

### The first boss: the Unicorn (ley beast) (Done)
(`entities/unicorn`, `structures/unicornLair`, `blocks/summoningAltar`, the Infusion Table in `blocks/stationBlock`)
- **Rune:** Laser, its horn fires beams. The lair's glyph wall teaches it, **sealed until the Unicorn is beaten**.
  Laser is never taught anywhere else (a structure's `glyph` is a boss rune, see `Structures.bossRunes`).
- **Lair:** an unbreakable hall of Lair Stone, 38 tiles inside and 9 high, the way in on the right, two torches, the
  altar in the middle and the glyph wall in the left wall. Built where two **medium or wider** ley lines cross
  (`LeyLines.crossings`), from 10 tiles above the ground to 5 below, at most one per 1200 columns (`LAIR_CELL`).
  Measured on 5 seeds: one every 1,900-5,000 tiles, the nearest 67-3,665 tiles from spawn.
  (A first count of **wide** lines meeting found one every 20,000-80,000 tiles, too rare, so "strong" is medium or wide.)
  Lair stone fills down to the ground under the hall (dirt under the step outside), so it never stands over a slope
  (a structure's `fill`).
- **Summoning:** a **Mana-Infused Hay Bale** on the altar (the interact key, from anywhere in the inventory). One Unicorn
  at a time, it can be called again after it is beaten. Summoning **seals the way in** with Lair Seals (unbreakable,
  `blocks/lairSeal`): neither the Unicorn nor the player gets knocked or walks out. They open on their own once the lair
  has no living boss (beaten, or gone back after the player died) and arent saved, a loaded world has the way in open.
  - **Hay Bale:** 9 Plant Fiber at the Woodworking Station.
  - **Infusion Table:** 20 wood and 4 iron bars at the Woodworking Station. A processing station with no fuel slot, it
    only works on a mana network: a Hay Bale takes **1000 mana over 20 seconds** (a process can have its own mana,
    `Processing.manaRate`), and it waits when the network runs dry.
- **The fight** (no second phase, but under half health it rests less and less between attacks, down to 40%). It keeps 6-11 tiles away, never leaves its arena (18.5 tiles each way from the altar),
  and picks any attack but the last one:
  - **Charge:** it scrapes its front right hoof twice, then runs horn first (15 tiles a second, 45 damage) through its
    player (one hit a charge, `Boss:runThrough`) until a wall or the arena edge stops it, and stands dazed for 0.8 seconds. It only charges with 5 tiles of room ahead.
  - **Horn beam:** a cast circle builds at its horn, then a Laser with two Speed and a Damage is held low across the arena for 1
    second (11 damage every 0.2 seconds, 31 tiles; without the Speed it ended after 14). Jump over it, or hide behind a block.
  - **Stomp:** it rears with a cast circle at its hooves, and lands sending a ground wave each way along the floor: a
    Bullet with Size, Size, Repel and three Damage (21 damage). Jump over it, or a block stops it. (No Gravity, a falling
    bullet ends on the floor, and no Pierce, it would go through blocks.)
  - 2000 hp, for an iron wand with all six slots full (26 seconds of hits, 46 with two Damage runes; it was 450, 6 seconds). A
    health bar across the top of the screen. It leaves when the player dies or goes 45 tiles from its altar,
    and isnt saved (a fight isnt picked up again after loading).
- **Drop:** a part of its set (see Boss drops), 400 XP,
  and the lair is cleared (structure XP, the glyph opens). Horn rods are made for Lasers:
  - **Unicorn Horn Rod:** +10% beam damage, x0.9 mana cost, x0.8 held beam mana cost.
  - **Large Unicorn Horn Rod:** the rod's effect squared (+21% beam damage, x0.81 mana cost, x0.64 held beam mana
    cost). The beam modifiers are part spell modifiers, they come from the main hand only, so a second horn wand in the
    off hand only adds its mana cost.
- **Not from the unicorn:** the arcanite tier's cap 36 core, it comes from the Magma Golem.
- **Art:** Lair Stone, the altar and the hay icon come from `tools/partart/oldArt.py`.

### An optional boss: the Knight Lord and his castle (Done)
(`entities/knightLord`, `entities/castleKnights`, `structures/knightCastle`, `blocks/throne`)
- **Where it fits:** early game, between the unicorn and the golem, in iron and gold gear. A side stop with bonus loot and a
  glyph: nothing after it needs it. (Mid-game starts after the golem.)
- **Castle:** in the plains, about one per 900 columns that have them, two floors of unbreakable stone. Three pairs of
  knights and an archer, never under level 7, and two iron chests with iron, gold, and a chance of gold wand parts, a shield,
  a focus or a trinket.
- **Rune:** Block. In worlds with castles mage towers dont teach it.
- **Shield knight:** its raised shield lets only 15% of a hit from the front through. It turns slowly, and lowers the
  shield to bash (14 damage) and for 1.2 seconds after. Hit it from behind, from above, around a bash, or with areas, traps
  and burns, which go around the shield.
- **Lancer:** stays behind its shield knight and thrusts a lance that stretches to 5.5 tiles, past the shield (13 damage).
  It stops aiming 0.3 seconds before it comes, and a block stops the lance.
- **Knight Lord:** sits on his throne until every guard is dead and a player walks up, no summoning. The way in is sealed
  while he fights, and he sits down again when nobody is left to fight.
  - Every attack has its own answer, so it isnt all jumping (he was too easy that way):
  - **Cleave:** the sword goes up, then hits 4 tiles in front of him (55 damage). Whoever is still near gets another, he turns to
    them first, and a third under half health. Get away from him.
  - **Leap** (at a player further away): he comes down where they were when he jumped, 70 damage 2.5 tiles to each side. The floor
    glows there. Run out from under him, his sword stays stuck for 0.9 seconds.
    The sword comes down `leapHang` seconds after the top, in `leapSwing`: `--tune-leap` changes both live(tools/leapTune).
  - **Oath fires:** his sword goes into the floor, and fires (50 damage) come up through the hall 4 tiles apart, one of them under
    his player, then a second row in the gaps. Too high to jump: step 2 tiles, twice.
  - **Wall:** a cast circle, a wall of 4 mana blocks (25 hp each) comes up behind his player, then by turns:
    - **Slash:** he casts the bolt at whoever the wall keeps there. Jump over it.
    - **Rush:** he charges (70 damage) through everyone in his way up to the wall, his blade ahead of him cuts too. Jump over him. What stops him leaves
      him dazed for 1.3 seconds.
  - **Bolt:** a cast circle, then a fast cut of light along the hall, also without a wall.
  - **His sword tells what comes:** red light gathers in it before every attack, each attack comes from it, and it is dark
    while he is dazed, the time to hit him. The cleave's trail reaches as far as it hits, and fire rises where his knights
    will stand. The unicorn is the example for this: few effects, all from one spot.
  - **At half health** he calls a shield knight and a lancer, once, with 30% of a castle knight's health. His spells pass through them.
  - Like the unicorn he rests less under half health (`Boss:restTime`, down to 50%).
  - 3000 hp, for spells with all six slots full (it was 650, tuned for two Damage runes, and after enemies got health per
    level one of his knights took longer to beat than him). The unicorn is too, the later bosses are still tuned for two or three. He can only be beaten once per castle, another castle has another lord.
- **Drop:** 600 XP and a part of his set (see Boss drops), the rune and its tracing guide.
- **Placeholder art:** `tools/partart/castleArt.py` (lance, greatsword, thrones, his armor, the castle tiles).

### Trying a boss (Done)
`lovec . --boss Unicorn` or `KnightLord` (`tools/bossFight`) starts at that boss's lair with its guards dead, a character of the level,
gear, runes and spells players meet it with, and its summoning items in the bag. The world has no name and is never saved.
`BossFight.SETUPS` has a setup for each boss, only the Knight Lord so far. Not in tester builds.

### The second boss: the Magma Golem (elemental) (Done)
(`entities/magmaGolem`, `structures/golemLair`, `blocks/magmaBlock`; what both bosses share is `entities/boss`)
- **Rune:** Fire. Only its lair teaches it, mage towers dont any more.
- **Lair:** an unbreakable basalt hall 420 to 460 tiles under the ground, one per 500 columns, with four pools of magma in
  its floor and a small landing outside the way in.
  - **Magma** is a solid floor that sets whoever stands on it on fire (twice a plain Fire hit, fire resistance helps).
- **Summoning:** a **Molten Heart**. A Stone Heart (6 deep gold ore and 10 deepstone at the Forge, so it takes a Gold
  Core) soaked in 1000 mana at the Infusion Table. Its tooltip says which way the nearest golem lair is.
- **The fight:** slow, it walks at the player, 3000 hp, takes half of a knockback. Any attack but the last one, each with
  its own answer. Under half health it rests less (down to 50%), slams twice and brings down more rocks:
  - **Slam:** fists up with a cast circle, then a burning wave along the floor both ways (60). Jump over it.
  - **Throw:** three molten rocks in arcs at the player and 3 tiles to each side (50), they burst into flame.
  - **Eruption:** the magma glows for 1.2 seconds, then every pool throws up fire that rains down beside it (38).
  - **Fire breath** (at a player within 7 tiles): it breathes in for 1.1 seconds, then pours fire over the side it faces
    for 1.7 (45 and burning). It doesnt turn, and its core is open meanwhile: climb over it (its touch doesnt hurt then)
    and hit it from behind, or back off.
  - **Cave-in:** it pounds the floor, 6 rocks (9 under half health) come down where the players are, one every 0.42
    seconds (60). The floor glows for a second before each. Keep moving.
  - **Crust:** only 40% of a hit gets through. After a slam, an eruption or a cave-in it cracks open for 2.6 seconds and takes all
    of it. Frost on it holds it open up to 2 seconds longer. It resists Fire (80) and is weak to Frost (-50).
- **Drop:** a part of its set (see Boss drops), the **Magmatic Core** on a first win, 900 XP. Dig cap 36 (arcanite needs
  more than 35), +20 complexity, Fire burns 15% hotter. No enemy carries one, their tool drop would skip the boss.
- **Art:** its sheet comes from `tools/partart/creatureArt.py`, basalt and magma are placeholders (`tools/partart/golemArt.py`).

### After the golem: the Storm Elemental (Done)
(`entities/stormElemental`, `blocks/stormAltar`, `world_utils/weather`)
Arcanite opens two bosses side by side, for the player to pick from: this one, and the Ice Phoenix.
- **Rune:** Lightning, mage towers dont teach it any more. It has no lair and no glyph wall: **every player that hurt it**
  (by hand, automaton or burn) learns the rune when it dies, wherever they are, a fallen player too.
- **Summoning:** an altar the player builds under the open sky: a **Lightning Rod** (3 tiles high, 2 copper bars at the
  Forge) with an **Arcanite Stone** (an arcanite bar and 4 stone at the Forge) on each side of its foot and one under each
  of those, five in all. In a **thunderstorm** it sparks for 5 seconds, then lightning strikes it and the elemental is
  there. The rod melts, the stones stay. The storm holds until the fight ends.
- **The fight:** it flies, blocks dont stop it, 3400 hp, resists Lightning (80). Any attack but the last one. Under half
  health it rests less (down to 50%), dashes twice, and strikes and spins its web once more:
  - **Strikes:** spots glow under every player and beside them for about a second, then lightning hits them (62), three times
    over. A roof takes a strike. A spare Lightning Rod under the open sky within 10 tiles of a spot draws one: it melts
    and the elemental is **stunned** for 3 seconds, low enough to reach. One rod for each time it uses this attack.
  - **Bolts:** a cast circle, then a fan of three lightning bullets (52), they jump on between players standing close.
  - **Dash:** it pulls back along a glowing line for a second, then rushes down it (75) and leaves sparks that hurt for
    2 seconds. Run away from it, not under it.
  - **Web:** three lines cross on its player, 1.15 seconds later lightning runs along them (65), three times over. There is
    room for one between them, about 2 tiles beside where they cross.
  - **Thunderclap:** it comes down beside its player, the wind pulls everyone in for 2.2 seconds, then thunder hits all
    within 6.5 tiles (90). Run against the wind. It is spent for 2 seconds after, low enough to reach.
- **Drop:** 1400 XP, the rune and a part of its set (see Boss drops).
- **Art:** its sheet comes from `tools/partart/creatureArt.py`, the rod is a placeholder (`tools/partart/stormArt.py`). An Arcanite Stone is plain stone with a
  glowing noise pattern over it (`world_utils/arcaniteGlow`), it runs on from one stone into the next.

### After the golem: the Ice Phoenix (Done)
(`entities/icePhoenix`, `structures/phoenixFortress`, `blocks/lairGate`)
- **Rune:** Frost. Only its lair teaches it, mage towers dont any more in worlds that have the fortress.
- **Fortress:** a tower of unbreakable ice in the tundra, 36 tiles up by ledges that change sides every floor, with nine
  guards, two iron chests on the way and an arcanite chest under the gate, then a hall with the altar.
  One per 700 columns that have tundra, on the flattest spot there.
  - **Guards** (frostbitten zombies, apprentice mages, skeleton archers) are level 10 or more. The **gate** into the hall
    opens once all nine are dead, its tooltip says how many are left. They dont clear the lair, only the boss does.
- **Summoning:** a **Frozen Egg**, made by hand from 3 eggs, 12 snow and 2 arcanite bars. Its tooltip says which way the
  nearest fortress is.
  - **Eggs:** three of ten pines have a bird's nest, use it to take the egg or fell the tree.
  - **Snow** drops itself now instead of dirt.
- **The fight:** it flies, 4200 hp, resists Frost (80), weak to Fire (-50). Any attack but the last one, with shorter rests
  and more of each under half its health, so always once it hatched again:
  - **Dive:** a line shows its swoop, down through its player and up again on the other side (75 damage). Low: a second one after it.
  - **Shards:** a cast circle, a fan of five ice shards, then four more through the gaps of the first (50 damage each). Low: a third fan.
  - **Icicles:** ice grows on the ceiling over every player for 0.9 seconds, then falls (50 damage), twice. Always over 2 tiles
    apart. Low: three times.
  - **Ring:** shards hang in a half circle around every player for a second, open to one side, then close in (65 damage). Get
    out through the gap. Low: a second ring where they are going.
  - **Blizzard:** a pillar of ice comes up near every player, thin snow shows which way the wind will blow, then it blows for
    1.2 seconds (38 damage every 0.4 seconds). Stand behind a pillar. Low: then it turns around, and the other side of the
    pillar is the safe one. It hangs low for 1.8 seconds afterwards.
  - **Test:** `--boss IcePhoenix`, with the storm's gear.
  - **Rebirth:** out of health it falls as an egg with 420 hp. Break it in 7 seconds, or it hatches in a burst of shards
    with half its health, the next time a quarter, and so on.
- **Drop:** 1400 XP, the rune and a part of its set (see Boss drops).
- **Art:** its sheet comes from `tools/partart/creatureArt.py`. The ice, the crystal, the nest and the egg item are placeholders
  (`tools/partart/phoenixArt.py`).

### The marsh (Done)

A surface biome for the poison boss to come (`biomes/marsh`).

- **Ground:** low, flat mud with moss on top. Its flat stretches have pools of **bog** 1 or 2 tiles deep
  (`Generator.poolDepth`): walked through, half speed and lower jumps (`mire`, `Entity:updateMire`, each computer for its
  own player). Bats and bosses dont mind it. A block placed in bog fills it. Caves never open into a pool.
- **Willows** (Willow Wood counts as Wood), **reeds** (Plant Fiber), and at night **fireflies** over some of the reeds,
  taken with the interact key. Five of them bait a Bug Trap (see the Marsh Toad).
- **Rain:** a `drizzle` of its own while the rest of the world is clear, 60% of the thirds of a day (`Weather.at`).
- **Who lives there:** slimes most of all, Rotting Zombies, some zombies, archers at night. Iron near the surface, copper deeper.

### After the golem: the Marsh Toad (Done)
(`entities/marshToad`, `structures/toadHollow`)
The third boss arcanite opens, beside the Storm Elemental and the Ice Phoenix.
- **Rune:** Poison. Only its lair teaches it, mage towers dont any more in worlds that have the hollow.
- **Hollow:** an unbreakable hall of packed mud sunk under the marsh, lit by glowcaps, with two pools of bog in its floor
  and a dry lily pad in the middle of each. A shaft with ledges leads down to it. One per 700 columns that have marsh
  (6 of 6 seeds had one, the furthest 945 tiles away).
- **Summoning:** a **Bug Trap**, made by hand from 5 fireflies, 8 plant fiber, 6 wood and 2 arcanite bars. Its tooltip says
  which way the nearest hollow is.
- **The fight:** it moves by leaping and under the mud, 5200 hp, resists Poison (90), weak to Lightning (-50). Any attack
  but the last one. After it a rest, or right away another: 2 times in 5, always one more under half its health and two under
  a quarter, with shorter rests in between:
  - **Leap:** a shadow grows where it will land (85 damage under it), and the landing shakes the floor 4.5 tiles each way
    (60 damage), jump over that. Two in a row, three below half its health. Each is plain, low and quick (0.45 + 0.6
    seconds) or high and slow (0.6 + 1.2 seconds), so the jump is never timed the same.
  - **Tongue:** a line follows its player and stops moving 0.35 seconds before the tongue shoots 13 tiles down it. It
    pulls who it catches to its mouth (25 damage) and bites a moment later (75 damage), get away before that. A block
    stops it. When it catches nobody it is **stuck** for 2.2 seconds: the toad cant move and takes 1.6 times the damage.
  - **Bubbles:** it blows three, five below half its health. They drift after the nearest player at 3 tiles a second for 8
    seconds, through its other attacks, and pop on them (50 damage and poison), those close by along with it. Any spell that touches one pops it and
    flies on.
  - **Gulp:** it fills up, then sucks in air for 2.2 seconds and pulls everyone in front of it to its mouth at half their
    walking speed (110 damage there). Walk away or get behind it.
  - **Burrow:** it sinks into the mud, where nothing hurts it. Bubbles follow its player, stop for 0.85 seconds, then it
    bursts out there (95 damage, 1.5 tiles each way). Below half its health twice in a row.
  - **Test:** `--boss MarshToad`, with the storm's gear.
- **Drop:** 1400 XP, the rune and a part of its set (see Boss drops).
- **Placeholder art:** its sheet, the mud, the lily pad, the glowcap and the trap (`tools/partart/toadArt.py`).

### Boss drops (Done)
(`Boss:dropLoot`, `items/wandParts`, a boss lists its set in `lootChoice`)
- **One part a win, for every player in the fight,** straight into the bag: a core, a rod or a mote, a third each, never
  two. A rod is a wand rod or a staff rod, half and half. Being near the altar counts as in the fight, hurting the Storm
  Elemental does from anywhere.
- **The first win is always the core** (saved with the player, `bossCores`), so bad luck keeps nobody from arcanite.
- Enemies never carry these parts. Each set suits a way to play, and any part goes with any other:

| Boss | Core | Rod (a large one has it twice over) | Mote (wand / staff) |
|---|---|---|---|
| Unicorn: beams | Radiant: +15% beam damage, +14 complexity, digs like iron | Unicorn Horn | Radiant: +6 / +12 complexity, -8 / -15% mana cost |
| Knight Lord: walls and lances | Oath: mana blocks take 3 times as much and last 50% longer, +17 complexity, digs like gold | Lancewood: +10% damage, bullets go through 1 more | Banner: +10 / +18% damage, more knockback |
| Magma Golem: big hits | Magmatic: burns 15% hotter | Obsidian: +30% damage, +15% cooldown | Ember: +15 / +25% damage, +20 / +35% mana cost |
| Storm Elemental: fast casting | Storm: lightning jumps to one more | Fulgurite: +15% damage, faster bullets, lightning jumps further | Storm: -35 / -55% cooldown |
| Ice Phoenix: saving mana | Frozen: frost slows 15% more, 25% longer | Phoenix Feather: +10% damage, -12% mana cost, faster bullets | Rime: -25 / -45% mana cost |
| Marsh Toad: poison, and a bit of everything | Venom: poison stacks 2 higher | Toadbone: +20% damage, poison lasts 30% longer | Venom: -17 / -30% cooldown, -12 / -23% mana cost |

- Every core but the unicorn's and the Knight Lord's digs arcanite (dig cap 36) and adds 20 complexity.
- **Art:** a file for each part in `assets/art32/tools` (`tools/partart/bossParts.py`).

### After the elementals (Proposed, only the reactions are built)
**The gap:** the Storm Elemental, the Ice Phoenix and the Marsh Toad open together and lead nowhere: arcanite is the last
ore, and the runes left (Repeat, Trap, the triggers...) come from towers at any level. **The idea:** the player has all
four elements by then, so the next part of the game is about **combining** them, against people who did it before.

**1. The convergence.** Each elemental also leaves a **shard of its element** on the first win. Four shards (Fire, Frost,
Lightning, Poison) and arcanite on a base's mana network make a **Prismatic Conduit**. It shows, like the Ley Goggles but
on the minimap, where the ley lines are being drained: the sanctums. One goal out of three separate fights, in any order.

**2. Reactions. (Built, `magic/reactions.lua`)** A second element landing on a creature that still has the first one's
status sets off a reaction. Both are used up, so the next one takes two hits again. The grimoire writes a reaction on both
elements' pages once a player set it off or had it happen to them, until then only "not seen yet".

| | Frost | Lightning | Poison |
|---|---|---|---|
| **Fire** | **Steam:** scalds within 2.5 tiles (half the burn, 40% of the hit), and a cloud for 4 seconds nothing can aim through | **Overload:** the burn and 60% of the hit within 3 tiles (half at the edge), with a big push | **Blight fire:** all the poison left and the burn land at once |
| **Frost** | | **Conduct:** 80% of the hit to it and up to 5 frosted creatures within 7 tiles | **Brittle:** armor and every resistance down 25 points for 6 seconds, below zero it takes more |
| **Lightning** | | | **Septic arc:** every stack of poison passes to up to 4 creatures within 6 tiles, alone it keeps its poison |

- **On players** they work at half strength, so mixed groups of enemies are dangerous.
- **A creature reacts once every 1.5 seconds** at most.
- **A circle never reacts with itself**, even with two elements in it. A trigger's child spell, another spell, a friend,
  an enemy, magma and an elemental touch all count as another one.
- **Allies** are spared like with any spell, unless the world has friendly fire. The caster is never hit by the area ones.
- Lightning leaves no status, so it is always the one that lands second.

They make the triggers matter (OnHit with another element), give two players in co-op a reason to bring different
elements, and make every boss set useful after its boss.

**3. Sanctums and the renegade mages** (the third boss family). A sanctum is built like the fortress, an outside, rooms of
guards and a hall, and its rooms are small spell puzzles: a crystal that wakes only to one element, a door that needs two
hits at once (Split or a second caster), a shot around a corner (Rebound). Three mages, in any order:

| Mage | Fights with | Teaches | Its own drop |
|---|---|---|---|
| **The Echoist** | Every cast comes again a second later from where it stood | **Repeat** | Twin Sigil (one more cast at once, until then only a rare chest find) |
| **The Trapper** | Fills the hall with circles that wait, and lures you over them | **Trap** | A tome whose shield leaves a trap when it breaks |
| **The Binder** | Spells that turn into other spells when they hit, using reactions | **OnHit and OnExpire** | A focus that makes reactions stronger |

They keep their distance, block with their own mana walls and answer the element you use most, so one strong spell stops
being enough. In worlds with sanctums the towers stop teaching those runes, as they did for the elements.

**4. Aetherite, the next ore.** Found only where a ley line passes through the deep layer, so the goggles, the loupe and
the mana network all lead to it. Dig cap 41, from a **Confluence Core** made of the three mages' seals and any boss core,
which **keeps that boss core's effect**. Aetherite makes: the first **armor set for casters** above iron, a mote with an
effect chosen from two boss motes at half strength each.

**5. The last boss of this part: the Ley Wyrm.** A ley beast under the widest crossing in the world, summoned with a seal
from each mage. It swims through rock along the ley lines, so the fight is in a cavern where the lines show where it comes
out, and it changes element with the line it is on: hit it with the element that reacts. It teaches a new **form**,
**Summon** (a small familiar that casts the child spell), which opens a way to play that isnt aiming.

**Order to build, each useful alone:** 1) reactions (done), 2) shards and the conduit, 3) one sanctum with the Echoist,
4) aetherite, 5) the other two mages, 6) the Wyrm.
**To decide first:** whether four shards (every elemental) are needed or any three.

### Weather (Done)
(`world_utils/weather`, `network/weatherSync`) It comes from the world seed and the day, so it
isnt saved. The first day is clear, two of every five days have a thunderstorm, about a third of the others have rain, for
a quarter to a third of the day. Snow falls in the tundra, desert storms are dry (a biome's `precipitation`). The sky and
the daylight get darker, and lightning far away lights them up (`STORM_FLASH`, 0 turns flashes off).
Development: key N or the Stream Deck's `weather` command changes it. The host's weather counts for everyone.

---

### Music (Done)
- Ten pieces composed in code(`tools/soundart/makeMusic.py`), in `assets/sounds/music`: title, day, dusk, night, snow, marsh,
  caves, deep and boss. Harp, flute and strings for title, day and caves; the others lead with their own: music box, choir and
  glass for snow, marimba, clarinet and seeds for the marsh, a low choir and struck stone for the deep, horns, choir and drums
  for a fight. The title plays the tune of the day slower.
- **Dusk** plays once when the day ends over a player on the surface: a low D under the day, its tune turning minor, then the
  night, ominous: voices, bowed metal and the same tune gone wrong. Climbing out of a cave at night starts the night right away.
- **The night has two versions**, ominous in the dark and warm in the light(thumb piano, clarinet, flute, fireflies), with the same
  harmony, speed, beat and tune rhythm(`NIGHT_PLUCKS`, `NIGHT_TUNE`). They play in step and the light where the player stands blends them over a few seconds:
  moonlight is dark, a torch within 2 tiles is fully warm. Any piece can have a warm version(`LIT` in `world_utils/music`).
- `world_utils/music.lua` picks the piece for where the player is: a boss within 45 tiles, then depth, then night, then the
  biome(`music` on it, day without one). Each computer picks its own, so joined players far apart hear different pieces.
- A new place's piece starts after 4 seconds there and fades in over 3, a fight's at once. A piece goes round twice, then
  35 to 70 seconds of quiet. One that is left goes on where it stopped.
- Its volume is a setting of its own next to the sound's. A mod replaces a piece with `sounds/music/<name>`.

### Sound effects (Done, placeholder sounds)
- One file per sound in `assets/sounds`, found by name(`world_utils/sound.lua`), a mod's `sounds/` folder goes first.
  They are made by `tools/soundart/makeSounds.py`, which never writes over a file that is there unless it is named.
- Heard for: casts by form, impacts by element, digging and breaking by material(a block's `sound`), creatures and
  players hurt and killed(their `voice`), jumps, arrows, blocked hits, bosses waking and casting, gates, thunder, rain,
  pickups, crafting, placing, levels, learned glyphs, opening a chest or station, menu clicks.
- Every boss has its own sounds: one before an attack(`Boss.tellSound`) and one for what it fires(`castSound` on the spell,
  sent along with the cast): grinding rock, a lava boom and roaring breath for the golem, crackling and gathering wind
  for the storm, a cry, a screech, cracking ice and a gale for the phoenix, a croak, a wet spit, a gulp and boiling mud for the toad, armor, boots
  and a sword that lands for the Knight Lord, a horse(snort, whinny, dull hooves, a stride at a time in
  a charge) for the Unicorn. `Boss:footsteps` plays steps.
- Loud within 6 tiles, gone at 30, from the side it happens on. Rain fades with depth, snow is silent.
- Multiplayer: `Sound.at` on the host reaches every player near it, `Sound.to` only one. What each computer already
  shows by itself(impacts, circles, bolts) plays there with `Sound.near`, so nothing is heard twice.
- The volume is in the pause menu and the controls screen, next to the music's, with "Mute in background"(on by default: silent while another
  window is in front). Both are kept in `settings` next to the saves.
- The look of the windows is picked in the same two places: Night and brass(the default), Rune stone or Old grimoire. It is
  each player's own setting, kept with the volume(see ui/theme). A look is one table in ui/themes with its colors and how
  it draws a window frame, screens only ask for a color by what it is for. Old grimoire is light: rune colors get darker on
  it, and the drawing pad and the magic circle stay on a dark page
- **The bag** (Tab) opens alone under the health bars. One window opens in the middle next to it: **Character** (V, gear and stats),
  **Crafting** (R, or using a crafting station) or the block that was used(a chest, a stone). Buttons on the bag open the first two.
  Crafting is a grid of icons by tier with categories at the left and what the picked one needs at the right; recipes there isnt
  enough for are faded. Wide windows are drawn as one page with `ui/sheet`. The **Mana Controller**
  shows its network on top, its slots at the left and three pages for the core picked there: the automaton(its jobs, its spell as a magic circle with what it does in the automaton's hands, its patrol), its gear and its
  crafting orders. Every other block's screen is wide the same way, a scroll's spell shows as its circle(`ui/spellView`).
  The **spell editor** (C) is one window: your spells and their keys, the drawing pad with the runes you can trace, the magic
  circle, and what the picked circle does with the ink of every rune. The **grimoire** (B) groups the runes in forms, modifiers,
  elements and triggers beside the page of the picked one. The pause menu, controls, multiplayer form and new world window
  are drawn the same way, with the settings of the first two in `ui/settingsRows`
- **Footsteps** (`world_utils/footsteps.lua`): a step for every so far someone walks, by what is under the feet: grass, dirt, sand,
  snow, mud(bog too), wood or stone(a block's `step`, else its `sound`), three of each and never one twice in a row. A fall of
  over a tile lands harder. Players, automatons, zombies, skeletons, mages, beetles and knights(heavier) have them(`footstep`
  on the class), slimes hop and bats fly. Every computer plays them from where it shows everyone, nothing is sent.

### The wiki (first version done)
A local wiki in `tools/wiki`: open `index.html` by double-clicking it, no server or internet needed. Items, creatures, runes,
places and biomes get their pages from the game's own registries, mods included, so they are never typed by hand.

- **Refresh it** after changing the game: `"C:\Program Files\LOVE\lovec.exe" . --wiki`. It rewrites `data.js` and the pictures in
  `img`, drawn by the game itself.
- **Hand-written text** is in `text.js`, which the refresh never touches: guides and the line or two under a page's name.
  `[[CopperBar]]` links to a page and `{{BASE_HP}}` is a number from the game. A test checks that every linked name exists.
- **What creatures do** is the `behavior` list in `text.js`, written from their code. Its numbers are read from the game when the wiki is
  refreshed, `{{KNIGHT_TURN_TIME}}` a constant and `{{Unicorn.STUN_TIME}}` a local of that creature's file. The sentences are not, so
  change them when an attack changes. A test fails for a creature without a behavior or a number that is gone.
- **Spoilers** (bosses, their places and runes, and every item that needs a boss first) are hidden until "Show spoilers" is on.
  `wiki.js` works out which items those are from the recipes and drops.
- Still to come: guides for spells, mana networks, reactions and bosses, and hosting it.

### Platforms and lifts (Done)
- **Platform** (`blocks/platformBlock`): bodies stand on it and pass up through it, light and spells go through. A player drops
  through holding S. Enemies come down through one when whoever they are after is below. 1 wood makes 2, by hand. Another block can
  be placed against one, so they cross a room with nothing under them.
- **Lift** (`blocks/liftBlock`): nothing falls in the column over it, up to `LIFT_HEIGHT` (12) tiles or the first solid block. W or
  jump goes up, S goes down, without a key a player floats. Platforms in the column are passed through. Made at the Forge from 8
  stone and 2 iron bars. It costs no mana for now. Enemies are not carried.

### Farming (Built)
Magic outside of fights: crops cooked into meals. Nobody ever has to eat.
- **Crops** (`blocks/cropBlock`, `registerCrop`): planted from seeds on a block with `soil`(dirt, grass, mud). `CROP_STAGES` stages, then
  ripe for good. Growth is worked out from the world's clock, so a field grows while nobody is near and costs nothing. Damage never hurts one.
  Picked by hand with E: the food and 1 or 2 seeds, and it is gone.
- **Seeds** come from tall grass and reeds (`wild` of the crop).
- **Grow** quickens: 1 + `CROP_QUICK` x runes times as fast for `CROP_QUICK_TIME` seconds. Another hit only starts the time over, so
  a laser that hits many times is no better than a bullet.
- **Harvest** picks ripe crops and plants them again for free, with a seed now and then (`HARVEST_SEED_CHANCE`). More runes can give
  one more. If seeds or food come too easily this is the place to take some back.
- **Elements** change a growing crop (`changes` of the crop), the four peppers for now. Only from a player's spell or one with Grow, so a
  fight over a field doesnt. The one planted again is plain.
- **Forms** (`magic/tending`): a bullet is spent on the first crop that needs its Grow or Harvest, more with Pierce. An area tends all in it, a
  laser all along it. Self, Block and Trap have no use for the two runes.
- **Meals** (`items/meals`): cooked at the Cooking Pot(Forge tier 2: 4 copper bars, 4 wood), eaten from the hotbar with the place button. One
  heals over `MEAL_HEAL_TIME` seconds and works like a trinket for 5 minutes. A new one takes its place, after `MEAL_FULL` seconds.
- **Automatons** tend the crops in their area with the Grow and Harvest spells they are taught (see Jobs under Bound automatons). The
  harvest goes straight in what they carry, then to the chest chosen in the controller's screen.

| Crop | Ripe in | Meal |
|---|---|---|
| Wheat | 10 min | Bread: +3 defense, +20 health |
| Manaroot | 15 min | Mana Stew: +2 mana a second |
| Pepper | 12 min | Spicy Stew: +15% cast speed |
| Fire, Frost, Poison, Lightning Pepper | 12 min | Its curry: +30 resistance to it, +5% cast speed |

**Trees** (`blocks/saplingBlock`, `Flora.grow`): saplings are slow crops that become a real tree, the same blocks a wild one is made of.

| Sapling | Tree in | Wood | Grows on |
|---|---|---|---|
| Acorn | 20 min | 3 to 5 | Dirt, grass, mud |
| Willow Cutting | 25 min | 4 to 6 | Dirt, grass, mud |
| Pine Cone | 30 min | 6 to 9, some with an egg | These and snow |

- About one falls out of the leaves of every felled tree. `TREE_SPACE` columns apart, so canopies never touch.
- **Grow** quickens a sapling like any crop. **Harvest** cuts a whole tree from any part of it, wild ones too, leaves its ground alone and plants
  its sapling again for free. Digging the ground away still works, without the sapling.
- It turns into a tree when somebody is near or its chunk runs, all the time it had while nobody was there counts. Without room for the
  trunk it waits, leaves go around what is in the way.
- An **automaton** with Harvest cuts the trees in its area too, wild ones as well.
- Cacti cant be planted.

### Alchemy (Built: `items/potions.lua`, `blocks/cauldron.lua`, `ui/cauldronPanel.lua`)
Potions are for the middle of a fight or a climb, meals are for before one. **What** is brewed comes from the ingredients, **how** it
turns out from the spell cast at it, so one recipe gives several potions and the runes keep their usual meaning.

- **Cauldron**: 6 copper bars and 10 stone at a Forge tier 2. Its screen takes the ingredients and shows what they make, a click on a potion
  puts in what it takes from the bag. A mix that makes nothing just doesnt start, nothing is lost. The liquid shows the potion's color.
- **The cast**: any player's spell(or a brewing automaton's, see Orders under Bound automatons) that touches it finishes the brew, the way spells reach crops (`magic/tending`: bullet, area, laser). One
  cast brews once, a held laser goes on once a second. A spell without the runes below gives the plain potion.

  | Rune in the spell | The brew |
  |---|---|
  | Damage | **Strong**: the effect x1.25 for every rune, compounding (3 runes x1.95, 6 x3.8), as bosses grow too |
  | Decelerate | **Lasting**: the time x1.25 for every rune in the same way. Healing and mana come over 20 s, half again as much as a strong one |
  | Size | One more bottle for each, 2 without and 5 at most |
  | An element (from bosses) | A version of its own for some potions, later |

  Strong or Lasting, not both: the one with more runes wins.
- **Rune slots**: only so many runes of a spell count on a brew, by the caster's level: 1 at the start, one more every 10 levels
  (`BREW_SLOT_LEVELS`), 6 from level 50, all a circle holds. Strong or Lasting runes take them first, Size gets what is left. The window shows how many you have.
  Anyone can drink any potion, only brewing is held back.
- **Drinking**: from the hotbar with the place button, like meals. Every potion shares one cooldown (45 s), one effect at a time, next to a
  meal. A healing or mana potion isnt drunk while that bar is full. The host does it for joined players.
- **Night Sight** is a light only its drinker sees: it spreads far through air and stops at walls like any light, so it shows caves but no
  ore behind rock, on the map neither.
- Every strength is an item of its own(Strong Healing Potion III), gold marks on its icon count the runes, so they stack, trade and save like any other.

The first potions, all from things with few other uses. A brew gives 2 bottles:

| Potion | Made from | Plain effect |
|---|---|---|
| Healing | 5 rotten flesh, 3 wheat | 40 health at once |
| Mana | 4 manaroot, 2 slime gel | 60 mana at once |
| Leaping | 5 slime gel, 3 cactus | Jumps half again as high, 30 s |
| Night Sight | 4 bat wings, 2 manaroot | Dark places are light for you, 60 s |
| Stone Skin | 6 bones, 10 stone | +8 defense, 15% slower, 20 s |
| Fury | 3 cinders, 4 peppers | +25% spell damage, 20 s |

Later: elemental versions (Fury with Fire makes your hits burn), flasks (a rune in the cast turns a potion into one that bursts),
rarer potions from boss and marsh materials.

### Bound automatons (Built: walking, patrols, guarding, farming, crafting orders and the order of its jobs)
Automatons replaced spell turrets. They use runes their owner knows, wear gear the owner gives them, and
their runes unlock jobs (Damage guards, Grow tends crops, Harvest gathers them), with crafting open to all. They walk, never fly: a
flying guard could hover over enemies and kill anything safely.

Built so far:
- **Automaton Core** (`items/automatonCores`, `entities/automatonCore`): an item that goes in a slot of its owner's **Mana Controller**
  (see Mana network) and makes an automaton. One slot is open at first, another every 10 levels(`MANA_CONTROLLER_SLOT_LEVELS`), 6 at most.
  - **Its area** is `AUTOMATON_RADIUS` tiles each way around the controller at first. "Move its area" takes a click in the world as its new
    middle(`AutomatonCore:pickSpot`), which has to be near a node of the owner's network. The screen stays open while its owner walks there.
  - It works while that place runs, near a player or a Chunk Anchor, however far away the controller is(`Simulation.runsAt`).
  - Taken out, a core forgets its settings. Its gear has to come off first, and what it carried drops next to the controller.
- **Better cores**: each is made from the one before, like chests. A better one lets its automaton do more,
  how strong the automaton is comes only from its owner's level, its gear and its spell. Every one knows one spell and costs the same
  upkeep. The copper one is there so something can guard a base before iron.

  | Core | Area | Orders | Carries | Made from |
  |---|---|---|---|---|
  | Copper | 10 tiles | 2 | 6 stacks | Forge tier 2: 10 stone, 4 copper bars, 2 arcane dust |
  | Iron | 24 tiles | 4 | 12 stacks | Forge tier 3: a copper one, 4 iron bars, 2 arcane dust |
  | Arcanite | 32 tiles | 6 | 20 stacks | Forge tier 5: an iron one, 4 arcanite bars, 4 arcane dust |
- **Guard**: an automaton taught a spell with the Damage rune(also in a triggered circle) guards its area. In the controller's screen the
  owner copies a spell from their spellbook, within the automaton's own complexity limit, and gives it armor and
  a wand or off hand item. An automaton knows one spell(`AUTOMATON_SPELLS`), so what it does is a choice: a guard, a farmer and so on,
  not a few automatons that do everything. A second job costs complexity in the same spell. Teaching another replaces it. Never Self or Block spells, no trinkets, and its spells dont dig.
  - Its level is half its owner's (`AUTOMATON_LEVEL_SHARE`), its owner gets the XP.
  - It goes where its body sees the enemy and its widest shot has room from where its circle would be, away from the other enemies,
    and up close when there is no such place further off. When any enemy gets closer than `AUTOMATON_KEEP` tiles it hurries off first and
    casts once it has room. It never casts from the air: hanging in a lift it would be out of everyone's reach.
  - A **Laser** is held on its enemy, paying mana all the while: until the enemy is dead or out of sight, the mana is gone, or a hit
    throws it. It stays on one enemy, and stands still, so its beam pushes at least `AUTOMATON_BEAM_PUSH` to keep them off. It only starts
    one with mana for a moment of it. Best on a mana network.
  - An enemy it finds no place to fight from(on a roof, in a cave under the base) waits 2 to 16 seconds, or until it moves, so it
    doesnt keep the guard from the others.
  - Enemies go for it like for a player(bosses dont), it can be frozen, burned and pushed, and heals between fights. Dead, its core
    makes it again after `AUTOMATON_REFORM` seconds.
  - **Upkeep:** an owner's first automaton is free, every other one takes `AUTOMATON_UPKEEP`(1) mana a second from its owner's
    network near its area's middle(`AutomatonCore:keep`). Without it the core calls the automaton back, with its gear and what it carries,
    until the network holds 10 seconds of upkeep. The free one is the one in the first used slot.
  - It gets `AUTOMATON_MANA_REGEN` mana a second on its own, and more from its owner's mana network when its area's middle is near one.
- **Jobs** (`core.jobs`, `jobs/`): Guard, Harvest, Grow, Brew and Craft. The runes in its spell unlock the first three, any spell unlocks Brew,
  which is off until its owner turns it on(`chosen`), so a guard only brews when told to. The controller's screen
  lists them, its owner moves them up and turns them off. The automaton does the first one there is something to do for, and finishes what it
  is at before it looks again.
  - **Guard** first: it fights at once and goes on with its work after. With other jobs above it, it works past enemies and fights only
    when there is nothing of that to do, or for `AUTOMATON_FIGHT_BACK` seconds after it is hurt. Turned off, enemies leave it alone too.
  - What it carries it puts away first, a field it is harvesting it finishes before that.
  - A Grow spell that harvests as well isnt used while Harvest is off.
  - **Every job is a piece of its own** (`registerAutomatonJob`, one file each in `jobs/`): when it is unlocked, how it finds something to
    do, its stages and what the screen says. `entities/automatonWork` only runs them in order and names none, so mods add jobs the same way
    (see docs/modding.md). `entities/automatonHands` walks to a block, moves items and casts at a block for all of them,
    `entities/automatonOrders` does what is common to jobs with orders.
- **Patrol** (`core.points`, `AutomatonCore:mark`, `Automaton:patrol`): what it does with nothing else to do. "Set patrol points" puts the
  controller's screen away and takes clicks in the world: each adds a point on the floor under it, up to `AUTOMATON_POINTS`, a click on a point
  takes it away. They show in the world, numbered, while its core is shown.
  - It walks them in order and then from the first again, resting at each. One point is a post it stands at. Without any it walks
    wherever it likes in its area.
  - It leaves them for a job or for any enemy in its area, and then goes on to the point it was on its way to.
  - A point it cant get to is passed, and red in the world and in the controller's screen. They are kept as tiles from the middle of its area.
- **Orders** (`items/orders`, `jobs/crafting`, `jobs/brewing`): every automaton makes things, no rune needed. Its Orders page takes
  as many orders as its core remembers: what to make, from which chest and into which(or any in the area), and how many to keep there(or as
  long as the ingredients last). The first order that can be done goes first, guarding goes before crafting.
  - Every item is a real one: it walks to the chest, takes the ingredients(up to `AUTOMATON_BATCH` times the recipe), makes them at the
    station in `AUTOMATON_CRAFT_TIME` seconds each and brings them away. Chests and stations have to be in its area and on its ways.
  - What a station does over time(smelting) is ordered too: it brings the ore and wood, and comes back for the bars. It never takes
    out what isnt ordered. On a mana network it brings no wood.
  - **Potions** are ordered there too and done by its Brew job. It fills a cauldron in its area, casts its own spell at it until it is all
    brewed and brings the bottles away. The spell decides the version like a player's does, as many runes count as its own level(half its
    owner's) allows, and the page shows which potion that gives. It costs its mana. Somebody else's brew it leaves alone, and its spells
    do nothing to a cauldron while it is at anything else.
  - What it carries is kept by its core: saved, and put away first when it has no job for it.
  - The screen says how each order goes and why it doesnt. When none can be done there is a ! over the automaton.
- **Ways through a base** (`world_utils/pathfinder`): A* over the places the body can stand, joined by steps, lift rides and jumps
  whose whole arc is checked for room. The automaton follows that same arc, so a planned jump is one it can make.
- **Never trapped**: its area is looked over a few places each step, and again when a block there changes. It only goes where it can
  come back from. When the way back is taken away, its core calls it home after `AUTOMATON_LOST_TIME` seconds.
- Automatons are a list of their own (`map.automatons`), not enemies, and joined computers get copies. Players pass through them.
- `lovec . --automaton` (`tools/automatonTest`) starts in a small base with one, platforms and lifts in the bag. Never saved.

Measured in the test base, 10 fights each, at the automaton's own level: with iron armor and a two Damage bullet at level 5 it beat one
zombie every time (7 s, not hit once) and three at once in 9 of 10 fights (32 s). Without armor three at level 5 killed it 9 times.

Measured over three nights in the test base with four orders and enemies coming: 10 iron bars, 10 copper bars, 3 chests and 40 torches
took about 3 minutes, a night with a fallen automaton longer, and exactly the ingredients were gone.

Measured on random bases, 50 seconds of walking each: 207 bases left alone gave 2491 arrivals, no failed move and no call home.
207 bases with a block changed every 4 seconds gave 2618 arrivals, 37 moves given up and 29 calls home.

## Build order (proposed)

1. Trees, plants and enemy drops (materials) **Done**
2. Crafting core (recipes, stations, screen) **Done**
3. Wands and staves with the dig cap (parts, hand slots, dual wield, woodworking station, arcane table) **Done**
4. Damage types, crit and resistances **Done**
5. Spawner and enemy variety **Done** (the Apprentice mage is the first real caster)
6. Rune knowledge, glyph walls and the grimoire **Done** (placeholder walls)
7. Light: tile light, torches, glowing blocks **Done**, the Light rune and the Block form **Done**
8. Bosses, trinkets and set bonuses (trinkets and sets **Done**, the Unicorn **Done**)
9. Mana network: batteries, conduits, consumers (see Mana network)
