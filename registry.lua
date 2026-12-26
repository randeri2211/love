BLOCK_REGISTRY = {}
ENTITY_REGISTRY = {}
RUNE_REGISTRY = {}
BIOME_REGISTRY = {}
ITEM_REGISTRY = {}
-- Recipes are written on the item(or block) they make(item.recipes, see addRecipes), these two lists are the index
-- the stations read: a station only looks up its own name, so a new item or a mod's shows up in it by itself
RECIPE_REGISTRY = {}    -- A list, what is made from a station's list(see items/crafting)
PROCESS_REGISTRY = {}   -- A list, what processing stations turn into what over time(see items/processing)
STRUCTURE_REGISTRY = {} -- A list, structures placed by world generation(see world_utils/structures)
ARMOR_SET_REGISTRY = {} -- Armor sets by name, their pieces and bonuses(see registerArmorSet and items/sets)
AUTOMATON_JOB_REGISTRY = {}     -- What bound automatons can do, by kind(see registerAutomatonJob)
AUTOMATON_JOB_LIST = {}         -- The same in the order a new core has them in
AUTOMATON_SEEKS = {}            -- What they look for in the area for those jobs, by name(see Orders.places)

-- Mods(see docs/modding.md): every folder in mods/, laid out like the game(blocks, entities, runes, biomes, structures,
-- items, and art for their pictures). love reads mods/ next to the game and in its save folder(%APPDATA%/Magiam fac/mods
-- for a build), a mod's files register like the game's own, each folder after the game's of the same kind
MOD_FOLDER = "mods"
MODS = {}               -- The mods found, {name, path}, in the order they load(by name)
MOD_ERRORS = {}         -- What went wrong loading the mods, {mod, file, message}: the game goes on without that file
-- The folders content registers from, in order: blocks first(every block becomes an item), what works with items last
local CONTENT_FOLDERS = {"blocks", "entities", "runes", "biomes", "structures", "items", "jobs"}


function findMods()
    -- Every folder in mods/, by name so they always load in the same order
    MODS = {}
    for _, name in ipairs(love.filesystem.getDirectoryItems(MOD_FOLDER)) do
        local path = MOD_FOLDER .. "/" .. name .. "/"
        if love.filesystem.getInfo(path, "directory") ~= nil then
            table.insert(MODS, {name = name, path = path})
        end
    end
    table.sort(MODS, function(a, b) return a.name < b.name end)
    return MODS
end
findMods()      -- Now, the art(assets/assetLoader) looks in the mods too


function modError(mod, file, message)
    -- Keeps what went wrong for the menu to show(see UIHandler) and the console
    table.insert(MOD_ERRORS, {mod = mod, file = file, message = tostring(message)})
    print(string.format("Mod %s: %s: %s", mod, file, tostring(message)))
end


local function loadModFolder(mod, folder)
    -- A mod's files of one kind, by name. A file that fails is left out and reported, the rest still load
    -- They run as plain files(not require), so a mod's folder name can be anything
    local dir = mod.path .. folder
    local files = love.filesystem.getDirectoryItems(dir)
    table.sort(files)
    for _, file in ipairs(files) do
        if file:match("%.lua$") then
            local path = dir .. "/" .. file
            local ok, err = pcall(function()
                love.filesystem.load(path)()
            end)
            if not ok then
                modError(mod.name, path, err)
            end
        end
    end
end


function registerAll()
    -- The game's content then every mod's, kind by kind: a mod's items come after the game's blocks became items
    -- (see items/blockItems), so a mod block gets its item too
    for i, folder in ipairs(CONTENT_FOLDERS) do
        registerFolder(folder)
        for j, mod in ipairs(MODS) do
            loadModFolder(mod, folder)
        end
    end
    placeInBiomes()             -- After everything, ores and enemies say which biomes have them
    writeModErrors()
end


MOD_ERRORS_FILE = "mod_errors.txt"

function writeModErrors()
    -- What went wrong with the mods, in the save folder for a build without a console(the menu says it is there),
    -- an old file is removed when every mod loaded
    if #MOD_ERRORS == 0 then
        love.filesystem.remove(MOD_ERRORS_FILE)
        return
    end
    local lines = {}
    for i, problem in ipairs(MOD_ERRORS) do
        table.insert(lines, string.format("%s: %s\n    %s", problem.mod, problem.file, problem.message))
    end
    love.filesystem.write(MOD_ERRORS_FILE, table.concat(lines, "\n\n") .. "\n")
end


function placeInBiomes()
    -- Adds to every biome the ores that generate in it and the enemies that spawn in it, each written on the ore or
    -- the enemy(rawget, so a subclass doesnt take its parent's): block.generates = {{biome, order, minDepth, threshold}}
    -- and entity.spawns = {{biome, where, weight, group, time}}(see world_utils/generator and world_utils/spawner)
    -- A biome can still list its own(biome.ores, biome.spawns), these go with them
    -- An ore's order is its place in the biome's list: where two ores would both be, the first wins. Its noise is seeded
    -- by its name(see world_utils/generator), so the order never moves it. Without one it goes last
    for name, block in pairs(BLOCK_REGISTRY) do
        for i, entry in ipairs(type(block) == "table" and rawget(block, "generates") or {}) do
            local biome = BIOME_REGISTRY[entry.biome]
            if biome == nil then        -- A typo, or a biome from a mod that isnt there: reported, the rest goes on
                modError("?", name, "generates in an unknown biome " .. tostring(entry.biome))
            elseif type(entry.threshold) ~= "number" then
                modError("?", name, "generates in " .. entry.biome .. " without a threshold(how rare it is, 0 to 1)")
            else
                biome.ores = biome.ores or {}
                table.insert(biome.ores, {block = name, order = entry.order, minDepth = entry.minDepth or 0,
                    threshold = entry.threshold})
            end
        end
    end
    for name, entity in pairs(ENTITY_REGISTRY) do
        for i, entry in ipairs(type(entity) == "table" and rawget(entity, "spawns") or {}) do
            local biome = BIOME_REGISTRY[entry.biome]
            if biome == nil then
                modError("?", name, "spawns in an unknown biome " .. tostring(entry.biome))
            elseif entry.where ~= "surface" and entry.where ~= "cave" then
                modError("?", name, "spawns in " .. entry.biome .. " without where = \"surface\" or \"cave\"")
            elseif type(entry.weight) ~= "number" then
                modError("?", name, "spawns in " .. entry.biome .. " without a weight(how often, against the others)")
            else
                biome.spawns = biome.spawns or {}
                table.insert(biome.spawns, {entity = name, where = entry.where, weight = entry.weight, group = entry.group,
                    time = entry.time})
            end
        end
    end
    -- The same lists whatever order the files load in
    for name, biome in pairs(BIOME_REGISTRY) do
        table.sort(biome.ores or {}, function(a, b)
            local oa, ob = a.order or math.huge, b.order or math.huge
            return oa < ob or (oa == ob and a.block < b.block)
        end)
        table.sort(biome.spawns or {}, function(a, b)
            return a.entity < b.entity or (a.entity == b.entity and a.where < b.where)
        end)
    end
end


function registerBlock(blockName, block)
    if BLOCK_REGISTRY == nil then
        BLOCK_REGISTRY = {}
    end
    BLOCK_REGISTRY[blockName] = block
end


function registerEntity(entityName, entity)
    if ENTITY_REGISTRY == nil then
        ENTITY_REGISTRY = {}
    end
    ENTITY_REGISTRY[entityName] = entity
end


function registerRune(runeName, rune)
    if RUNE_REGISTRY == nil then
        RUNE_REGISTRY = {}
    end
    RUNE_REGISTRY[runeName] = rune
end


local function removeRecipes(itemName)
    -- Takes out the recipes and processes that make an item, for an item registered again(a mod replacing it)
    for i = #RECIPE_REGISTRY, 1, -1 do
        if RECIPE_REGISTRY[i].output == itemName then
            table.remove(RECIPE_REGISTRY, i)
        end
    end
    for i, recipe in ipairs(RECIPE_REGISTRY) do
        recipe.id = i
    end
    for i = #PROCESS_REGISTRY, 1, -1 do
        if PROCESS_REGISTRY[i].output.item == itemName then
            table.remove(PROCESS_REGISTRY, i)
        end
    end
end


local function addRecipes(itemName, recipes)
    -- Puts the recipes written on an item in the index the stations read. A recipe is
    -- {station(nil for by hand), tier, category, inputs = {{item = name or group = name, count}...}, count(made, 1)}
    -- A recipe with a time is done inside its station over time instead(a process, see items/processing): one input
    -- item, needsMana for only on a mana network, mana for its own mana instead of the station's
    for i, recipe in ipairs(recipes or {}) do
        if recipe.time ~= nil then
            local input = recipe.inputs[1]
            assert(#recipe.inputs == 1 and input.item ~= nil, itemName .. ": a recipe with a time takes one input item")
            registerProcess({station = recipe.station, input = {item = input.item, count = input.count},
                output = {item = itemName, count = recipe.count}, time = recipe.time, needsMana = recipe.needsMana,
                mana = recipe.mana})
        else
            registerRecipe({output = itemName, count = recipe.count, inputs = recipe.inputs, station = recipe.station,
                tier = recipe.tier, category = recipe.category})
        end
    end
end


function registerItem(itemName, item)
    -- item.recipes are the ways to make it(see addRecipes), blocks pass theirs on through their item(items/blockItems)
    -- Registering a name again replaces the item and its recipes(a mod changing a game item)
    -- Gear is one piece a slot: a worn piece, a tool or an off hand item stacks to 1 unless it says otherwise
    item.name = itemName
    if ITEM_REGISTRY[itemName] ~= nil then
        removeRecipes(itemName)
    end
    if item.maxStack == nil and (item.tool ~= nil or item.offHand ~= nil or item.trinket or item.armor ~= nil) then
        item.maxStack = 1
    end
    ITEM_REGISTRY[itemName] = item
    addRecipes(itemName, item.recipes)
end


function registerRecipe(recipe)
    -- One entry of the recipe index(see addRecipes), items register theirs with item.recipes
    recipe.count = recipe.count or 1
    recipe.id = #RECIPE_REGISTRY + 1
    table.insert(RECIPE_REGISTRY, recipe)
end


function registerArmorSet(setName, set)
    -- set = {title, tint, pieces = {head = {defense, stats, resist, recipes}...}, tiers = {[2] = effect, [4] = effect}}
    -- Registers an item for every piece given(setName .. the slot's word, see ARMOR_SLOTS) and the set's bonuses,
    -- a tier is an effect turned on with that many pieces worn(see items/sets for what an effect holds)
    -- The body draws the pieces from assets/art*/armor/<setName lowercased>.png(see animations/humanoid)
    set.name = setName
    set.title = set.title or setName
    set.tiers = set.tiers or {}
    ARMOR_SET_REGISTRY[setName] = set
    for i, slot in ipairs(ARMOR_SLOTS) do
        local piece = set.pieces[slot.name]
        if piece ~= nil then
            registerItem(setName .. slot.word, {
                displayName = set.title .. " " .. slot.word,
                maxStack = 1,
                icon = slot.icon,
                tint = set.tint,
                armor = {slot = slot.name, defense = piece.defense, stats = piece.stats, resist = piece.resist, set = setName},
                recipes = piece.recipes,
            })
        end
    end
end


function registerProcess(process)
    -- One entry of the process index(see addRecipes), items register theirs as recipes with a time
    -- process = {station, input = {item, count}, output = {item, count}, time(seconds), needsMana(only on a mana network)}
    -- Done inside the station over time instead of from the crafting list(see items/processing)
    process.output.count = process.output.count or 1
    table.insert(PROCESS_REGISTRY, process)
end


function registerAutomatonJob(kind, job)
    -- Something a bound automaton can do(see entities/automatonWork and docs/modding), the game's are in jobs/. Only title and order are needed:
    -- title, order = its name on the controller's screen, and where it comes in a new core's list
    -- uses(spell) = whether a spell is for this job, one like that unlocks it. can(core) instead for anything else,
    -- without either every automaton can. unlock = which runes do, in words
    -- find(automaton, places) = what there is to do now: {stage, ...}, or nil. Then what the screen says and "good", "wait" or "bad"
    -- stages = {name = function(automaton, job, dt)} returns whether it goes on, says = {stage = what the screen says meanwhile}
    -- seeks = {name = function(block)} blocks in the area it needs, they are in places[name]
    -- gathers(item) = whether an item comes from this work, its owner then picks the chest it goes to
    -- orders = true for one that makes what it is told to(see entities/automatonOrders): plan(...), and makes() = the list
    -- of what can be ordered from it, result(make, spells, level), underway(make, station)
    -- status(core) = what the screen says of a job without find
    -- chosen = true for one that is off until its owner turns it on, a new core has the others on
    job.kind = kind
    job.order = job.order or 100
    if AUTOMATON_JOB_REGISTRY[kind] ~= nil then     -- A mod changes one of the game's
        for i = #AUTOMATON_JOB_LIST, 1, -1 do
            if AUTOMATON_JOB_LIST[i].kind == kind then
                table.remove(AUTOMATON_JOB_LIST, i)
            end
        end
    end
    AUTOMATON_JOB_REGISTRY[kind] = job
    table.insert(AUTOMATON_JOB_LIST, job)
    table.sort(AUTOMATON_JOB_LIST, function(a, b)
        return a.order < b.order or (a.order == b.order and a.kind < b.kind)
    end)
    for name, wanted in pairs(job.seeks or {}) do
        AUTOMATON_SEEKS[name] = wanted
    end
end


function registerStructure(name, def)
    -- def is a structure type(see world_utils/structures), its guard count comes from its blueprint
    def.name = name
    def.title = def.title or name
    def.priority = def.priority or 0
    def.blueprint = def.blueprint or def.layouts[1].blueprint     -- Its first shape, when it has several
    def.ground = def.ground or (def.layouts and def.layouts[1].ground)
    -- Its layouts, and all of them the other way around when it has mirror
    local layouts = {}
    for i, layout in ipairs(def.layouts or {}) do
        table.insert(layouts, layout)
        if def.mirror ~= nil then
            local rows = {}
            for r, row in ipairs(layout.blueprint) do
                rows[r] = row:reverse():gsub(".", def.mirror)
            end
            table.insert(layouts, {blueprint = rows, ground = layout.ground, maxSlope = layout.maxSlope})
        end
    end
    def.layouts = #layouts > 0 and layouts or nil
    def.widest = #def.blueprint[1]
    for i, layout in ipairs({def, unpack(layouts)}) do
        layout.guardCount = 0
        def.widest = math.max(def.widest, #layout.blueprint[1])
        for r, row in ipairs(layout.blueprint) do
            for c = 1, #row do
                local entry = def.legend[row:sub(c, c)]
                if type(entry) == "table" and entry.guard then
                    layout.guardCount = layout.guardCount + 1
                end
            end
        end
    end
    table.insert(STRUCTURE_REGISTRY, def)
end


function registerBiome(biomeName, biome)
    biome.name = biomeName
    BIOME_REGISTRY[biomeName] = biome
end


function registerFolder(folder)
    -- Get all files in the specified folder
    for _, file in ipairs(love.filesystem.getDirectoryItems(folder)) do
        if file:match("%.lua$") then -- Check for .lua files
            local className = file:sub(1, -5) -- Remove the ".lua" extension
            local classPath = folder .. "." .. className -- Build the module path
            require(classPath) -- Load the module
        end
    end
end

