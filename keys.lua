LOAD_KEY = "l"
SAVE_KEY = "k"
LEFT_KEY = "a"
RIGHT_KEY = "d"
JUMP_KEY = "space"
AIM_UP_KEY = "w"            -- With LEFT_KEY and RIGHT_KEY, aims the spells set to aim with the movement keys
AIM_DOWN_KEY = "s"
INTERACT_KEY = "e"
PAUSE_KEY = "p"
EXIT_KEY = "escape"
CAST_BUTTON = 1             -- Mouse button held to cast the selected spell
PLACE_BUTTON = 2           -- Mouse button held to place the block in the selected hotbar slot
MINIMAP_KEY = "m"
SPELL_EDITOR_KEY = "c"
CHARACTER_KEY = "tab"      -- The bag
STATS_KEY = "v"            -- The bag with the character: gear and stats
CRAFTING_KEY = "r"         -- The bag with crafting
GRIMOIRE_KEY = "b"         -- The grimoire, every rune you know
ITEM_LIST_KEY = "i"        -- Every item in the game with a filter, clicking one gives it(a development tool)
CONTROLS_KEY = "f1"        -- The controls screen(see ui/controls)
CHAT_KEY = "return"         -- In a shared world: a line to type to the others(see ui/chat)
PLAYER_LIST_KEY = "o"      -- Held in a shared world: who is playing(see main.lua: drawNetStatus)
SPAWN_ZOMBIE_KEY = "z"     -- Testing: spawns a zombie at the mouse
-- The development keys above are off in a build for testers(see RELEASE in constants)
if RELEASE then
    ITEM_LIST_KEY = nil
    SPAWN_ZOMBIE_KEY = nil
end
