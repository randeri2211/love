-- What runes a character knows(see docs/game-design): every rune is unknown, discovered or templated
-- Unknown runes cant be drawn at all, discovered ones are drawn from memory(a glyph wall shows the shape),
-- templated ones get the trace guide in the spell editor and never count as drawn worse than TEMPLATE_QUALITY
-- A rune is templated once it is discovered and has its tracing guide. Bosses give the guides(guides on their class, see
-- entities/boss), one won before its rune is found waits for it, so a guide never teaches a rune by itself
-- The knowledge is plain data on the player({runes = {name = state}, found = {name = where}, read = {tower id = the rune
-- its wall taught}, guides = {name = true},
-- reactions = {name = true}(element reactions it has seen, see magic/reactions), goals = {name = true}(first steps it has
-- done, see ui/goals), forgot}), saved with it
local Knowledge = {}

Knowledge.UNKNOWN = "unknown"
Knowledge.DISCOVERED = "discovered"
Knowledge.TEMPLATED = "templated"


function Knowledge.new()
    return {runes = {}, found = {}, read = {}, guides = {}, reactions = {}, goals = {}, forgot = false}
end


function Knowledge.fromData(data)
    -- Saved knowledge, runes that dont exist anymore are left out
    local knowledge = Knowledge.new()
    if type(data) ~= "table" then
        return knowledge
    end
    for name, state in pairs(type(data.runes) == "table" and data.runes or {}) do
        if RUNE_REGISTRY[name] ~= nil and (state == Knowledge.DISCOVERED or state == Knowledge.TEMPLATED) then
            knowledge.runes[name] = state
        end
    end
    for name, where in pairs(type(data.found) == "table" and data.found or {}) do
        if RUNE_REGISTRY[name] ~= nil and type(where) == "string" then
            knowledge.found[name] = where
        end
    end
    for id, name in pairs(type(data.read) == "table" and data.read or {}) do
        if type(id) == "string" and RUNE_REGISTRY[name] ~= nil then
            knowledge.read[id] = name
        end
    end
    for name, has in pairs(type(data.guides) == "table" and data.guides or {}) do
        if RUNE_REGISTRY[name] ~= nil and has == true then
            knowledge.guides[name] = true
        end
    end
    for name, seen in pairs(type(data.reactions) == "table" and data.reactions or {}) do
        if type(name) == "string" and seen == true then
            knowledge.reactions[name] = true
        end
    end
    for name, done in pairs(type(data.goals) == "table" and data.goals or {}) do
        if type(name) == "string" and done == true then
            knowledge.goals[name] = true
        end
    end
    knowledge.forgot = data.forgot == true
    return knowledge
end


local function starting(name)
    for i, start in ipairs(STARTING_RUNES) do
        if start == name then
            return true
        end
    end
    return false
end


function Knowledge.state(knowledge, name)
    -- unknown, discovered or templated
    -- While ALL_RUNES_TEMPLATED is on every rune is templated, unless this character forgot them(the debug key)
    if ALL_RUNES_TEMPLATED and not (knowledge and knowledge.forgot) then
        return Knowledge.TEMPLATED
    end
    local state = knowledge and knowledge.runes[name]
    if state ~= nil then
        return knowledge.guides[name] and Knowledge.TEMPLATED or state
    end
    return starting(name) and Knowledge.TEMPLATED or Knowledge.UNKNOWN
end


function Knowledge.knows(knowledge, name)
    -- True when the rune can be drawn(discovered or templated)
    return Knowledge.state(knowledge, name) ~= Knowledge.UNKNOWN
end


function Knowledge.isTemplated(knowledge, name)
    return Knowledge.state(knowledge, name) == Knowledge.TEMPLATED
end


function Knowledge.where(knowledge, name)
    -- Where the rune was learned, for the grimoire
    if knowledge and knowledge.found[name] then
        return knowledge.found[name]
    end
    if Knowledge.knows(knowledge, name) then
        return "Known from the start"
    end
    return nil
end


function Knowledge.discover(knowledge, name, where)
    -- Learns the shape of a rune(a glyph wall), true when it was new
    if Knowledge.knows(knowledge, name) then
        return false
    end
    knowledge.runes[name] = Knowledge.DISCOVERED
    knowledge.found[name] = where
    return true
end


function Knowledge.unlockGuide(knowledge, name)
    -- Gives the tracing guide of a rune(a boss, see Boss:giveGuides), true when it was new
    -- It works once the rune is known
    if RUNE_REGISTRY[name] == nil or knowledge.guides[name] or starting(name) then
        return false
    end
    knowledge.guides[name] = true
    return true
end


function Knowledge.guideCount(knowledge)
    local count = 0
    for name in pairs(knowledge.guides) do
        count = count + 1
    end
    return count
end


function Knowledge.guideText(count)
    return count == 1 and "1 tracing guide" or count .. " tracing guides"
end


function Knowledge.guideFrom(name)
    -- The names of the bosses that give a rune's tracing guide, for the grimoire, nil when none does
    local bosses = {}
    for key, class in pairs(ENTITY_REGISTRY) do
        for i, guide in ipairs(class.guides or {}) do
            if guide == name then
                table.insert(bosses, class.displayName or key)
            end
        end
    end
    table.sort(bosses)
    return #bosses > 0 and table.concat(bosses, " or ") or nil
end


function Knowledge.forget(knowledge)
    -- Back to only the starting runes, for testing glyph walls while ALL_RUNES_TEMPLATED is on
    knowledge.runes, knowledge.found, knowledge.read, knowledge.guides, knowledge.forgot = {}, {}, {}, {}, true
end


function Knowledge.counts(knowledge)
    -- How many runes are known and how many there are
    local known, total = 0, 0
    for name in pairs(RUNE_REGISTRY) do
        total = total + 1
        if Knowledge.knows(knowledge, name) then
            known = known + 1
        end
    end
    return known, total
end

return Knowledge
