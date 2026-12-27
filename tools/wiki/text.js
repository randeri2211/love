// The text of the wiki written by hand, the game never writes this file(data.js is made by --wiki, see dump.lua)
// Markup: ## a title, - and 1. lists, **bold**, `a key`, one paragraph a line
//   [[CopperBar]] links to a page by its name in the game, [[CopperBar|copper]] with other words, [[biome:Snow]] when two
//   kinds share a name(item, creature, rune, place, biome). A link to a spoiler hides itself
//   {{BASE_HP}} is a constant of the game, {{SKELETON_RANGE.1}} the first of a list, {{Unicorn.STUN_TIME}} a value from that
//   creature's own file. {{tiles BAT_SPEED}} shows pixels as tiles, {{percent KNIGHT_SHIELD}} a part as percent. Use one
//   instead of typing a number that can change, and run --wiki after naming a new one
// The browser's console says when a link or a number doesnt exist any more
window.WIKI_TEXT = {
    welcome: "Everything in the game: what makes what, who drops it, where it hides and what every rune does. Later parts of the game stay hidden until you ask for them.",

    guides: [
        {id: "start", title: "Getting started", text: `
You begin with {{BASE_HP}} health, {{BASE_MANA}} mana, an empty bag and two spells: a digging bullet and a damage bullet. Everything else you find, build or learn.

The box under your health bars shows the next small step, from your first wood to your first own spell. You can turn it off in the settings.

## Your first day
A day lasts {{DAY_MINUTES}} minutes. [[Slime|Slimes]] and [[Beetle|beetles]] are out while the sun is up, and both are good practice. Use the daylight to get a wand.
1. **Cut trees** with your digging bullet. Aim at the ground block right under the trunk and hold the left mouse button: spells pass through the tree itself, and it falls when its ground is gone. Deserts have no wood, only cactus. You need about 38 wood for everything below.
2. Open Crafting with \`R\` and make a [[WoodworkingStation]] by hand. Place it with the right mouse button and stand near it to use it.
3. At the station, make an [[ArcaneTable]], a [[WoodenCore]], a [[WoodenMote]] and a rod, such as the [[OakRod]].
4. Put the rod, core and mote together at the Arcane Table. That is your first [[Wand]].
5. Make a few [[Torch|torches]] by hand. Nights and caves are dark.

## The first night
[[Zombie|Zombies]] and [[SkeletonArcher|skeleton archers]] come out at night, and they hunt you even from off the screen. They climb walls up to {{ENEMY_CLIMB}} blocks high, so a low fence will not do. Wait in a closed room, or fight near your light.

You pick what dying costs when you make a world. **Gentle** costs nothing. **Normal** brings you back weakened: half your health and mana, and your mana returns at half speed for 2 minutes. **Hard** also drops your bag where you fell, while your gear stays on you. In **Hardcore** death is final, and the world goes with you.\n\nYou come back where the world started. Build a [[Bed]] and press E on it to come back there instead.\n\nPress E on your bed at night to sleep until morning. In a shared world it takes half of the players, so one of two is enough. Moving or being hit gets you up, and nobody can sleep during a boss fight. Crops grow over the night, but your automatons and forges do not work ahead.

## What you can dig
Only spells with a [[rune:Dig]] rune break blocks. Other spells do nothing to them, except to conjured walls. Decorations in structures, such as bookshelves and banners, can be dug up or taken with Shift+E, and placed again.

Your spell decides how fast you dig. Your wand's **core** decides what you can dig at all, by its dig cap. Bare hands have a dig cap of {{BARE_HANDS_DIG_CAP}}, enough for dirt and sand but not for stone.
- The [[WoodenCore]] opens [[Stone]] and [[CopperOre]].
- The [[CopperCore]] opens [[Deepstone]] and [[IronOre]].
- The [[IronCore]] opens [[GoldOre]], and the [[GoldCore]] opens [[DeepGoldOre]].

If a block does not crack at all, you need a better core, not a stronger spell.

## Copper
With a wooden wand, dig 20 stone and make a [[Forge]] by hand. You walk through stations, and Shift+E picks an empty one back up. Look for copper about 20 tiles down, and smelt the ore into a [[CopperBar]] with wood as fuel. Make the Copper Core first, since it opens iron. Armor comes next.

## Writing your own spells
Open the spell editor with \`C\`. A spell has a **form** in the middle, which is its shape, and **modifiers** around it that change it. You draw each one by hand, and the closer your drawing is, the stronger it gets.
- Writing runes costs ink. Two [[SlimeGel]] make a [[SlimeInk]].
- Every rune costs mana and complexity. Better cores let you write more complex spells.
- You know [[rune:Bullet]], [[rune:Damage]] and [[rune:Dig]] from the start. \`B\` opens your grimoire, with every rune you know.

New runes come from glyph walls at the top of a [[MageTower]]. Each one teaches you a rune you do not know yet.

## Growing stronger
Kills, clearing places and new runes give experience. Every level gives {{STAT_POINTS_PER_LEVEL}} points to spend in the Character window (\`V\`).

Enemies go up a level every {{LEVEL_DISTANCE}} tiles from the start and every {{LEVEL_DEPTH}} tiles down. If a fight feels too hard, look at the level over their heads and turn back for a while.

## Where to go next
- Look for a [[RuinedCamp]]. They are common, and their chests hold a head start.
- Try the caves for a [[SlimePit]] and its ore.
- Collect iron. A [[ManaBattery]] stores the mana you do not use, and the machines around it run on that. It needs a [[ManaController]] near it, the heart of your mana network, which you can build before you have iron.
`},
        {id: "farming", title: "Farming", text: `
Crops are cooked into meals, and a meal makes you stronger for a while. You never have to eat.

## A first field
1. **Find seeds.** Tall grass and reeds hold some now and then, so pick the ones you walk past.
2. **Plant them** on dirt, grass or mud, like you place a block. They need open ground, not water or light.
3. **Wait.** Crops grow through {{CROP_STAGES}} stages, also while you are far away, and a ripe one waits for you.
4. **Pick a ripe one** with \`E\`. You get the food and one or two seeds, and plant it again yourself.

Spells and fights never hurt a field. Shift+E takes out a plant that is still growing and gives its seeds back.

## Farming with magic
- [[rune:Grow]] quickens a crop for {{CROP_QUICK_TIME}} seconds. A well drawn rune makes it grow three times as fast, and more runes faster still. Casting again only starts the time over, so once a minute is enough.
- [[rune:Harvest]] picks ripe crops and plants them again for free. It leaves young ones alone, so sweep the whole field. Every rune after the first can give one more.
- Put both in one spell, and the new seedlings start out quickened.
- An **element** changes some crops while they grow: a [[Pepper]] touched by [[rune:Fire]] ripens into a [[FirePepper]]. Planted again it is plain.

A bullet is spent on the first crop that needs it, an area covers a patch and a laser a whole row.

## Trees
Plant an [[Acorn]], a [[PineCone]] or a [[WillowCutting]] and it becomes a real tree. They fall out of the leaves when a tree comes down. Leave {{TREE_SPACE}} blocks between trees and room above.
- Grow quickens a sapling like any crop.
- Harvest cuts down a whole tree, a wild one too, and plants its sapling again. You get the wood without digging up the ground.

## Meals
Cook at a [[CookingPot]]. Put a meal in your hotbar, select it and press the right mouse button. It heals you over {{MEAL_HEAL_TIME}} seconds and its bonus lasts for minutes. Only one works at a time, and you stay full for {{MEAL_FULL}} seconds.

## Potions
A meal is for before a fight, a potion is for the middle of one. Build a [[Cauldron]], put in the ingredients, then cast any spell at it. The ingredients decide the potion, your spell decides how it turns out:
- Every [[rune:Damage]] rune makes it **stronger**: its effect times {{BREW_RUNE_POWER}}, so two runes multiply it twice.
- Every [[rune:Decelerate]] rune makes it **last longer** in the same way. Healing and mana come slowly, but you get more. A potion is strong or lasting, whichever has more runes.
- Every [[rune:Size]] rune gives one more bottle, {{BREW_MAX_BOTTLES}} at most. Any other spell gives {{BREW_BOTTLES}} plain ones.

At first only one rune of your spell counts on a brew. You get one more every {{BREW_SLOT_LEVELS}} levels, so your potions grow with you. Size takes the places the other runes leave.

Drink from the hotbar like a meal. All potions share one wait of {{POTION_REST}} seconds, and they work next to a meal. Start with the [[HealingPotion]]: zombies drop what it needs, and wheat grows anywhere.

## Keeping automatons
Automatons live in your [[ManaController]]. Put a [[CopperAutomatonCore]] in one of its slots and an automaton comes at once. The first slot is open from the start, another opens every {{MANA_CONTROLLER_SLOT_LEVELS}} levels, up to {{MANA_CONTROLLER_SLOTS}}. You can have one controller.

An automaton works around the controller until you press "Move its area" and click another place. That place has to be near something of your mana network, so a line of [[ManaConduit|conduits]] lets it work further away. It works while you are near that place or a [[ChunkAnchor]] keeps it running.

A second base far away does not need a line of conduits. A [[RemoteNode]] there joins your network from any distance, for a little mana that grows with the distance.

Your first automaton is free. Every other one takes {{AUTOMATON_UPKEEP}} mana a second from your network. Without mana it is called back until there is some again. It keeps its gear and what it carried.

An [[IronAutomatonCore]] and an [[ArcaniteAutomatonCore]] let the automaton go further, take more crafting orders and carry more. They don't make it stronger: your level, its gear and its spell do that. A core forgets its settings when you take it out, and what the automaton carried drops next to the controller.

## An automaton at the cauldron
Any automaton with a spell can brew, once you turn on Brew in its jobs. Put a [[Cauldron]] and a chest with the ingredients in its area, then order a potion on the Orders page of your [[ManaController]]. It fills the cauldron, casts its spell at it and puts the bottles in a chest.

Its spell decides the version, just like yours: Damage makes it strong, Decelerate makes it last, Size gives more bottles. The Orders page shows which potion you will get. How many runes count goes by its own level, which is half of yours, so your own best potions are stronger.

## An automaton in the field
Teach an automaton a spell with Grow or Harvest, and it looks after the crops and trees in its area. With Harvest it cuts wild trees there too. Choose the chest for its harvest in the controller's screen.

The screen also lists its jobs: Guard, Harvest, Grow, Brew and Craft. Brew starts turned off. Move the most important one to the top and turn off what you don't want. With another job above Guard, it only fights when that work is done or when something hurts it.

With nothing to do it walks anywhere in its area. Press Set patrol points in the screen and click in the world, and it walks those places in order instead. A single point is a post it stands at.
`},
        {id: "creatures", title: "How creatures behave", text: `
What every creature that is out to get you has in common. Its own page tells what it does differently.
- **Noticing you:** it comes for you once it is about as close as the edge of your screen. Walls do not hide you from walkers and slimes. Bats, archers, mages and knights need a clear line before they attack.
- **Getting hit:** a creature you hit from further away comes after you anyway, for {{ENEMY_AWAKE_TIME}} seconds after the last hit.
- **Night hunters:** those that appear on the surface at night know where you are from anywhere. One that gets no closer for {{HUNT_GIVE_UP_TIME}} seconds gives up, once you cannot see it.
- **Climbing:** walkers jump up walls of up to {{ENEMY_CLIMB}} blocks when there is room on top. Knights manage only {{ShieldKnight.climb}}, and beetles too.
- **Touching you:** a touch hurts and throws you back. No other touch or swing can hurt you for {{CONTACT_IMMUNITY_TIME}} seconds after, but spells and arrows can.
- **More players:** it goes for the nearest living player, and looks again every {{ENEMY_RETARGET_TIME}} second.

## Bosses
- A boss never uses the same attack twice in a row, unless nothing else fits.
- Every attack has a warning first: a pose, a line, a glowing spot or a cast circle.
- It leaves when you die or go too far from where the fight started, and you have to start over.
`},
    ],

    // What a creature does, read from its code in entities/. Change it here when its code changes
    behavior: {
        Beetle: `
- **No one near:** wanders at {{percent Beetle.WANDER_SPEED}} of its speed for {{Beetle.WANDER_TIME.1}} to {{Beetle.WANDER_TIME.2}} seconds, then rests or turns around.
- **Notices you:** runs straight at you at {{tiles BEETLE_SPEED}} tiles a second and hurts by touch. It hops up one block, and higher walls stop it.
- **Gets hit:** lands on its back for {{BEETLE_FLIP_TIME}} seconds. It cannot move or hurt you there, and every hit starts the time over.
`,
        SmallSlime: `
- **Moves only by hopping.** It sits for {{SLIME_HOP_WAIT.1}} to {{SLIME_HOP_WAIT.2}} seconds, squashes down for a moment, then jumps your way.
- **In the air** it cannot turn, so step aside once it has jumped.
- **No one near:** sits still.
`,
        Slime: `
- **Moves only by hopping.** It sits for {{SLIME_HOP_WAIT.1}} to {{SLIME_HOP_WAIT.2}} seconds, squashes down for a moment, then jumps your way.
- **In the air** it cannot turn, so step aside once it has jumped.
- **Dies:** splits into two [[SmallSlime|small slimes]] of the same level, thrown to both sides.
`,
        BigSlime: `
- **Moves only by hopping.** It sits for {{SLIME_HOP_WAIT.1}} to {{SLIME_HOP_WAIT.2}} seconds, squashes down for a moment, then jumps your way. It hops as fast as the small ones.
- **Dies:** splits into two [[Slime|slimes]] of the same level, and each of those splits again. That makes seven slimes in all, so spells that hit an area pay off.
`,
        Bat: `
- **Sees you:** flies at you in a wavy line at {{tiles BAT_SPEED}} tiles a second. Blocks stop it, and gravity does not pull it.
- **Bites:** flies up and away for {{BAT_RETREAT_TIME}} seconds, then comes back.
- **Cannot see you:** drifts about slowly. Going behind a wall is enough to lose it.
`,
        Zombie: `
- **Notices you:** walks straight at you at {{tiles ZOMBIE_SPEED}} tiles a second and hurts by touch, with a swipe of its arms.
- **A wall in its way:** jumps up it, up to {{ENEMY_CLIMB}} blocks.
- **Mana blocks:** claws at them until they break.
- **No one near:** stands still.
`,
        ScorchedZombie: `
- **Walks and climbs like a [[Zombie]].**
- **Touches you:** deals fire damage and sets you on fire.
- Frost hurts it more, and fire hurts it less.
`,
        FrostbittenZombie: `
- **Walks and climbs like a [[Zombie]].**
- **Touches you:** deals frost damage and slows you, which makes the next one harder to get away from.
- Fire hurts it more, and frost hurts it less.
`,
        RottingZombie: `
- **Walks and climbs like a [[Zombie]].**
- **Touches you:** deals poison damage and leaves you poisoned.
- Fire hurts it more, and poison hurts it less.
`,
        SkeletonArcher: `
- **Keeps its distance:** backs off when you are closer than {{tiles SKELETON_RANGE.1}} tiles, and walks in when you are further than {{tiles SKELETON_RANGE.2}}.
- **Shoots:** stands still and draws its bow for {{SKELETON_AIM_TIME}} seconds, then shoots an arrow in an arc at where you are at that moment. Keep moving and it misses. An arrow deals {{ARROW_DAMAGE}} damage at level 1.
- **Rests** {{SKELETON_SHOT_REST}} seconds between shots.
- **Loses sight of you:** stops drawing and walks at you until it can see you again.
- **Armor:** each piece of bone armor has a {{percent SKELETON_ARMOR_WEAR}} chance to be worn at level 1, and more at higher levels.
`,
        ApprenticeMage: `
- **Keeps its distance:** backs off when you are closer than {{tiles MAGE_RANGE.1}} tiles, and walks in when you are further than {{tiles MAGE_RANGE.2}}.
- **Casts:** with a clear line to you within {{ENEMY_CAST_RANGE}} tiles, it stands still and builds a circle. The bullet flies at where you are when the circle is done.
- **Its spell:** every mage knows either a fire or a frost bullet.
- **Rests** {{ENEMY_CAST_REST}} seconds between casts. It also runs out of mana, like you.
- **Breaking the cast:** freezing it solid shatters the circle. Hitting it does not. Hiding does not stop it either, but the wall takes the bullet.
- **Wands and staves:** can hold a wand from level {{MAGE_WAND_LEVEL}} and a staff from level {{MAGE_STAFF_LEVEL}}. A better core puts more runes in its spell.
`,
        ShieldKnight: `
- **Behind its shield:** walks at you slowly. Only {{percent KNIGHT_SHIELD}} of a hit from the front gets through. Hits from behind or above, areas and burns go around the shield.
- **Turning around** takes it {{KNIGHT_TURN_TIME}} seconds, so jump over it and hit its back.
- **Bashes** when you are within {{tiles KNIGHT_BASH_RANGE}} tiles: it draws back for {{KNIGHT_BASH_TELL}} seconds, then lunges for {{KNIGHT_BASH_DAMAGE}} damage at level 1.
- **Open to hits:** its shield is down from when it draws back until {{KNIGHT_OPEN_TIME}} seconds after the bash. It then waits {{KNIGHT_BASH_REST}} seconds before the next one.
- **Loses sight of you:** keeps coming for {{KNIGHT_ALERT}} seconds.
`,
        LanceKnight: `
- **Stays behind** the nearest [[ShieldKnight|shield knight]], on the side away from you. Without one it stands about {{tiles LANCER_ALONE}} tiles from you.
- **Thrusts** when you are within {{tiles LANCE_REACH}} tiles: it aims for {{LANCE_TELL}} seconds, then the lance shoots out for {{LANCE_DAMAGE}} damage at level 1. It goes past the shield knight.
- **Dodging:** the lance stops following you {{LANCE_LOCK}} seconds before it comes, and starts to shake. Move then.
- **Blocks** stop the lance.
- **Rests** {{LANCE_REST}} seconds between thrusts.
`,
        Unicorn: `
Between attacks it keeps {{tiles UNICORN_RANGE.1}} to {{tiles UNICORN_RANGE.2}} tiles from you, for {{Unicorn.REST_TIME.1}} to {{Unicorn.REST_TIME.2}} seconds. Under half health it rests less and less.
- **Charge:** scrapes its hoof twice, then runs horn first at {{tiles UNICORN_CHARGE_SPEED}} tiles a second for {{UNICORN_CHARGE_DAMAGE}} damage, straight through you. Jump over it. It stands dazed for {{Unicorn.STUN_TIME}} seconds after it hits a wall.
- **Beam:** a circle builds at its horn, then a level beam crosses the hall for {{Unicorn.BEAM_TIME}} second, with {{UNICORN_BEAM_DAMAGE}} damage every {{UNICORN_BEAM_INTERVAL}} seconds. It does not follow you, so jump or stand behind a block.
- **Stomp:** only when you are within {{tiles UNICORN_STOMP_RANGE}} tiles. It rears up, then lands and sends a wave along the floor both ways. Jump over the wave.

It leaves when you go more than {{UNICORN_LEASH}} tiles from its altar.
`,
        KnightLord: `
He sits on his throne until every guard is dead and you come within {{LORD_WAKE}} tiles of him. Then the gate shuts and he stands up.
- **Cleave:** when you are within {{tiles LORD_CLEAVE_RANGE}} tiles. He raises his sword for {{KnightLord.RAISE_TIME}} seconds, then hits everyone in front of him for {{LORD_CLEAVE_DAMAGE}} damage. If you are still near, he turns to you and cuts again, up to three times under half health. Get away from him.
- **Leap:** when you are further away. He jumps at the spot you stand on and hits everyone within {{tiles LORD_LEAP_RANGE}} tiles of it for {{LORD_LEAP_DAMAGE}} damage. The floor glows where he lands: run out of it. His sword stays stuck for {{KnightLord.LAND_TIME}} seconds, a good time to hit him.
- **Oath fires:** he drives his sword into the floor. It glows for {{KnightLord.FIRE_TELL.1}} seconds, then fires rise {{LORD_FIRE_GAP}} tiles apart for {{LORD_FIRE_DAMAGE}} damage, one of them under you, then a second row in the gaps. They are too high to jump, so step between them, twice.
- **Wall:** a wall of mana blocks {{LORD_WALL_HEIGHT}} high comes up {{LORD_WALL_GAP}} tiles behind you, each with {{LORD_WALL_HP}} health. Then he sends a slash or rushes, by turns.
- **Slash:** a fast cut of light flies level along the hall. Jump over it. He also uses it without a wall when you are further away.
- **Rush:** he runs through you, blade first, for {{LORD_RUSH_DAMAGE}} damage, up to the wall. Jump over him. Whatever stops him leaves him dazed for {{KnightLord.DAZE_TIME}} seconds, the best time to hit him.
- **At half health** he calls one shield knight and one lance knight, once. From then on he also rests less and less.

He sits down again when you go more than {{LORD_LEASH}} tiles away, and his knights leave with him.
`,
        MagmaGolem: `
It walks at you slowly until it is {{tiles GOLEM_NEAR}} tiles away. Its crust lets only {{percent GOLEM_CRUST}} of a hit through while it is whole.
- **Slam:** when you are within {{tiles GOLEM_SLAM_RANGE}} tiles. It raises its fists for at least {{MagmaGolem.RAISE_TIME}} seconds, then sends a burning wave along the floor both ways for {{GOLEM_WAVE_DAMAGE}} damage. Jump over it. Under half health it does this twice.
- **Fire breath:** when you are close. It breathes in for {{GOLEM_BREATH_TELL}} seconds, then pours fire {{tiles GOLEM_BREATH_RANGE}} tiles over the side it faces for {{MagmaGolem.BREATH_TIME}} seconds. Each hit is {{GOLEM_BREATH_DAMAGE}} damage and burns. It does not turn, and hits land in full meanwhile, so climb over it (touching it does not hurt then) and attack its back, or back away.
- **Cave-in:** it pounds the floor and {{GOLEM_ROCKS.1}} rocks come down one after the other, {{GOLEM_ROCKS.2}} under half health, each on the spot where you stood {{GOLEM_ROCK_TIME}} second before. They hit for {{GOLEM_ROCK_DAMAGE}}. Keep moving.
- **Throw:** three molten rocks in arcs, one at you and one {{tiles MagmaGolem.ROCK_SPREAD}} tiles to each side. They burst into flame where they land. Its crust does not crack after this one.
- **Eruption:** every magma pool glows for at least {{GOLEM_ERUPT_TELL}} seconds, then throws up fire that rains down around it. Get away from the pools.
- **Cracked open:** after a slam, an eruption or a cave-in its crust stays open for {{GOLEM_CRACK_TIME}} seconds, and hits land in full. Frost on it keeps the crust open for up to {{GOLEM_FROST_HOLD}} seconds more.

It leaves when you go more than {{GOLEM_LEASH}} tiles from its altar.
`,
        StormElemental: `
It flies about {{STORM_RANGE}} tiles beside you and {{STORM_HEIGHT}} above you, and blocks do not stop it. The storm lasts as long as the fight.
- **Strikes:** spots on the ground glow under you and to both sides for {{StormElemental.STRIKE_TELL}} seconds, then lightning hits them for {{STORM_STRIKE_DAMAGE}} damage. This happens {{StormElemental.STRIKE_WAVES}} times in a row, and the second time it aims where you are going. A roof keeps you safe.
- **Your answer to the strikes:** a [[LightningRod]] under the open sky, within {{STORM_ROD_RANGE}} tiles of a glowing spot, draws the lightning. The rod melts, and the elemental sinks down stunned for {{STORM_STUN_TIME}} seconds.
- **Bolts:** a cast circle, then a fan of three lightning bullets for {{STORM_BOLT_DAMAGE}} damage each, that can jump to other players close by.
- **Web:** three lines cross where you stand, and {{STORM_WEB_TELL}} seconds later lightning runs along them for {{STORM_WEB_DAMAGE}} damage. This happens {{StormElemental.STRIKE_WAVES}} times in a row. Step about two tiles aside and stand between the lines.
- **Thunderclap:** it comes down beside you and the wind pulls you in for {{STORM_CLAP_TELL}} seconds. Then thunder hits everyone within {{STORM_CLAP_RADIUS}} tiles for {{STORM_CLAP_DAMAGE}} damage. Run against the wind. Afterwards it hangs low and spent for {{STORM_SPENT_TIME}} seconds, your chance to hit it.
- **Dash:** pulls back for {{StormElemental.AIM_TIME}} seconds, then rushes along a line through where you were, for {{STORM_DASH_DAMAGE}} damage. The sparks it leaves last {{StormElemental.TRAIL_TIME}} seconds and deal {{STORM_TRAIL_DAMAGE}} damage every {{StormElemental.TRAIL_HIT_TIME}} seconds to whoever stands in them. Run away from it, not under it.

Under half health it rests less, dashes twice in a row, and strikes and spins its web one more time.

It leaves when you go more than {{STORM_LEASH}} tiles from its altar.
`,
        IcePhoenix: `
It flies about {{PHOENIX_HEIGHT}} tiles over the floor of its hall, to one side of you.
- **Dive:** a line shows its path for {{IcePhoenix.AIM_TIME}} seconds, then it swoops down through where you were and up on the other side, for {{PHOENIX_DIVE_DAMAGE}} damage. Under half health it dives a second time right after.
- **Shards:** a cast circle, then a fan of five ice shards. {{IcePhoenix.SHARD_WAIT}} seconds later four more go through the gaps of the first, so do not stay where the first fan missed you. Each shard deals {{PHOENIX_SHARD_DAMAGE}} damage. Under half health a third fan follows.
- **Icicles:** ice grows on the ceiling over you and beside you for {{IcePhoenix.ICICLE_TELL}} seconds, then falls. This happens {{IcePhoenix.ICICLE_WAVES}} times, the second time where you are going. There is always room to stand between two. Under half health it happens once more.
- **Ring:** ice shards hang around you for {{IcePhoenix.RING_TELL}} seconds, open to one side, then close in for {{PHOENIX_RING_DAMAGE}} damage. Run out through the gap. Under half health a second ring follows.
- **Blizzard:** a pillar of ice comes up near you, and {{IcePhoenix.CHILL_TELL}} seconds later wind blows through the whole hall for {{PHOENIX_GALE_DAMAGE}} damage every {{IcePhoenix.GALE_HIT_TIME}} seconds. The snow shows which way it will blow: stand behind the pillar. Under half health the wind then turns around, so go to the pillar's other side. Afterwards it hangs low for {{IcePhoenix.SPENT_TIME}} seconds, a good time to hit it.
- **The egg:** out of health it falls as an egg with {{PHOENIX_EGG_HP}} health. Break it within {{PHOENIX_EGG_TIME}} seconds, or it hatches with {{percent PHOENIX_REBIRTH}} of its health and sends shards flying. Each time after that it comes back with half as much.

It leaves when you go more than {{PHOENIX_LEASH}} tiles from its altar.
`,
        MarshToad: `
It moves by leaping and under the mud, and pushes barely move it. Often a second attack follows the first without a rest, always under half health, and under a quarter two more follow. Its rests get shorter too.
- **Leap:** crouches for {{MarshToad.LEAP_TELL}} seconds while a shadow shows where it will land, a little ahead of you. Being hit by it deals {{TOAD_LEAP_DAMAGE}} damage. The landing deals {{TOAD_SHOCK_DAMAGE}} to anyone on the floor within {{tiles TOAD_SHOCK_RANGE}} tiles, so be in the air when it lands. Some leaps are low and quick, others high and slow, so watch the toad and not the clock. It leaps twice in a row, and three times below half health.
- **Tongue:** when you are within {{tiles TOAD_TONGUE_RANGE}} tiles. A line follows you for {{MarshToad.TONGUE_TELL}} seconds and stops {{MarshToad.TONGUE_LOCK}} seconds before the tongue comes. If it catches you, it deals {{TOAD_TONGUE_DAMAGE}} damage, pulls you in and bites for {{TOAD_BITE_DAMAGE}}. Get away from its mouth before the bite.
- **Stuck:** a tongue that hits a block or misses stays stuck for {{TOAD_STUCK_TIME}} seconds. The toad cannot move, and hits deal {{TOAD_STUCK_HURT}} times as much. Below half health it shoots a second time before it gets stuck.
- **Bubbles:** it blows three of them, five below half health. They drift after you for {{TOAD_BUBBLE_TIME}} seconds, slower than you walk, and deal {{TOAD_BUBBLE_DAMAGE}} damage and poison when they touch you. Any spell pops them.
- **Gulp:** it fills up for {{MarshToad.GULP_TELL}} seconds, then sucks in air for {{MarshToad.GULP_TIME}} seconds. Everyone in front of it is pulled to its mouth, which deals {{TOAD_GULP_DAMAGE}} damage. You walk faster than it pulls, so walk away, or get behind it.
- **Burrow:** it sinks into the mud, where nothing hurts it. Bubbles follow you, stop for {{MarshToad.UNDER_LOCK}} seconds, and then it bursts out there for {{TOAD_BURST_DAMAGE}} damage. Walk off the bubbles once they stop. Below half health it does this twice in a row.

It leaves when you go more than {{TOAD_LEASH}} tiles from its altar.
`,
    },

    lists: {
        rune: "A spell is one form with modifiers and triggers around it. Mana is what a cast costs, complexity is how much room a rune takes in your spell.",
        place: "Built once when a world is made. A place you clear stays cleared.",
        creature: "Creatures get stronger with their level, which goes up away from the start and further down.",
    },

    reactions: "An element that lands on a creature still carrying another one uses both up and sets something off. One circle never reacts with itself: the second element has to come from another circle, a trigger or a friend. At most {{MAX_CIRCLE_ELEMENTS}} elements fit in a circle.",

    // Things that arent made by a recipe or found
    made: {
        Wand: "Put together at an [[ArcaneTable]] from a wand rod, a core and a mote.",
        Staff: "Put together at an [[ArcaneTable]] from a staff rod, two cores and a mote.",
        BoundScroll: "Made at a [[ScribesDesk]] from a [[BlankScroll]] and one of your spells.",
    },

    // A line or two under the name of a page, "kind:Name"
    notes: {
        "creature:Beetle": "The easiest creature of the day. A hit throws it on its back, where it cannot hurt you until it gets up.",
        "creature:SmallSlime": "Sits, squashes and hops at you. What is left when bigger slimes split.",
        "creature:Slime": "Sits, squashes and hops at you. It splits into two small slimes when it dies.",
        "creature:BigSlime": "Slow and heavy. It splits into two slimes, and each of those splits again.",
        "creature:Bat": "Flies at you in a wavy line, bites, flies off and comes back.",
        "creature:Zombie": "Walks at you with its arms out. On the surface it comes out at night, and climbs walls up to {{ENEMY_CLIMB}} blocks high.",
        "creature:ScorchedZombie": "A desert zombie. Its touch sets you on fire.",
        "creature:FrostbittenZombie": "A zombie of the snow. Its touch slows you.",
        "creature:RottingZombie": "A zombie of the marsh and the caves. Its touch poisons you.",
        "creature:SkeletonArcher": "Keeps its distance and shoots arrows in an arc. It needs a clear line to you, so any wall is cover. Some wear bone armor, and a worn piece can drop.",
        "creature:ApprenticeMage": "Stays back and casts. The circle in front of it shows a spell is coming.",
        "creature:ShieldKnight": "Its raised shield stops most of a hit from the front. Hit it from behind, from above, or while it bashes.",
        "creature:LanceKnight": "Stands behind a shield knight and thrusts a long lance past the shield. A block stops the lance.",
        "creature:Unicorn": "The first boss, a beast soaked in ley line mana. It charges, sweeps a beam across the hall and stomps waves along the floor.",
        "creature:KnightLord": "Sits on his throne until his guards are dead. An optional fight between the Unicorn and the Magma Golem.",
        "creature:MagmaGolem": "Slow and hard. Its crust stops most of a hit until it cracks after an attack. Frost keeps the cracks open longer.",
        "creature:StormElemental": "Has no lair. You build its altar under the open sky and wait for a thunderstorm: a lightning rod with an arcanite stone on each side of its foot, and one under the rod and under each of those.",
        "creature:IcePhoenix": "Flies and dives. When its health runs out it falls as an egg. Break the egg in time, or it hatches again.",
        "creature:MarshToad": "Leaps, and comes up from under the mud. When its tongue misses it gets stuck, and takes more damage until it is free.",
        "place:RuinedCamp": "The most common place on the surface: what is left of a house, a lookout or a tower, with three guards and a chest.",
        "place:SlimePit": "A pocket in the caves full of slimes, with a vein of ore and the chest of someone who dug too far.",
        "place:MageTower": "A tower with a mage on every floor. The glyph wall at the top teaches each reader one rune they do not know.",
        "place:UnicornLair": "A hall built where two strong ley lines cross.",
        "place:KnightCastle": "A castle in the plains. The gate to the hall opens when every guard is dead.",
        "place:GolemLair": "A basalt hall in the deep layer, with pools of magma in its floor. The magma burns whoever stands on it.",
        "place:PhoenixFortress": "A tower of ice in the snow. Climb past nine guards to open the gate at the top.",
        "place:ToadHollow": "A hall of packed mud under the marsh. A shaft with ledges leads down to it.",
        "biome:Plains": "Rolling green hills with oaks and tall grass.",
        "biome:Desert": "Low dunes over sandstone. Dry, with few caves, and copper and gold in the stone.",
        "biome:Snow": "Tall, sharp hills with pines. Some of the pines hold a bird's nest.",
        "biome:Marsh": "Flat mud with pools of bog that slow you down. It rains a lot, and fireflies come out over the reeds at night.",
        "biome:Caves": "The stone under everything. Always dark, and just as dangerous by day.",
        "biome:Deep": "Hard, dark stone with wide caverns and the best ores. It takes a [[CopperCore]] to dig here.",
    },
};
