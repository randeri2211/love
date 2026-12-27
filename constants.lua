DEBUG = false                   -- Visual debugging: physics shapes, the debug text and the fps in the console
TESTING = false                 -- true: the testing keys below work, new characters start with a full book of spells and every
                                -- rune is known. false is the real game, a build for testers always has it off
-- Development tools, they work without DEBUG and go away once the game has its own ways to do these
DEBUG_DAY_LENGTH = nil          -- A whole day takes this many seconds instead of the world setting(nil for the world setting)
DEBUG_ONE_HIT_BLOCKS = false    -- Any hit breaks a block(bedrock still cant break), for digging around
DEBUG_GLYPH_WALL_KEY = "j"      -- Places a glyph wall at the mouse that teaches a rune you dont know yet
DEBUG_CASTER_KEY = "x"          -- Places a test caster at the mouse(a placeholder until the first casting enemy)
DEBUG_FORGET_KEY = "f"          -- Forgets every rune but the starting ones(to test glyph walls)
DEBUG_GIVE_KEY = "g"            -- Gives every armor piece and wand part to test equipment
DEBUG_GOD = false               -- The player takes no damage
DEV_LINK_PORT = 27615           -- The Stream Deck plugin talks to the game on this local port(see devLink), nil turns it off
DEBUG_WEATHER_KEY = "n"         -- Changes the weather: a storm, rain, clear, then back to what the world has
DEBUG_SLOWER_KEY = "y"          -- Takes 10 Swiftness away, to test movement
DEBUG_FASTER_KEY = "u"          -- Gives 10 Swiftness

SCREEN_X  = 1920
SCREEN_Y  = 1080

TILE_SIZE = 32
-- Art pixels per tile: the art, assets/art32, is drawn 32 pixels to a tile. Every sheet is laid out like the 16 pixel
-- layout, ART_UNIT times bigger, and drawn ART_SCREEN screen pixels a pixel
ART_PIXELS = 32
-- Started with --bench it runs the performance benchmark and quits(see benchmark.lua)
-- Started with --loot-graph it writes the item graph data and quits(see tools/lootGraph/dump.lua)
BENCHMARK = false
LOOT_GRAPH = false
WIKI = false                    -- --wiki writes the wiki's data and pictures and quits(see tools/wiki/dump.lua)
RUN_TESTS = false               -- --test runs tests/lootTests and quits
BALANCE_REPORT = false          -- --balance prints tests/balanceReport and quits
TUNE_LEAP = false               -- --tune-leap changes the timing of the Knight Lord's sword live(see tools/leapTune)
BOSS_FIGHT = nil                -- --boss <name> starts at that boss's lair, geared for it(see tools/bossFight)
AUTOMATON_TEST = false          -- --automaton starts in a small base with a bound automaton(see tools/automatonTest)
-- Multiplayer without the menu(see network/net.lua): --host <world> plays that world and listens for players,
-- --join <address> connects to a host, --name <name> and --port <number> go with either
LAUNCH_HOST, LAUNCH_JOIN, LAUNCH_NAME, LAUNCH_PORT = nil, nil, nil, nil
-- Testing a bad connection on one computer: --lag <ms> holds every message this computer sends that long, --loss
-- <percent> drops that many of the ones that may be lost(snapshots)
NET_FAKE_LAG, NET_FAKE_LOSS = 0, 0
-- A dedicated server(see network/server): --server runs a world for the players who join, with no window and no
-- player of its own, settings from server.txt in the save folder(launch options win)
SERVER = false
SERVER_SAVE_INTERVAL = 300          -- Seconds between a dedicated server's own saves
for i, a in ipairs(arg or {}) do
    BENCHMARK = BENCHMARK or a == "--bench"
    LOOT_GRAPH = LOOT_GRAPH or a == "--loot-graph"
    WIKI = WIKI or a == "--wiki"
    RUN_TESTS = RUN_TESTS or a == "--test"
    BALANCE_REPORT = BALANCE_REPORT or a == "--balance"
    AUTOMATON_TEST = AUTOMATON_TEST or a == "--automaton"
    TUNE_LEAP = TUNE_LEAP or a == "--tune-leap"
    local value = (arg or {})[i + 1]
    if a == "--boss" then
        BOSS_FIGHT = value or ""
    elseif a == "--host" then
        LAUNCH_HOST = value
    elseif a == "--join" then
        LAUNCH_JOIN = value
    elseif a == "--name" then
        LAUNCH_NAME = value
    elseif a == "--port" then
        LAUNCH_PORT = tonumber(value)
    elseif a == "--server" then
        SERVER = true
    elseif a == "--lag" then
        NET_FAKE_LAG = tonumber(value) or 0
    elseif a == "--loss" then
        NET_FAKE_LOSS = tonumber(value) or 0
    end
end
-- A build for testers(see tools/build) has a release.lua next to main.lua, every development tool is off in it
-- It returns the build's version: the day and commit it was built from, "+changes" when there were uncommitted changes
local release = love.filesystem.getInfo("release.lua") ~= nil and love.filesystem.load("release.lua")() or nil
RELEASE = release ~= nil
GAME_VERSION = release ~= nil and release.version or "dev"     -- On the main menu and in crash logs(see crashLog)
GAME_NAME = "Magiam fac"        -- Latin for "make magic", a working name: the window title, and in a build the exe and save folder
if RELEASE then
    DEBUG = false
    TESTING = false
    DEBUG_DAY_LENGTH = nil
    DEBUG_ONE_HIT_BLOCKS = false
    DEBUG_GOD = false
    DEV_LINK_PORT = nil
    BENCHMARK = false
    LOOT_GRAPH = false
    WIKI = false
    RUN_TESTS = false
    BALANCE_REPORT = false
    BOSS_FIGHT = nil
    AUTOMATON_TEST = false
    TUNE_LEAP = false
end
if not TESTING then
    DEBUG_GLYPH_WALL_KEY = nil
    DEBUG_CASTER_KEY = nil
    DEBUG_FORGET_KEY = nil
    DEBUG_GIVE_KEY = nil
    DEBUG_WEATHER_KEY = nil
    DEBUG_SLOWER_KEY = nil
    DEBUG_FASTER_KEY = nil
end
ART_FOLDER = "assets/art32/"     -- The game's art, the one art folder
ART_UNIT = ART_PIXELS / 16          -- Art pixels for every pixel of the 16 pixel layout(cells, pivots, anchors)
ART_SCREEN = TILE_SIZE / ART_PIXELS -- Screen pixels per art pixel
TILES_PER_METER = 1

GRAVITY_MULTIPLIER = 2.5       -- Real world gravity felt too floaty, this makes falling snappier
GRAVITY = 9.8 * TILE_SIZE * TILES_PER_METER * GRAVITY_MULTIPLIER
MAX_FALL_SPEED = 20 * TILE_SIZE -- Gravity stops speeding entities up past this, other pushes can still go faster
LINEAR_DAMPING = 0.2
JUMP_GRAVITY_SCALE = 0.4        -- Gravity while rising with the jump key held
GROUND_RAY_SPOTS = {0, -0.4, 0.4}   -- Where the ground rays go across the feet, as a part of the body width
GROUND_RAY_START = 0.3          -- How far inside the body the rays start, as a part of the width

-- Jump launch speed, worked out from how high a held jump should go so changing gravity keeps the height
JUMP_TILES = 4.5
BASE_JUMP_HEIGHT = math.sqrt(2 * JUMP_GRAVITY_SCALE * GRAVITY * JUMP_TILES * TILE_SIZE)
BASE_MOVE_SPEED = 4 * TILE_SIZE
BASE_HP = 100
BLOCK_CRACKS = {0.75, 0.5, 0.25}    -- A block at or under each part of its health shows the next cracks(see Block:cracks)
BLOCK_HEAL_DELAY = 10       -- Seconds a damaged block waits after its last hit before it heals(see Map:healBlocks)
BLOCK_HEAL_TIME = 5         -- Seconds it takes to heal from nearly broken to whole
TOO_HARD_TIME = 1.2         -- Seconds between two "Too hard" words for the same player(see Block:tooHard)
NEEDS_DIG_HITS = 4          -- Hits on one block without a Dig rune before the player is told, each within this many seconds of the last
NEEDS_DIG_TIME = 2
BASE_BLOCK_HP = 12          -- Spells only deal terrainDamage of their damage to blocks
BASE_HP_REGEN = 0
BASE_MANA = 100
BASE_MANA_REGEN = 1
MAX_COOLDOWN_REDUCTION = 0.9
MIN_COOLDOWN_REDUCTION = -1     -- Negative stats can at most double cooldowns

BASE_MAX_COMPLEXITY = 50        -- Spells above the caster max complexity cant be cast
MIN_MAX_COMPLEXITY = 10         -- Negative intelligence cant go below this
COOLDOWN_PER_COMPLEXITY = 0.02  -- Seconds of cooldown for each point of spell complexity

MAX_SPELL_DEPTH = 3     -- How many circles deep triggers can nest(the main circle counts as 1)
SPELL_SLOTS = 6         -- Rune slots in the ring of every magic circle
MAX_CIRCLE_ELEMENTS = 2 -- Different elements one circle holds, a trigger's child circle counts on its own

-- Params every form has, so "default" modifier effects can always use them(forms override in their defaults)
BASE_SPELL_PARAMS = {
    damage = 10,
    lifetime = 2,
    count = 1,                  -- Projectiles per cast, Split multiplies it
    spread = math.rad(30),      -- Fan angle used when count > 1
    terrainDamage = 0.1,        -- Part of the damage blocks take, Dig rune raises it
    manaScale = 1,              -- Multiplies the whole spell mana cost(cheap rapid fire forms and weakening runes lower it)
    complexityScale = 1,        -- Multiplies the whole spell complexity(weakening runes lower it)
    cooldownScale = 1,          -- Multiplies the cooldown(rapid fire forms lower it)
    recoil = 0,                 -- Pushes the caster away from the aim, Recoil rune raises it
    repeats = 1,                -- Casts in a row per cast, Repeat rune multiplies it
    gravityX = 0,               -- Way gravity pulls the spell(bullets fall, lasers bend), an arrow on Gravity turns it
    gravityY = 1,
    knockback = 1,              -- How hard a hit shoves what it hits, the way the spell was going
    recoilDirX = 0,             -- Way an arrow on Recoil pushes, drawn as if facing right(see Spell.facingDirection)
    recoilDirY = 0,             -- 0, 0 is no arrow: recoil pushes away from the aim and dashes go toward it
    grow = 0, harvest = 0,      -- Grow and Harvest runes on it, for the crops it touches(see magic/tending)
    glow = 0,                   -- Light runes on it, each makes it a brighter light source(see Form:light)
    -- Element runes switch these on(see magic/elements), 0 is off
    burnDps = 0, burnTime = 0,          -- Fire: damage per second while burning, and for how long
    burnKindle = 0, burnSpread = 0,     -- Fire: spiral marks(the burn ramps up) and spark marks(it passes on when the target dies)
    frostSlow = 0, frostTime = 0,       -- Frost: part of the speed taken away, and for how long
    frostShatter = 0,                   -- Frost: extra part of the damage hits deal to something it slowed
    poisonDps = 0, poisonTime = 0,      -- Poison: damage per second per stack, and for how long
    poisonMax = 0,                      -- Poison: most stacks it builds to(dots on the rune raise it)
    chainTargets = 0,                   -- Lightning: how many enemies a hit jumps to(forks on the rune raise it)
    chainDamage = 0, chainRange = 0,    -- Lightning: part of the hit that jumps to nearby enemies, and how far(pixels)
}

-- Elements(see magic/elements and magic/statuses)
STATUS_TICK = 0.5               -- Seconds between burn and poison damage
POISON_MAX_STACKS = 3           -- Poison hits add up to this many stacks
FROST_MAX_SLOW = 1              -- All of the speed is a full freeze(Frost dots get there)
FREEZE_IMMUNITY = 4             -- Seconds after a full freeze ends before that creature can be frozen solid again
FREEZE_IMMUNE_SLOW = 0.7        -- Most Frost slows it during those seconds, so nothing is frozen to death without moving
FROST_SHATTER = 0.25            -- Hits on something Frost slowed deal this much more damage(Damage runes and crack marks raise it)
-- Frost marks: every dot adds FREEZE_STEP slow and keeps FREEZE_TIME of the time(three dots freeze solid),
-- every crack multiplies the shatter by SHATTER_STEP and keeps SHATTER_TIME of the time
FREEZE_STEP = 0.2
FREEZE_TIME = 0.75
SHATTER_STEP = 1.8
SHATTER_TIME = 0.6
-- Element reactions(see magic/reactions), damage parts are of the hit that set it off and of the whole burn in it
REACTION_COOLDOWN = 1.5         -- Seconds before the same creature can react again
REACTION_ON_PLAYERS = 0.5       -- How strong they are on a player
REACTION_LOOK = 1.6 * TILE_SIZE -- Half the size of the burst every one shows
STEAM_RANGE = 2.5 * TILE_SIZE
STEAM_TIME = 4                  -- Seconds the cloud stays
STEAM_BURN = 0.5
STEAM_HIT = 0.4
OVERLOAD_RANGE = 3 * TILE_SIZE  -- Half as strong at its edge
OVERLOAD_HIT = 0.6
OVERLOAD_PUSH = 11 * TILE_SIZE
BLIGHT_BURN = 1
CONDUCT_RANGE = 7 * TILE_SIZE
CONDUCT_TARGETS = 6             -- The one that was hit counts
CONDUCT_HIT = 0.8
BRITTLE_TIME = 6
BRITTLE_AMOUNT = 0.25           -- Taken off its armor and every resistance, under 0 it takes that much more
SEPTIC_RANGE = 6 * TILE_SIZE
SEPTIC_TARGETS = 4
CHAIN_TARGETS = 2               -- Enemies a Lightning hit jumps to
-- Poison dots: every dot allows one more stack and makes every stack weaker by POISON_DOT_SCALE(a higher cap, a slower ramp)
POISON_DOT_SCALE = 0.9
-- Lightning forks: every fork adds a jump target and makes every jump weaker by LIGHTNING_FORK_SCALE
LIGHTNING_FORK_SCALE = 0.85
-- Fire marks: every flame burns FLARE_STEP times faster for that much less time(waves the other way, the same total),
-- every spiral starts the burn KINDLE_STEP weaker and lets it grow to KINDLE_STEP stronger over KINDLE_TIME of burning,
-- every spark passes the burn on once to the nearest creature within WILDFIRE_RANGE when the burning one dies
FLARE_STEP = 1.5
KINDLE_STEP = 0.3
KINDLE_TIME = 3
WILDFIRE_RANGE = 5 * TILE_SIZE
WILDFIRE_COMPLEXITY = 2         -- Extra complexity and mana a spark costs, it adds power instead of trading it
WILDFIRE_MANA = 1
ELEMENT_PARTICLES = 1500        -- Most element particles at once
HELD_IMPACT_TIME = 0.12         -- Seconds between the impacts a held laser shows

-- Self form(spells on the caster)
SELF_HEAL = 20                  -- HP the first Damage rune heals over a Self spell, more runes heal more
SELF_DASH_SPEED = 32 * TILE_SIZE    -- Push speed of a Recoil dash on Self, about 5 tiles of dash
SELF_DASH_VERTICAL = 0.6        -- Up and down dashes are weaker, vertical pushes only fight gravity

KNOCKBACK_SPEED = 8 * TILE_SIZE -- Push speed of a knockback 1 hit, about a tile and a third of shove
KNOCKBACK_LIFT = 0.25           -- Small hop on every knockback, so knocked enemies leave the ground
KNOCKBACK_VERTICAL = 0.35       -- Up and down pushes are weaker, sideways pushes fade fast but vertical ones only fight gravity

REPEAT_DELAY = 0.1              -- Seconds between the casts of a Repeat
RECOIL_SPEED = 6 * TILE_SIZE * math.sqrt(GRAVITY_MULTIPLIER)    -- Push speed of one Recoil rune on a normal cast(scaled so rocket jumps keep their height)
BOSS_PUSH_CAP = 10 * TILE_SIZE  -- Fastest a boss is ever shoved, stacked Repel runes dont throw it through its hall
BOSS_PUSHED = {lord = 0.6, golem = 0.5, toad = 0.5, storm = 0.7, phoenix = 0.8}     -- Part of a knockback they take, the others take all of it
PUSH_DECAY = 6                  -- How fast horizontal knockback fades(per second)

AREA_PULL_SPEED = 120           -- Pixels per second a gravity Area pulls enemies toward its center
CREATURE_REACH = 3 * TILE_SIZE  -- Pixels from a creature's center to the far edge of the biggest one, a quick first check

-- Magic circle shown in the world when a spell is cast
CAST_CIRCLE_SCALE = 0.2         -- Size compared to the editor circle
CAST_CIRCLE_TIME = 1.0          -- Seconds until it fades out
CAST_DRAW_IN_TIME = 0.4         -- Seconds for the circle to draw itself
-- Enemy casts(see magic/enemyCasting): the circle builds part by part(MagicCircle.timeline) before the spell goes off
CAST_RING_TIME = 0.4            -- Seconds a circle takes to spiral in
CAST_RUNE_TIME = 0.3            -- Seconds every rune takes to appear after it
-- Player casts build quicker than enemy ones, cast speed(the Concentration stat, gear later) makes both quicker
PLAYER_CAST_RING_TIME = 0.15
PLAYER_CAST_RUNE_TIME = 0.07
CONCENTRATION_CAST_SPEED = 0.03 -- Cast speed every point of Concentration adds
STRENGTH_ARMOR = 0.05           -- Part of the worn armor defense every point of Strength adds(10 Strength, +50% defense)
STRENGTH_TOUCH = 0.05           -- Part of a creature's touch damage every point of Strength adds(zombies, not the player)
CONSTITUTION_HP = 5             -- Max HP every point of Constitution adds
WISDOM_MANA = 5                 -- Max mana every point of Wisdom adds(a bigger bar for each fight, Concentration refills it)
CONSTITUTION_HP_REGEN = 0.05    -- HP a second every point of Constitution adds

-- Experience and levels(see components/stats/levels)
XP_BASE = 100                   -- XP from level 1 to 2, the next ones need XP_BASE * level ^ XP_EXPONENT
XP_EXPONENT = 2                 -- Each level costs about 10 more same-level kills than the last(was 1.5, too fast)
STAT_POINTS_PER_LEVEL = 3
MAX_LEVEL = 99
LEVEL_DISTANCE = 200            -- Enemies are one level higher every this many tiles from spawn
LEVEL_DEPTH = 100               -- And every this many tiles under the surface
RUNE_XP = 50                    -- XP for learning a rune you didnt know(a glyph wall)
LEVEL_SPREAD = 0.4              -- Enemies are up to this part of an area's level above or below it, at least 1(6 to 14 around 10)
-- What every level past 1 adds to an enemy on top of its stat points, as a part of it(0.12 is +12%). Bosses have no level
ENEMY_LEVEL_HP = 0.12
ENEMY_LEVEL_HIT = 0.1           -- Touches, arrows, lances and bashes
ENEMY_LEVEL_SPELL = 0.03        -- Spells, less: Intelligence and the wands they hold grow with the level already
ENEMY_SPELL_DAMAGE = 1.15       -- And every enemy spell from level 1
LEVEL_COLOR = {1, 0.85, 0.4}    -- Level up messages and the XP bar
BOSS_COLOR = {0.85, 0.6, 1}     -- Boss messages and the boss health bar
MIN_CAST_SPEED = 0.2
LASER_COLD = 0.6                -- Part of its damage a held laser starts at
LASER_WARM_TIME = 1             -- Seconds held until it does all of it, whatever it hits(see Laser:updateHeld)
LASER_RELEASE_FADE = 0.12       -- Seconds a held laser takes to fade after the cast button is let go
ENEMY_CAST_RANGE = 18           -- Tiles an enemy casts at the player from, it needs a clear line to them
ENEMY_CAST_REST = 1.5           -- Seconds after a cast before an enemy starts the next one
ENEMY_CAST_SCALE = 0.3          -- Size of an enemy cast circle compared to the editor circle
ENEMY_CAST_OFFSET = 2.4         -- Tiles in front of the enemy the circle builds, toward the player
-- The Echo Charm(echoSight, see Enemies:drawEcho): enemies this close standing in light this dim get a pulsing mark
ECHO_RANGE = 22                 -- Tiles
ECHO_DARK = 0.35                -- Brightest light(the strongest of r, g, b) that still counts as dark
ECHO_COLOR = {0.62, 0.85, 1}
ECHO_PULSE = 1.2                -- Seconds a ring takes to grow out
-- The Prospector's Loupe(oreSight, see world_utils/oreSight)
ORE_SIGHT_RANGE = 12            -- Tiles
ORE_SIGHT_REFRESH = 0.4         -- Seconds between looking for ores
ORE_SIGHT_PULSE = 1.8           -- Seconds a glint takes to run out to the range
STILL_TIME = 1                  -- Seconds standing still before the Stillwater Pendant works
BLOOD_CAST_FLOOR = 0.2          -- Part of max HP casting with blood never goes under(the Blood Quill)
LAST_STAND_COLOR = {1, 0.6, 0.25}
LAST_STAND_GRACE = 1            -- Seconds nothing hurts the wearer after an Undying Coal saved it
CAST_CIRCLE_OFFSET = TILE_SIZE  -- Distance in front of the cast point, toward the aim

-- Mana added to the parent spell cost for each trigger it has, by trigger event
-- The child spell pays its own cost when the trigger happens
TRIGGER_CHAIN_COST = {
    onHit = 3,
    onExpire = 2,
}


DATA_SPACING = 4

CAMERA_RENDER_OFFSET = 20

PLAYER_FILENAME = "player"
MAP_FILENAME = "map"
ENTITIES_FILENAME = "entities_file"
SPELLS_FILENAME = "spells"
INVENTORY_FILENAME = "inventory"
EQUIPMENT_FILENAME = "equipment"
EXPLORED_FILENAME = "explored"      -- What its owner has seen of a world(see world_utils/explored)
SAVE_FOLDER = "saves"
SETTINGS_FILE = "settings"          -- The sound and the look of the windows(see world_utils/settings), next to the saves folder
SOUND_FOLDER = "assets/sounds/"
RAIN_SOUND_DEPTH = 12               -- Tiles under the surface where the rain cant be heard anymore
SLAM_SOUND_SIZE = TILE_SIZE * 1.3    -- An impact this big also sounds heavy
HURT_SOUND_GAP = 0.25               -- Least seconds between two hurt sounds of one creature
MULTIPLAYER_FILE = "multiplayer"    -- What the multiplayer screen was last filled with, next to the saves folder
DEFAULT_PORT = 22122                -- The port a host listens on unless another is typed(see ui/multiplayerMenu)
MAX_PLAYERS = 4                     -- Most players in one world, the host included
DEFAULT_MAX_PLAYERS = 4
SNAPSHOT_RATE = 20                  -- Times a second the host tells everyone where the players are(see network/playerSync)
OWNER_NAME = "snaposaurus"          -- The player who plays a world on its own computer: its folder in the world's save
NET_TIMEOUT = 10                    -- Seconds without a word before a connection counts as lost
NET_VIEW_DISTANCE = 40              -- Tiles around a joined player that the host tells it about enemies and drops in
TRUSTED_MOVE = 6                    -- Tiles a joined computer's player may be from where the host has them and be believed
PLAYERS_FOLDER = "players"       -- Inside a world folder, a folder for each player(see playerFolder in world_utils/scene)

SPAWN_X = 0.5       -- Relative to world so on a scale of 0-1
SPAWN_Y = 0.1       -- Relative to world so on a scale of 0-1

PLAYER_WIDTH = TILE_SIZE * 0.8
PLAYER_HEIGHT = 2 * TILE_SIZE * 0.98
PLAYER_SKIN = "player"     -- Skin sheet in assets/skins(nil draws the plain colored body)

-- Zombie, a slow humanoid that walks at the player
ZOMBIE_HP = 42
ZOMBIE_SPEED = BASE_MOVE_SPEED * 0.45
ZOMBIE_CONTACT_DAMAGE = 13         -- Touching the player hits them, shown as a swipe(see Zombie:onMeleeHit)
ZOMBIE_XP = 10                     -- XP a zombie gives, times its level

-- Hit reaction and death
-- Slimes(see entities/slime): big ones split into two medium, medium into two small, every size can spawn
-- {size in tiles, hp, touch damage, xp}
SLIME_SIZES = {
    big = {size = 2, hp = 56, touch = 15, xp = 12, splits = "medium"},
    medium = {size = 1.5, hp = 25, touch = 10, xp = 6, splits = "small"},
    small = {size = 1, hp = 16, touch = 6, xp = 3},
}
SLIME_HOP_WAIT = {0.8, 1.6}         -- Seconds it sits between hops
SLIME_HOP_SPEED = 3.5 * TILE_SIZE   -- Sideways speed of a hop
SLIME_HOP_HEIGHT = 0.75             -- Of the player jump
-- Cave bats(see entities/bat): fly at the player in a wavy line, back off after a bite, swoop again
BAT_HP = 17
BAT_TOUCH = 8
BAT_XP = 5
BAT_SPEED = 4 * TILE_SIZE
BAT_RETREAT_TIME = 0.9              -- Seconds it flies away after a bite
-- Beetles(see entities/beetle), the easy creature of the day: a hit throws them on their back for a moment
BEETLE_HP = 22
BEETLE_TOUCH = 5
BEETLE_XP = 4
BEETLE_SPEED = BASE_MOVE_SPEED * 0.4
BEETLE_FLIP_TIME = 1.2
-- Skeleton archers(see entities/skeletonArcher): keep their distance and shoot arrows in an arc
SKELETON_HP = 36
SKELETON_TOUCH = 7
SKELETON_XP = 12
SKELETON_SPEED = BASE_MOVE_SPEED * 0.5
SKELETON_RANGE = {5 * TILE_SIZE, 11 * TILE_SIZE}    -- It backs off closer than this and walks in further than that
SKELETON_AIM_TIME = 0.7             -- Seconds drawing the bow before it shoots
SKELETON_SHOT_REST = 1.8            -- Seconds between shots
SKELETON_ARMOR_WEAR = 0.3           -- Chance each Bone armor piece is worn by a level 1 skeleton(see Zombie:rollArmor)
SKELETON_ARMOR_LEVEL = 0.04         -- Added to it for every level past 1
SKELETON_ARMOR_MAX = 0.8
SKELETON_ARMOR_DROP = 0.12          -- Chance each piece it wore drops when it dies
-- Apprentice mages(see entities/apprenticeMage): keep their distance and cast a fire or frost bullet
-- The Unicorn, the first boss(see entities/unicorn)
UNICORN_HP = 2000               -- For iron tools with all six slots full, it was 450 for two Damage runes
UNICORN_XP = 400
UNICORN_SPEED = BASE_MOVE_SPEED * 0.8
UNICORN_RANGE = {6 * TILE_SIZE, 11 * TILE_SIZE}     -- It backs off closer than this and comes in further than that
UNICORN_TOUCH = 15                  -- Its touch, and a charge running through a player
UNICORN_CHARGE_DAMAGE = 45
UNICORN_CHARGE_SPEED = 15 * TILE_SIZE
UNICORN_CHARGE_TIME = 3             -- Most seconds a charge runs without hitting a wall
UNICORN_BEAM_DAMAGE = 11            -- Every hit of its horn beam
UNICORN_BEAM_INTERVAL = 0.2         -- Seconds between beam hits
UNICORN_LOW_REST = 0.4              -- Part of its rest between attacks left when it is almost dead, all of it from half health up
UNICORN_STOMP_RANGE = 16 * TILE_SIZE    -- It only stomps with the player this close
UNICORN_RING_TIME = 0.5             -- Its cast circles, slower than a mage's so they read as a tell
UNICORN_RUNE_TIME = 0.17
UNICORN_LEASH = 45                  -- Tiles from its altar the player can go before it leaves
UNICORN_ARENA = 18.5                -- Tiles from its altar it stays within: the left wall, a tile short of the door
UNICORN_CHARGE_ROOM = 5             -- Tiles ahead it needs to charge
UNICORN_LIGHT = {0.75, 0.6, 1}
-- The castle knights(see entities/castleKnights), in the iron armor they wear
KNIGHT_HP = 45
LANCER_HP = 35
KNIGHT_XP = 25
KNIGHT_SPEED = BASE_MOVE_SPEED * 0.35
KNIGHT_ALERT = 4                    -- Seconds it goes on after a player it cant see anymore
KNIGHT_ARMOR_DROP = 0.04            -- Chance of each piece it wore, and its shield
KNIGHT_TOUCH = 6
KNIGHT_SHIELD = 0.15                -- Part of a hit that gets past the shield from the front
KNIGHT_SHIELD_PUSH = 0.3            -- Part of a push it takes behind it
KNIGHT_TURN_TIME = 0.7              -- Seconds it takes to turn around
KNIGHT_BASH_RANGE = 2.2 * TILE_SIZE
KNIGHT_BASH_TELL = 0.6              -- Its shield is down from here until KNIGHT_OPEN_TIME after the bash
KNIGHT_BASH_TIME = 0.3
KNIGHT_BASH_SPEED = 5               -- Times its walking speed
KNIGHT_BASH_DAMAGE = 14
KNIGHT_OPEN_TIME = 1.2
KNIGHT_BASH_REST = 1.6              -- Seconds behind the shield before it bashes again
LANCER_GAP = 1.5 * TILE_SIZE        -- How far behind its shield knight it stays
LANCER_ALONE = 3.5 * TILE_SIZE      -- And from the player without one
LANCER_PARTNER_RANGE = 9 * TILE_SIZE
LANCE_DAMAGE = 13
LANCE_LENGTH = 2 * TILE_SIZE        -- From the hand to the tip at rest
LANCE_REACH = 5.5 * TILE_SIZE       -- Stretched out
LANCE_PITCH = math.rad(25)          -- Most it points up or down
LANCE_TELL = 0.8
LANCE_LOCK = 0.3                    -- Seconds before it comes that it stops following
LANCE_TIME = 0.12                   -- Out, then it stays out for LANCE_HOLD and comes back in LANCE_PULL
LANCE_HOLD = 0.2
LANCE_PULL = 0.4
LANCE_REST = 1.5
-- The Knight Lord(see entities/knightLord), the castle's optional boss
LORD_HP = 3000                      -- For spells with all six slots full of Damage, not two(see tests/balanceReport)
LORD_KNIGHT_HP = 0.3                -- Part of a castle knight's health the two he calls have: a distraction, he is the fight
LORD_XP = 600
LORD_SPEED = BASE_MOVE_SPEED * 0.5
LORD_SIZE = 1.5                     -- Times a player
LORD_TOUCH = 25
LORD_CLEAVE_DAMAGE = 55
LORD_CLEAVE_RANGE = 4 * TILE_SIZE
LORD_RUSH_DAMAGE = 70
LORD_RUSH_SPEED = 12 * TILE_SIZE
LORD_LEAP_DAMAGE = 70
LORD_LEAP_RANGE = 2.5 * TILE_SIZE   -- To each side of where he lands
LORD_LEAP_HEIGHT = 4.5 * TILE_SIZE
LORD_FIRE_DAMAGE = 50
LORD_FIRE_GAP = 4                   -- Tiles from one fire of his to the next, the second row comes up between the first
LORD_FIRE_WIDTH = 1.6 * TILE_SIZE
LORD_FIRE_HEIGHT = 5 * TILE_SIZE    -- Too high to jump
LORD_LOW_REST = 0.5                 -- Part of his rest between attacks left when he is almost dead(see Boss:restTime)
LORD_WALL_GAP = 4                   -- Tiles behind its player that the wall comes up
LORD_WALL_HEIGHT = 4                -- Tiles
LORD_WALL_TIME = 5                  -- Seconds it stands
LORD_WALL_HP = 25                   -- Of each of its blocks, about 4 bullets with every slot full of Damage
LORD_ARENA = 14
LORD_LEASH = 40
LORD_WAKE = 11                      -- Tiles from his throne a player can come before he stands up
CASTLE_LEVEL = 7                    -- His knights are never weaker than this
LORD_LIGHT = {1, 0.4, 0.28}          -- The oath light in his sword
CASTLE_LIGHT = {1, 0.75, 0.45}

-- The Magma Golem(see entities/magmaGolem), slow and heavy, its crust blocks most of a hit until it cracks
GOLEM_HP = 3000                     -- For full spells, and two thirds of the damage gets through its crust
GOLEM_XP = 900
GOLEM_SPEED = BASE_MOVE_SPEED * 0.4
GOLEM_TOUCH = 30
GOLEM_CRUST = 0.4                   -- Part of a hit that gets through its crust
GOLEM_CRACK_TIME = 2.6              -- Seconds the crust stays open after a slam or an eruption
GOLEM_FROST_HOLD = 2                -- Most seconds Frost on it keeps the crust open longer
GOLEM_RESIST = {Fire = 80, Frost = -50}
GOLEM_NEAR = 4 * TILE_SIZE          -- It walks at the player until this close
GOLEM_SLAM_RANGE = 14 * TILE_SIZE
GOLEM_WAVE_DAMAGE = 60              -- Of its bullets, whatever their runes make of it
GOLEM_THROW_DAMAGE = 50
GOLEM_VENT_DAMAGE = 38
GOLEM_LOW_REST = 0.5                -- Part of its rest between attacks left when it is almost dead(see Boss:restTime)
GOLEM_BREATH_DAMAGE = 45            -- Of its fire breath, and it sets on fire
GOLEM_BREATH_RANGE = 7 * TILE_SIZE  -- From its mouth
GOLEM_BREATH_TELL = 1.1             -- Seconds it breathes in before
GOLEM_ROCK_DAMAGE = 60              -- Of a rock from the roof
GOLEM_ROCK_SIZE = 1.2 * TILE_SIZE   -- How far to each side of its middle one hits
GOLEM_ROCK_TIME = 1                 -- Seconds the floor glows before one lands
GOLEM_ROCKS = {6, 9}                -- How many come down after each other, and under half its health
GOLEM_ERUPT_TELL = 1.2              -- Seconds the magma glows before it erupts
GOLEM_ARENA = 18.5
GOLEM_LEASH = 45
GOLEM_LIGHT = {1, 0.72, 0.5}
MAGMA_LIGHT = {1, 0.6, 0.32}
MAGMA_BURN = 2                      -- How strong the burn from standing on magma is, times a plain Fire hit
-- The Storm Elemental(see entities/stormElemental), fast and in the air
STORM_HP = 3400
STORM_XP = 1400
STORM_SPEED = 9 * TILE_SIZE
STORM_TOUCH = 30
STORM_LOW_REST = 0.5                -- Part of its rest between attacks left when it is almost dead(see Boss:restTime)
STORM_STRIKE_DAMAGE = 62            -- Lightning coming down on a marked spot
STORM_BOLT_DAMAGE = 52
STORM_DASH_DAMAGE = 75
STORM_DASH_SPEED = 26 * TILE_SIZE
STORM_TRAIL_DAMAGE = 34             -- The sparks a dash leaves, twice a second
STORM_WEB_DAMAGE = 65               -- The crossed lines of lightning
STORM_WEB_TELL = 1.15               -- Seconds they show before they light up
STORM_CLAP_DAMAGE = 90              -- The thunderclap around it
STORM_CLAP_TELL = 2.2               -- Seconds it gathers the wind before
STORM_CLAP_RADIUS = 6.5             -- Tiles
STORM_CLAP_PULL = 2                 -- Tiles a second the wind pulls at players meanwhile, they walk at 4
STORM_SPENT_TIME = 2                -- Seconds it hangs low after a thunderclap
STORM_STUN_TIME = 3                 -- Seconds a rod that draws a strike stuns it
STORM_ROD_RANGE = 10                -- Tiles from a marked spot a rod draws its strike
STORM_RANGE = 7                     -- Tiles beside and over its player it flies
STORM_HEIGHT = 4.5
STORM_ARENA = 24                    -- Tiles from its altar it stays within, and how far a player can go before it leaves
STORM_LEASH = 55
STORM_RESIST = {Lightning = 80}
STORM_LIGHT = {0.85, 0.85, 1}
STORM_SUMMON_TIME = 5               -- Seconds its altar draws the storm before it comes(see blocks/stormAltar)
-- The Ice Phoenix(see entities/icePhoenix)
PHOENIX_HP = 4200                   -- Its weakness to Fire takes a third of it off, everyone comes with the golem's rune
PHOENIX_XP = 1400
PHOENIX_SPEED = 9 * TILE_SIZE
PHOENIX_TOUCH = 30
PHOENIX_LOW_REST = 0.5              -- Part of its rest between attacks left when it is almost dead(see Boss:restTime)
PHOENIX_DIVE_DAMAGE = 75
PHOENIX_SHARD_DAMAGE = 50           -- And of an icicle
PHOENIX_RING_DAMAGE = 65            -- The shards that close in around a player
PHOENIX_GALE_DAMAGE = 38            -- The blizzard, every 0.4 seconds
PHOENIX_EGG_HP = 420                -- What it takes to break its egg
PHOENIX_EGG_TIME = 7                -- Seconds until the egg hatches
PHOENIX_REBIRTH = 0.5               -- Part of its health it hatches with, half of that the next time and so on
PHOENIX_RESIST = {Frost = 80, Fire = -50}
PHOENIX_HEIGHT = 6.5                -- Tiles over the floor it flies
PHOENIX_ARENA = 19
PHOENIX_LEASH = 45
PHOENIX_GUARD_LEVEL = 10            -- Its fortress's guards are never weaker than this, however near the start it is
PHOENIX_LIGHT = {0.6, 0.85, 1}
-- The Marsh Toad(see entities/marshToad)
TOAD_HP = 5200
TOAD_XP = 1400
TOAD_TOUCH = 30
TOAD_LOW_REST = 0.5                 -- Part of its rest between attacks left when it is almost dead(see Boss:restTime)
TOAD_LEAP_DAMAGE = 85               -- Landed on by it
TOAD_SHOCK_DAMAGE = 60              -- Standing on the floor near where it lands
TOAD_SHOCK_RANGE = 4.5 * TILE_SIZE
TOAD_TONGUE_DAMAGE = 25
TOAD_TONGUE_RANGE = 13 * TILE_SIZE
TOAD_BITE_DAMAGE = 75               -- Still at its mouth a moment after the tongue pulled them in
TOAD_GULP_DAMAGE = 110              -- Sucked all the way into its mouth
TOAD_BURST_DAMAGE = 95              -- Over it when it comes out of the mud
TOAD_BUBBLE_DAMAGE = 50             -- Touching one of its bubbles
TOAD_BUBBLE_POISON = 3              -- And the poison it leaves, times a plain Poison hit
TOAD_BUBBLE_TIME = 8                -- Seconds one lasts
TOAD_STUCK_TIME = 2.2               -- Seconds its tongue stays stuck out after a miss
TOAD_STUCK_HURT = 1.6               -- How much harder it is hit then
TOAD_RESIST = {Poison = 90, Lightning = -50}
TOAD_ARENA = 18.5
TOAD_LEASH = 45
TOAD_LIGHT = {0.7, 1, 0.55}
UNICORN_LOOK = "noble"                -- Which unicorn is drawn: "ley"(silver blue, dark horn) or "noble"(pearl, gold horn)
MAGE_HP = 34
MAGE_TOUCH = 5
MAGE_XP = 20
MAGE_SPEED = BASE_MOVE_SPEED * 0.45
MAGE_RANGE = {6 * TILE_SIZE, 12 * TILE_SIZE}  -- It backs off closer than this and walks in further than that
MAGE_MANA = 50
MAGE_MANA_REGEN = 6
-- The wand or staff a mage holds(see ApprenticeMage.holds, Zombie:rollTool)
MAGE_WAND_LEVEL = 2             -- Wands from this level
MAGE_STAFF_LEVEL = 6            -- Staves too from this one
MAGE_TOOL_CHANCE = 0.4          -- Chance to hold one, at level 1 numbers(it holds nothing before MAGE_WAND_LEVEL)
MAGE_TOOL_CHANCE_LEVEL = 0.06   -- Added to it for every level past 1
MAGE_TOOL_CHANCE_MAX = 0.95
MAGE_TOOL_DROP = 0.1            -- Chance it drops when the mage dies
MAGE_THRUST_TIME = 0.35         -- Seconds the arms stay pointed after a cast goes off
ARROW_DAMAGE = 12                    -- Plain damage(armor blocks it), Strength makes it stronger like a touch
ARROW_SPEED = 16 * TILE_SIZE
ARROW_GRAVITY = 0.45                -- Of the world gravity, arrows fly in a shallow arc
ARROW_STUCK_TIME = 3                -- Seconds an arrow stays stuck in a block
HIT_FLASH_TIME = 0.15               -- Seconds an enemy shows the hit tint
HIT_TINT = {1, 0.35, 0.35}
DEATH_FALL_TIME = 0.35              -- Seconds falling over
DEATH_FADE_TIME = 0.6               -- Seconds fading out after it fell
ZOMBIE_SKIN = "zombie"

-- Enemies away from the player freeze where blocks have no hitboxes, unless something is happening to them
ENEMY_RETARGET_TIME = 1         -- Seconds an enemy keeps after the same player before it looks for the nearest again
-- How far to each side and up or down an enemy notices a player: the whole screen and a tile more, so one in sight is on its way
ENEMY_SIGHT = {SCREEN_X / 2 + TILE_SIZE, SCREEN_Y / 2 + TILE_SIZE}
ENEMY_CLIMB = 3                 -- Blocks high a wall in its way can be for a walking enemy to jump up it(see Enemy:stepUp)
ENEMY_AWAKE_TIME = 5            -- Seconds an enemy stays awake after it was last hit
ENEMY_LOAD_RADIUS = 6           -- Tiles around an awake enemy that get hitboxes, so it lands on real ground

-- Spawning(see world_utils/spawner), distances in tiles
SPAWNING = true                 -- Off for a calm world while testing
SPAWN_INTERVAL = 3              -- Seconds between spawn tries
SPAWN_MIN_DISTANCE = 34         -- Columns from the player a spawn happens at least, just off the screen
SPAWN_MAX_DISTANCE = 56
SPAWN_HEIGHT = 16               -- Rows above or below the player a spawn can start looking for ground
SPAWN_CAP = 6                   -- Most spawned enemies near the player at once
SPAWN_CAP_DISTANCE = 80         -- How near counts for the cap
SPAWN_DAY_CHANCE = 0.4         -- By day a surface spawn try only goes ahead this often, nights and caves are full rate
DESPAWN_DISTANCE = 90           -- Spawned enemies further than this from the player start to fade from the world
-- Nights on the surface: more and stronger enemies, zombies and skeletons(their spawns say time = "night")
NIGHT_SPAWN_INTERVAL = 20       -- Slower than by day, but every group comes for the player
NIGHT_SPAWN_CAP = 10
NIGHT_SPAWN_MAX_DISTANCE = 46   -- Nearer than by day: enemies this close can move(see manageHitbox) and come at once
HUNT_GIVE_UP_TIME = 20          -- Seconds a hunter gets no closer before it is gone, once it is off the screen
NIGHT_LEVELS = 0.2              -- They are this part of the area's level above it, at least 1
SPAWN_LEAVE_TIME = 3            -- Seconds off the screen before a creature of the other half of the day is gone
DESPAWN_TIME = 15               -- Seconds far away before a spawned enemy is gone

-- Contact damage, enemies with contactDamage hurt the player by touching them
CONTACT_IMMUNITY_TIME = 0.8         -- Seconds after a melee hit(touch or swing) when no melee hit can land(spells still can)
CONTACT_KNOCKBACK = 5 * TILE_SIZE   -- Push away from whatever hit, so the player isnt stuck inside it(0 turns it off)
CONTACT_BLINK_RATE = 12             -- Blinks per second while immune

INTERACT_DISTANCE = 5

MAP_X = 1000        -- The world is infinite sideways, this only sets where column 0 sits in map coordinates
MAP_Y = 5000        -- Height of the world in tiles, bedrock at the bottom

-- World generation(tile rows grow downward, row 0 is the old flat ground)
CHUNK_SIZE = 32         -- Map cells per chunk side, chunks generate the first time they are needed
CHUNK_UNLOAD_DISTANCE = 3   -- Chunks further than this many chunks from the player go back to compact data
CHUNK_UNLOAD_INTERVAL = 2   -- Seconds between checks for chunks to unload
SURFACE_ROW = 0         -- Lowest the ground surface goes, hills rise above it
HILL_HEIGHT = 14        -- How many tiles hills rise above SURFACE_ROW
DIRT_DEPTH = 4          -- Dirt layers under the grass before the stone starts
CAVE_START_DEPTH = 10   -- No caves this close to the surface
ORE_START_DEPTH = 20    -- Ore only this deep under the surface
ORE_THRESHOLD = 0.74    -- Noise above this is ore, 0.74 is about 2% of the deep stone(0.70 is about 5%)
BEDROCK_ROWS = 3        -- Unbreakable rows at the bottom of the world

-- Items and inventory(see items/ and world_utils/drops)
INVENTORY_SIZE = 40             -- Slots, 4 rows of 10
CHEST_NAME_LENGTH = 24          -- Most letters in the name a player gives a chest
CHEST_COLUMNS = 10              -- Chests have rows as wide as the inventory(see blocks/chestBlock)
PLACE_REACH = 6 * TILE_SIZE     -- How far from the player blocks can be placed
PLACE_INTERVAL = 0.12           -- Seconds between blocks while the place button is held
TICK = 1 / 60                   -- Seconds of one game step, the game runs in these whatever the frame rate(see main.lua)
MAX_TICKS_PER_FRAME = 5         -- Steps one frame runs at most, past that the game drops time instead of falling behind
PLACE_OK_COLOR = {0.4, 1, 0.5, 0.9}
PLACE_BLOCKED_COLOR = {1, 0.35, 0.35, 0.9}
HOTBAR_SIZE = 10                -- The first row of the inventory is the hotbar, picked with 1-9 and 0
-- Armor slots in the order they show, name is the key in the equipment component and armor.slot of the items
-- word names a set's piece(BoneHelmet, see registerArmorSet), icon is its shape in ITEM_TILES(assets/items.png)
ARMOR_SLOTS = {
    {name = "head", label = "Helmet", word = "Helmet", icon = "helmet"},
    {name = "chest", label = "Chest", word = "Chestplate", icon = "chestplate"},
    {name = "legs", label = "Leggings", word = "Leggings", icon = "leggings"},
    {name = "feet", label = "Boots", word = "Boots", icon = "boots"},
}
-- Hand slots next to the armor: wands and staves(see items/tools), a staff takes both hands
HAND_SLOTS = {
    {name = "mainHand", label = "Main"},
    {name = "offHand", label = "Off"},
}
-- Trinket slots(see items/trinkets), on a row of their own under the armor and the hands
-- A focus, tome or shield goes in the off hand instead(see items/offHands), a staff leaves no room for one
ACCESSORY_SLOTS = {
    {name = "trinket1", label = "Trinket"},
    {name = "trinket2", label = "Trinket"},
}
-- Mana shields(a tome's manaShield, see Player:updateShield): a bar over the HP that hits drain first and mana refills
MANA_SHIELD_DELAY = 2           -- Seconds after a hit before the shield starts refilling
-- Held items(see Player:updateHeld, Humanoid.setHeldPose): how the hands hold them. angle is degrees forward from the
-- arm, stand holds it straight up, slide moves the hand along it(art pixels), lift and bob float it over the hand,
-- step bobs it with the steps, front draws it over the torso
-- arm and elbow bend the arm(degrees forward from hanging down, then the forearm forward from the upper arm): walking
-- the arm stays bent instead of swinging, casting it is the off arm's pose
HELD_POSES = {
    walk = {
        wand = {angle = 50},
        -- Like a cane: straight up, gripped near the top, the hand forward, lifted with every step
        staff = {stand = true, arm = 10, elbow = 75, slide = 5, step = 1.5},
        focus = {lift = 6, bob = 0.6, arm = 60, elbow = 30, front = true},  -- Held out forward like when casting
        tome = {lift = 1, piece = "tomeClosed"},                    -- Carried shut at the side
        shield = {front = true, arm = 10, elbow = 90, lift = 1},    -- Held up in front, forearm level
    },
    cast = {
        wand = {angle = 0}, staff = {angle = 0, slide = 10},      -- Thrust with the hand down the middle
        -- Held well forward and in front of the body, so they clear the torso from the far arm too
        -- Both float over the hand, the tome open
        focus = {lift = 6, bob = 1, arm = 60, elbow = 30, front = true},  -- Bent a little at the elbow, forearm level
        tome = {lift = 6, bob = 1, arm = 60, elbow = 30, front = true},
        shield = {front = true, arm = 25, elbow = 95, lift = 2},  -- Raised higher, up toward the face
    },
}
STAFF_RAISE = 150               -- Degrees forward from hanging down the staff arm is raised to while the circle builds
STAFF_GRIP = 15                 -- Degrees the other hand is below the staff arm, holding the staff further down
BLOCK_COLOR = {0.95, 0.85, 0.5} -- The "Blocked" popup over the player when a shield stops a hit
-- Popups(see world_utils/popups): short words over the world that rise and fade
POPUP_TIME = 0.8                -- Seconds one lasts
POPUP_RISE = 1.5 * TILE_SIZE    -- Pixels it rises a second
POPUP_SCALE = 1                 -- Of the pixel font
BARE_HANDS_DIG_CAP = 10         -- Hardest block a spell can damage without a wand or staff, below 10(dirt, sand, snow, sandstone, not stone)
OFF_HAND_SHARE = 0.5            -- How much of what it does on its own an off hand wand adds to the main one(was 1: two wands beat one with no trade-off)
-- What the tool kind does to every spell before its parts: wands are faster and weaker, staves slower and stronger
-- Wands also give mana regen(per second, each wand) to keep up with casting fast
TEXT_WRAP_MARGIN = 28       -- How much narrower than a block's screen its long lines wrap(padding and the scroll bar)

TOOL_KINDS = {
    Wand = {damage = 0.85, cooldown = 0.8, manaRegen = 3},
    Staff = {damage = 1.3, cooldown = 1.25, manaRegen = 0},
}
RESPAWN_TIME = 3                -- Seconds dead before the player is back at its bed or the world's start
DEFAULT_DEATH = "Normal"        -- What dying costs in a new world(see world_utils/deathRules)
DEATH_WEAK_TIME = 120           -- Seconds a player is weakened after coming back
DEATH_WEAK_REGEN = 0.5          -- Part of its mana regen it has then
DEATH_WEAK_START = 0.5          -- Part of its health and mana it comes back with
BASE_CRIT_CHANCE = 0.05        -- Part of hits that crit(spell hits, lightning jumps and every burn and poison tick roll)
CRIT_MULTIPLIER = 2             -- A crit deals this many times the damage
DEFENSE_SCALE = 50            -- Damage blocked is defense / (defense + this): 10 defense blocks about 17%, 50 blocks half
ITEM_STACK = 99                 -- Most items in one slot, items can set their own maxStack
ITEM_DROP_SIZE = 14             -- Pixels, the icon of an item lying in the world
ITEM_POP_SPEED = 3 * TILE_SIZE  -- How hard a drop jumps out of a broken block
ITEM_DROP_DAMPING = 0.5
ITEM_PICKUP_DELAY = 0.4         -- Seconds before a new drop can fly to the player, so it is seen popping out
ITEM_THROW_DELAY = 2            -- Seconds before a thrown item can be picked up again, so it doesnt come right back
ITEM_MAGNET_DISTANCE = 3 * TILE_SIZE    -- Drops this close fly to the player
ITEM_MAGNET_SPEED = 9 * TILE_SIZE
ITEM_PICKUP_DISTANCE = 0.75 * TILE_SIZE -- Drops this close go into the inventory
ITEM_MERGE_DISTANCE = 0.8 * TILE_SIZE   -- Drops of the same item this close become one
ITEM_MERGE_INTERVAL = 0.5       -- Seconds between merge checks
ITEM_LIFETIME = 300             -- Seconds a drop lies in the world before it disappears
ITEM_PICKUP_SHOW_TIME = 1.2     -- Seconds the "+3 Dirt" line shows over the player

-- Sleeping in a bed(see world_utils/sleep)
SLEEP_PART = 0.5                -- Part of the players who have to be in bed to skip the night, 1 for everyone
SLEEP_TIME = 3                  -- Seconds they lie in bed before it is morning, their screens go dark over them
SLEEP_WAKE = 0.27               -- Part of the day they wake up at, just after dawn
SLEEP_WAKE_FADE = 1.5           -- Seconds the screen takes to clear again
BED_LIE = 0.6                   -- How far down the bed's picture the middle of a sleeper is

-- Day and night(see world_utils/worldClock)
-- Weather(see world_utils/weather)
RAIN_CHANCE = 0.35              -- How often a day without a storm has rain
WEATHER_SPAN = {0.22, 0.38}     -- Part of the day rain or a storm lasts
DRIZZLE_SPAN = 1 / 3            -- Part of a day between a wet biome's own chances of rain(a biome's drizzle)
WEATHER_FADE = 20               -- Seconds it takes to come and go
RAIN_SHADE = 0.25               -- How much darker rain and storms make the day
STORM_SHADE = 0.5
STORM_FLASH = 0.55              -- How much a lightning strike lights the world up, 0 for no flashes
RAIN_FALL = 1100                -- Pixels a second
SNOW_FALL = 110
STORM_SKY = 40                  -- Tiles over a spot that have to be open for rain and lightning to reach it
DAY_LENGTH = 20 * 60            -- Seconds in a day for new worlds, saved with the world so changing it never changes old ones
DAY_START = 0.35                -- Part of the day a new world starts at, morning
-- Moments of the day and where they are(0 midnight, 0.5 noon), values blend between neighbors
-- A moment can repeat to hold a look for a while: night lasts from 0.82 around midnight to 0.18
TIME_KEYS = {
    {"night", 0}, {"night", 0.18}, {"dawn", 0.25}, {"day", 0.32}, {"day", 0.68}, {"dusk", 0.75}, {"night", 0.82},
}
-- Background colors a biome gives for the day are tinted by these at other moments, unless it gives its own per moment
SKY_TINT = {night = {0.12, 0.14, 0.3}, dawn = {1, 0.72, 0.7}, day = {1, 1, 1}, dusk = {1, 0.6, 0.45}}
HILL_TINT = {night = {0.2, 0.22, 0.38}, dawn = {0.85, 0.7, 0.7}, day = {1, 1, 1}, dusk = {0.85, 0.6, 0.5}}
-- Light of the sky over the world(blocks, creatures), spells are drawn after it so they glow at night
AMBIENT_LIGHT = {night = {0.32, 0.35, 0.55}, dawn = {0.85, 0.78, 0.78}, day = {1, 1, 1}, dusk = {0.92, 0.72, 0.62}}

-- Tile light(see world_utils/lighting): light spreads from tile to tile, keeping this much of itself each tile
LIGHT_AIR_DECAY = 0.86          -- Through air and walk-through blocks(a full light fades out in about 15 tiles)
LIGHT_SOLID_DECAY = 0.5         -- Through solid blocks, the first block of a wall is lit and the inside stays dark
LIGHT_PASSES = 2                -- Spreading sweeps each frame, more lets light turn more corners
MAP_SEEN_LIGHT = 0.2            -- Light a tile needs for the map to show it: a few blocks into the ground by day, fewer at night
MAP_LOOK_TIME = 0.25            -- Seconds between looks at the screen for the map
LIGHT_MARGIN = 16               -- Tiles past the screen edge the light is worked out for, so lights off screen reach in
LIGHT_SNAP = 8                  -- The light grid moves in steps of this many tiles(the map is read again when it moves)
WALL_START = 2                  -- Tiles under the surface where the cave walls start, the open air above them sees the sky
-- Light sources, colors at full strength
PLAYER_LIGHT = {0.3, 0.28, 0.26}    -- A dim glow around the player, darkness is never fully blind
TORCH_LIGHT = {1, 0.72, 0.42}
FORGE_LIGHT = {0.8, 0.42, 0.18}
ALTAR_LIGHT = {0.55, 0.38, 0.85}    -- A summoning altar, so a lair is never pitch dark
MANA_GLYPH_COLOR = {0.5, 0.52, 1}   -- The glyphs circling over mana stations(see magic/glyphAura)
ARCANITE_LIGHT = {0.22, 0.5, 0.65}  -- Glowing ore, it shows where the deep ore is
ARCANITE_DEEP_COLOR = {0.05, 0.45, 0.75}    -- The veins in an Arcanite Stone(see world_utils/arcaniteGlow)
ARCANITE_BRIGHT_COLOR = {0.65, 1, 1}
SPELL_LIGHT = 0.3               -- Strength of the glow of a spell in its color, faint so a bullet doesnt light a cave
AREA_LIGHT = 0.45               -- A burst lights more around it while it lasts
LASER_LIGHT = 0.25              -- Every tile along a beam
LIGHT_RUNE_GLOW = 0.8           -- Strength every Light rune adds to a spell light(above 1 it reaches further)

-- Mana blocks(the Block form, see forms/blockForm)
MANA_BLOCK_TIME = 60            -- Seconds a mana block lasts
DECELERATE_BLOCK_TIME = 60      -- Seconds every Decelerate rune adds
DECELERATE_BLOCK_MANA = 4       -- Mana every Decelerate rune adds to the block, until it is permanent(more add nothing)
MANA_BLOCK_PERMANENT = 180      -- Lasting longer than this it stays for good, a plain block that drops nothing
MANA_BLOCK_DIG_HP = 4           -- Every Dig rune multiplies its hp(1 hp breaks to any spell)
BLOCK_CAST_REACH = 0.5          -- Tiles in front of the hands a directly cast block goes, like where a bullet starts
MANA_BLOCK_CONTACT_SCALE = 0.1  -- Part of an enemy touch damage a mana block takes(a zombie takes 1 hp a swipe, like a spell)
MANA_BLOCK_UPKEEP = DECELERATE_BLOCK_MANA / DECELERATE_BLOCK_TIME   -- Mana a second a network pays to keep a timed block up,
                                                                    -- the price of the time a Decelerate rune buys
MANA_BLOCK_NETWORK_HIT = 1      -- Network mana a point of damage to a mana block costs instead of its hp

-- The mana effect(see world_utils/manaShader) and the mana network(see docs/game-design: Mana network)
MANA_DEEP_COLOR = {0.1, 0.16, 0.55}     -- The mana color from its depths to its brightest
MANA_BRIGHT_COLOR = {0.55, 0.9, 1}
MANA_BATTERY_CAPACITY = 10000   -- Mana a battery holds
MANA_BATTERY_HP = 30
MANA_CONTROLLER_CAPACITY = 1000 -- And a Mana Controller(see blocks/manaController)
MANA_CONTROLLER_SLOTS = 6       -- Automaton Cores it can hold, the first slot is open from the start
MANA_CONTROLLER_SLOT_LEVELS = 10    -- Another opens every this many levels of its owner
REMOTE_NODE_UPKEEP = 0.01       -- Mana a second a Remote Node takes for every tile to its controller(see blocks/remoteNode)
REMOTE_NODE_WAKE = 10           -- One that went off comes back when its controller's side holds this many seconds of it
MANA_NETWORK_REACH = 5          -- Tiles a battery reaches(from its edge)
MANA_BEAM_WIDTH = 6             -- Pixels across a network beam
MANA_BEAM_LINGER = 0.25         -- Seconds a beam stays after mana stopped moving through it
MANA_LINK_WIDTH = 4             -- Pixels across a beam between two network nodes
MANA_CONDUIT_LIGHT = {0.08, 0.16, 0.35}
CHUNK_ANCHOR_MANA = 0.5         -- Mana a second for every chunk an anchor keeps running around its own
CHUNK_ANCHOR_MAX_RADIUS = 2     -- Chunks out from its own an anchor can reach(2 is 5 x 5 chunks)
CHUNK_ANCHOR_HP = 25
-- How caves change with depth under the surface(see world_utils/caveNetwork), between the bands it blends:
-- density multiplies the chance of a hub, size the size of hubs
CAVE_BANDS = {
    {depth = 0, density = 0.7, size = 0.85},
    {depth = 200, density = 1.1, size = 1},
    {depth = 1200, density = 0.8, size = 1.3},
    {depth = 2500, density = 0.5, size = 1.7},
}
CAVE_ZONE_SIZE = 700            -- Tiles across a cave zone: areas of dense caves, of near solid rock, of big or small hubs
-- Ley line layers(see world_utils/leyLines): tiles a region is across(most have a nexus the lines run between), how
-- often a region has a nexus, how often nexuses join right or down and diagonally, the most a line bends off straight,
-- and the rows its nexuses stay between(nil for the whole world)
LEY_LAYERS = {
    {region = 200, nexusChance = 0.85, connectChance = 0.6, diagonalChance = 0.2, wander = 30},
    -- Denser around the surface, where bases are: from high in the sky(row -150) to 250 rows under the ground level
    {region = 110, nexusChance = 0.9, connectChance = 0.7, diagonalChance = 0.25, wander = 18, top = -150, bottom = 250},
}
LEY_LINES = {                   -- The kinds of ley line: tiles across, mana a second a network tapping it gets, how often
    {name = "thin", width = 1.5, rate = 2, chance = 0.6},
    {name = "medium", width = 2.5, rate = 5, chance = 0.3},
    {name = "wide", width = 4, rate = 10, chance = 0.1},
}
LEY_COLOR = {1, 0.75, 1}        -- Ley lines are the mana effect tinted toward violet, so they dont look like network beams
STATION_MANA = 1.5              -- Mana a second a powered processing station uses while it works(see items/processing)
STATION_POWERED_SPEED = 2       -- How much faster a powered station works
WOOD_FUEL = 10                  -- Seconds of work a piece of wood burns for in an unpowered station
SMELT_TIME = 5                  -- Seconds to smelt a bar in an unpowered forge
INFUSE_TIME = 20                -- Seconds the Infusion Table takes to soak a Hay Bale in mana(it only works powered)
INFUSE_MANA = 1000              -- Mana it takes from the network for one
STATION_CHEST_INTERVAL = 0.5    -- Seconds between a powered station taking from and putting into the chests next to it
SIM_FREE_COLOR = {0.35, 0.75, 1, 0.9}       -- Minimap and world outline of chunks running for free(an anchor or a machine in them)
SIM_ANCHOR_COLOR = {0.75, 0.5, 1, 0.9}      -- Chunks running around an anchor, paid with mana
-- How bright the stars in the sky are
STAR_ALPHA = {night = 1, dawn = 0.15, day = 0, dusk = 0.3}
STAR_COUNT = 160

-- Biomes(see world_utils/biomes and the biomes folder)
UNDERGROUND_DEPTH = 45  -- Tiles under the surface where the underground layers take over from the surface biome
UNDERGROUND_WOBBLE = 8  -- Tiles the underground border moves up and down, so it isnt a straight line
DEEP_DEPTH = 400        -- Tiles under the surface where the deep layer starts
BIOME_BLEND = 12        -- Tiles on each side of a biome border where the terrain height blends
BIOME_BLOCK_WOBBLE = 5  -- Tiles the block side of a biome border moves left and right from row to row
BIOME_BORDER_JITTER = 0.6   -- How much biome borders move, as a part of the biome width(below 1 keeps them in order)
-- Biome size choices when making a world, the world saves the width itself so changing these never changes old worlds
BIOME_SIZES = {
    {"Small", 90},
    {"Medium", 220},
    {"Large", 600},
}
DEFAULT_BIOME_SIZE = 2      -- Index in BIOME_SIZES

-- Rune knowledge(see magic/knowledge): unknown runes cant be drawn, discovered ones are drawn from memory,
-- templated ones have a trace guide and a quality floor
ALL_RUNES_TEMPLATED = TESTING   -- Every rune starts templated, for testing
DEFAULT_INK = "SlimeInk"        -- What spells written without ink count as(see items/inks)
TESTING_SPELLBOOK = TESTING     -- New characters start with a full book of spells to test with, off for the real start:
                                -- a Bullet with Dig and a Bullet with Damage(see Spellbooks.default)
STARTING_RUNES = {"Bullet", "Damage", "Dig"}    -- What a new character knows(templated) once that is off
STRONG_RUNE_LEVEL = 10          -- Lowest level of a mage tower that teaches the strong runes(a rune's towerLevel)
TEMPLATE_QUALITY = 0.7          -- A templated rune always counts as drawn at least this well

-- Crafting(see items/crafting and the recipes folder)
CRAFT_TIERS = {"Basic", "Copper", "Iron", "Gold", "Arcanite"}  -- Recipe tiers in the order the crafting list shows them

-- Trees and plants(see world_utils/flora)
STRUCTURE_SPAWN_CLEAR = 60      -- Tiles around where the world starts that never have a structure
STRUCTURE_XP = 20               -- XP for clearing a structure, times its level
-- Boss lairs(see structures/unicornLair): tiles per lair grid cell, the ley lines that count as strong(LEY_LINES rate) and
-- how far above and under the ground the crossing may be
LAIR_CELL = 1200
LAIR_LEY_RATE = 5
LAIR_ABOVE = 10
LAIR_BELOW = 5
GOLEM_LAIR_CELL = 500           -- Golem lairs are one per this many tiles along the deep layer(see structures/golemLair)
FORTRESS_CELL = 700             -- Phoenix fortresses are one per this many columns that have tundra(see structures/phoenixFortress)
LAIR_ICE_LIGHT = {0.7, 0.9, 1}
TOAD_HOLLOW_CELL = 700          -- Toad hollows are one per this many columns that have marsh(see structures/toadHollow)
-- Tiles from the start that never have one of them, a level is LEVEL_DISTANCE tiles: a new player doesnt start beside a
-- fight for later
CASTLE_AWAY = 600
FORTRESS_AWAY = 1000
TOAD_HOLLOW_AWAY = 1000
CASTLE_CELL = 900               -- Castles are one per this many columns that have plains(see structures/knightCastle)
GLOWCAP_LIGHT = {0.95, 1, 0.75}
-- The marsh(see biomes/marsh, blocks/bogBlock): how much speed and jump a creature in bog keeps, how much of it the bog hides
BOG_SPEED = 0.5
BOG_JUMP = 0.85
BOG_COVER = 0.75
FIREFLY_CHANCE = 0.12            -- How many reeds have fireflies over them at night
FIREFLY_LIGHT = {0.45, 0.5, 0.15}
NEST_CHANCE = 0.3               -- How many pines have a bird's nest
SLIME_LIGHT = {0.12, 0.3, 0.1}      -- Slime on the floor and ceiling of a pit, faint
SLIME_SHROOM_LIGHT = {0.35, 0.7, 0.3}
SLIME_GLOW = 0.4                 -- Strength of a slime's own glow in its color, enough to see it in the dark but not the cave
TOWER_WINDOW_LIGHT = {0.45, 0.52, 0.65}
TOWER_CRYSTAL_LIGHT = {0.6, 0.4, 0.9}
LAIR_MOON_LIGHT = {0.85, 0.75, 1}
CAMPFIRE_LIGHT = {0.95, 0.6, 0.3}
STRUCTURE_WALL_SHADE = 0.45     -- How dark the walls inside buildings are drawn(cave walls are WALL_SHADE)
START_WOOD = 40         -- A new world has a biome with wood this many columns to each side of its start(see world_utils/map)
TREE_CELL = 8           -- Columns per tree spot, each spot has at most one tree so canopies never touch
TREE_SPACE = 5          -- Columns between planted trees, so their canopies never touch either
ROOT_HP_SCALE = 2       -- A block with a tree or cactus growing on it takes this many times longer to break

PLAYER_CATEGORY = 2
BLOCKS_CATEGORY = 3
SPELLS_CATEGORY = 4
ENEMY_CATEGORY = 5
ITEM_CATEGORY = 6       -- Dropped items, they only collide with blocks
-- Farming(see blocks/cropBlock and items/farming)
CROP_STAGES = 4
CROP_QUICK = 2                  -- How many times faster every Grow rune makes a crop grow, on top of its own speed
CROP_QUICK_TIME = 60            -- Seconds a crop stays quickened
CROP_SEED_CHANCE = 0.5          -- Of a second seed from a crop picked by hand
HARVEST_SEED_CHANCE = 0.25      -- Of a seed from one picked by Harvest, which plants it again
HARVEST_MORE = 0.4              -- Chance of one more from every Harvest rune past the first
GROW_COLOR = {0.55, 0.95, 0.4}
MEAL_FULL = 30                  -- Seconds after eating before the next meal
MEAL_HEAL_TIME = 10             -- Seconds a meal's healing takes
-- Alchemy(see items/potions, blocks/cauldron)
POTION_REST = 45                -- Seconds after a potion before the next one, whichever it is
POTION_OVER = 20                -- Seconds a lasting healing or mana potion takes
POTION_SLOW = 1.5               -- How much more those give for being slow
BREW_RUNE_POWER = 1.25          -- Every Damage or Decelerate rune in a brew multiplies its power or time, so they add up faster and faster
BREW_SLOT_LEVELS = 10           -- One rune of a spell counts on a brew, one more every this many levels of its caster
BREW_BOTTLES = 2                -- Of one brew, every Size rune adds one
BREW_MAX_BOTTLES = 5
CAULDRON_REST = 1               -- Seconds between two brews
NIGHT_SIGHT_COLOR = {0.75, 0.95, 0.85}
NIGHT_SIGHT_LIGHT = 0.65        -- How bright the plain potion's is at its drinker
NIGHT_SIGHT_DECAY = 0.97        -- What is left of it after every tile of air
AUTOMATON_CATEGORY = 7  -- Bound automatons, they only collide with blocks too

-- Lifts(see blocks/liftBlock)
LIFT_HEIGHT = 12                -- Tiles over a lift its column goes
LIFT_SPEED = 6 * TILE_SIZE
LIFT_COLOR = {0.45, 0.85, 1}

-- Bound automatons(see entities/automaton and entities/automatonCore)
AUTOMATON_HP = 100
AUTOMATON_BUILD = {intelligence = 3, constitution = 3, concentration = 2}  -- Where its level's stat points go
AUTOMATON_LEVEL_SHARE = 0.5     -- Its level is this part of its owner's
AUTOMATON_SPELLS = 1            -- Spells it can be taught: what it does is a choice, one automaton cant guard and farm and more
AUTOMATON_HEAL = 3              -- Health a second it gets back after AUTOMATON_HEAL_WAIT seconds without a hit
AUTOMATON_HEAL_WAIT = 5
AUTOMATON_MANA_REGEN = 3        -- Mana a second it gets on its own
AUTOMATON_MANA_FILL = 8         -- Mana a second its owner's network gives it, when a node is in reach of its core's spot
AUTOMATON_UPKEEP = 1            -- Mana a second its owner's network pays to keep it, the owner's first automaton is free
AUTOMATON_WAKE = 10             -- Seconds of upkeep a network needs before an automaton called back for mana returns
AUTOMATON_REFORM = 20           -- Seconds after it falls before its core makes it again
AUTOMATON_LOOK = 0.25           -- Seconds between looks for enemies
AUTOMATON_KEEP = 5              -- Tiles a guard likes to keep from an enemy
AUTOMATON_HURRY = 1.9           -- How much faster it walks away from an enemy than on its rounds
AUTOMATON_CAST_REST = 0.25      -- Seconds a guard waits between casts(enemies wait ENEMY_CAST_REST)
AUTOMATON_BEAM_PUSH = 0.2       -- Least knockback of a guard's held laser, it stands still and has to keep them off
AUTOMATON_TEND_REACH = 6        -- Furthest it casts Grow and Harvest from, in tiles
AUTOMATON_TEND_TRIES = 3        -- Casts at one crop that do nothing before it leaves it alone for a while
AUTOMATON_FIGHT_BACK = 4        -- Seconds after a hit it fights whatever its first job is
AUTOMATON_BATCH = 10            -- Most times it makes something before it brings it away
AUTOMATON_CRAFT_TIME = 1.5      -- Seconds it takes to make something once
AUTOMATON_REACH = 2.2           -- Tiles from the middle of its body it reaches a chest or station
AUTOMATON_SPEED = 3.5 * TILE_SIZE
AUTOMATON_JUMP = 4.4            -- The highest jump in tiles, about the player's
AUTOMATON_DROP = 12             -- The deepest fall it takes on purpose
AUTOMATON_SKIN = "automaton"       -- A figure of carved stone
AUTOMATON_COLOR = {0.45, 0.85, 1}
AUTOMATON_WALK_CYCLE = 0.8
AUTOMATON_RADIUS = 14           -- Tiles from its core's spot it goes at first, set in the controller's screen up to the core's range(see items/automatonCores)
AUTOMATON_MIN_RADIUS = 4
AUTOMATON_REST = {0.6, 2.5}     -- Seconds it waits somewhere before it goes on
AUTOMATON_LOST_TIME = 3         -- Seconds without a way home before its core calls it back
AUTOMATON_POINTS = 8            -- Places it can be told to walk between(see AutomatonCore:mark)
AUTOMATON_LEARN_DELAY = 0.4     -- Seconds after the last change to its area before it is looked over again
AUTOMATON_SURVEY_NODES = 4      -- Places it looks over each step
-- Its body for the route search, in tiles(see world_utils/pathfinder)
AUTOMATON_BODY = {width = PLAYER_WIDTH / TILE_SIZE, height = PLAYER_HEIGHT / TILE_SIZE, speed = AUTOMATON_SPEED / TILE_SIZE,
    gravity = GRAVITY / TILE_SIZE, rise = AUTOMATON_JUMP, drop = AUTOMATON_DROP, liftSpeed = LIFT_SPEED / TILE_SIZE, liftHeight = LIFT_HEIGHT}

IN_WORLD_STATE = "IN_WORLD"
PICK_WORKD_STATE = "PICK_WORLD"
MENU_STATE = "MENU"
MULTIPLAYER_STATE = "MULTIPLAYER"
