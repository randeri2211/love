local Structures = require "world_utils.structures"

-- The Marsh Toad's hollow(see docs/game-design: Bosses): an unbreakable hall of packed mud and roots sunk under the marsh,
-- with two pools of bog in its floor, a lily pad to stand on in the middle of each. A shaft with ledges leads down to it
-- from the ground above, on the right. A Bug Trap calls the toad, and says where the nearest hollow is(see
-- items/materials). Its glyph wall teaches Poison once the toad is beaten
registerStructure("ToadHollow", {
    title = "toad hollow",
    where = "surface",
    cell = TOAD_HOLLOW_CELL,
    chance = 1,                 -- Every cell with marsh in it has one(see find)
    priority = 2.4,             -- After the other lairs, before mage towers and camps
    version = 5,                -- Worlds from before it dont get them
    away = TOAD_HOLLOW_AWAY,
    ground = 4,                 -- The top of the shaft, the hall is under it
    find = function(def, cell, seed, settings)
        return Structures.flattest(def, cell, seed, settings, "Marsh", {0, #def.blueprint[1] - 1})
    end,
    -- M packed mud, r mud with roots in it, g a glowcap that lights the hall, b bog, P a lily pad, m a ledge to climb by,
    -- G the glyph wall, A the summoning altar, D the way in(sealed during the fight), . air outside(cut through any
    -- hill), , air inside with the mud wall behind it. The ground over the roof stays what it was
    blueprint = {
        "                                        ...... ",
        "                                        ...... ",
        "                                        ...... ",
        "                                       M,,,,,,M",
        "                                       Mmm,,,,M",
        "MMrMMMMrMMMMMrMMMMMMMMrMMMMMMrMMMMMrMMMM,,,,,,M",
        "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,M",
        "r,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,mmM",
        "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,r",
        "M,,,,,g,,,,,,,,,,,,,,,,,,,,,,,,,,,g,,,,M,,,,,,M",
        "M,,,,,,,,,,,,,,,,,,g,,,,,,,,,,,,,,,,,,,Mmm,,,,M",
        "r,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,r,,g,,,M",
        "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,M",
        "M,,g,,,,,,,,,,g,,,,,,,,,,g,,,,,,,,,,g,,D,,,,mmM",
        "G,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D,,,,,,M",
        "M,,,,,,,,,,,,,,,,,,A,,,,,,,,,,,,,,,,,,,D,,,,,,M",
        "MMMMMbbbPbbbMMMMMMMMMMMMMMMbbbPbbbMMMMMMMMMMMMM",
        "MMrMMMMMMMMMMMrMMMMMMMMMrMMMMMMMMMMMrMMMMMMMMMM",
    },
    -- The shapes new worlds have(see layouts in world_utils/structures)
    layouts = {
        -- A round roof of roots, further down
        {ground = 4, blueprint = {
            "                                        ...... ",
            "                                        ...... ",
            "                                        ...... ",
            "                                       M,,,,,,M",
            "                                       Mmm,,,,M",
            "                                       M,,,,,,M",
            "           MMMMrMMMMrMMMMMMM           M,,,,,,M",
            "       MMMrM,,,,MM,,,,,,,M,MMMM        M,,,,mmM",
            "     MMM,M,,,,,,M,,,,,,,,r,,,,rMMM     M,,,,,,M",
            "   MMr,,,,,,,,,,g,,,,,,,,g,,,,,,,MMM   M,,,,,,M",
            "   M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M   Mmm,,,,M",
            "MMrM,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,rMMMM,,,,,,M",
            "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,M",
            "r,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,mmM",
            "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,r",
            "M,,,,,g,,,,,,,,,,,,,,,,,,,,,,,,,,,g,,,,M,,,,,,M",
            "M,,,,,,,,,,,,,,,,,,g,,,,,,,,,,,,,,,,,,,Mmm,,,,M",
            "r,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,r,,g,,,M",
            "M,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,M,,,,,,M",
            "M,,g,,,,,,,,,,g,,,,,,,,,,g,,,,,,,,,,g,,D,,,,mmM",
            "G,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,D,,,,,,M",
            "M,,,,,,,,,,,,,,,,,,A,,,,,,,,,,,,,,,,,,,D,,,,,,M",
            "MMMMMbbbPbbbMMMMMMMMMMMMMMMbbbPbbbMMMMMMMMMMMMM",
            "MMrMMMMMMMMMMMrMMMMMMMMMrMMMMMMMMMMMrMMMMMMMMMM",
        }},
    },
    legend = {
        ["."] = false,
        [","] = false,
        ["M"] = "LairMud",
        ["m"] = "LairMud",
        ["r"] = "LairMudRoots",
        ["g"] = "LairGlowcap",
        ["b"] = "Bog",
        ["P"] = "LairLilyPad",
        ["G"] = {glyph = true},
        ["A"] = {altar = true},
        ["D"] = {door = true},
    },
    backWall = {[","] = true, ["A"] = true, ["g"] = true, ["m"] = true},
    backWallTile = "lairMud",
    guards = {},
    glyph = "Poison",
    boss = "MarshToad",
    summon = "BugTrap",
})
