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


function registerAll()
    registerFolder("blocks")
    registerFolder("entities")
    registerFolder("runes")
    registerFolder("biomes")
    registerFolder("structures")
    registerFolder("items")     -- After blocks, every block becomes an item(see items/blockItems)
    placeInBiomes()             -- After everything, ores and enemies say which biomes have them
end


function placeInBiomes()
    -- Adds to every biome the ores that generate in it and the enemies that spawn in it, each written on the ore or
    -- the enemy(rawget, so a subclass doesnt take its parent's): block.generates = {{biome, order, minDepth, threshold}}
    -- and entity.spawns = {{biome, where, weight, group, time}}(see world_utils/generator and world_utils/spawner)
    -- A biome can still list its own(biome.ores, biome.spawns), these go with them
    -- An ore's order is its place in the biome's list: where two ores would both be, the first wins, and it seeds the
    -- ore's noise, so changing it moves that ore in the parts of saved worlds not visited yet. Without one it goes last
    for name, block in pairs(BLOCK_REGISTRY) do
        for i, entry in ipairs(type(block) == "table" and rawget(block, "generates") or {}) do
            local biome = assert(BIOME_REGISTRY[entry.biome], name .. " generates in an unknown biome " .. tostring(entry.biome))
            biome.ores = biome.ores or {}
            table.insert(biome.ores, {block = name, order = entry.order, minDepth = entry.minDepth, threshold = entry.threshold})
        end
    end
    for name, entity in pairs(ENTITY_REGISTRY) do
        for i, entry in ipairs(type(entity) == "table" and rawget(entity, "spawns") or {}) do
            local biome = assert(BIOME_REGISTRY[entry.biome], name .. " spawns in an unknown biome " .. tostring(entry.biome))
            biome.spawns = biome.spawns or {}
            table.insert(biome.spawns, {entity = name, where = entry.where, weight = entry.weight, group = entry.group,
                time = entry.time})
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
    item.name = itemName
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


function registerStructure(name, def)
    -- def is a structure type(see world_utils/structures), its guard count comes from its blueprint
    def.name = name
    def.title = def.title or name
    def.priority = def.priority or 0
    def.guardCount = 0
    for i, row in ipairs(def.blueprint) do
        for c = 1, #row do
            local entry = def.legend[row:sub(c, c)]
            if type(entry) == "table" and entry.guard then
                def.guardCount = def.guardCount + 1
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

