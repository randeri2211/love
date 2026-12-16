-- Changes to the love-bone library made from the game's side, so the library folder stays as it came(see libraries/love-bone)
-- Loaded once by animateable.lua, before any actor is made
require "libraries.love-bone.lovebone"
local util = require "libraries.love-bone.lovebone.util"
local MTransformer = util.Meta.Transformer

-- Same as love-bone's MTransformer:GetModifiedPower, except how much power each priority layer gets:
-- each layer gets what every layer above it left over, not only the one right above
-- (a layer at power 0 in between, like an unused hold pose, let the walk show through a full cast pose)
function MTransformer:GetModifiedPower(boneName, transformations)
    -- No transformations, no power
    if not transformations or #transformations == 0 then
        return {}
    end

    -- Priorities on each transformation for this bone default to zero
    self.Priorities[boneName] = self.Priorities[boneName] or {}
    for i = 1, #transformations do
        local transName = transformations[i].name
        self.Priorities[boneName][transName] = self.Priorities[boneName][transName] or 0
    end

    -- Sort this bone's transformations into priority layers, highest first
    local sortedPriority = {}
    local realPowers = {}
    for transName, priority in pairs(self.Priorities[boneName]) do
        local i = 1
        while sortedPriority[i] and sortedPriority[i].priority > priority do
            i = i + 1
        end
        if not sortedPriority[i] or sortedPriority[i].priority ~= priority then
            table.insert(sortedPriority, i, {priority = priority, names = {}, total = 0})
        end
        table.insert(sortedPriority[i].names, transName)
        sortedPriority[i].total = sortedPriority[i].total + self.Powers[transName]
        realPowers[transName] = 1
    end

    -- Each layer is scaled by what the layers above it left over
    local remaining = 1
    for i = 1, #sortedPriority do
        local layerTransNames = sortedPriority[i].names
        for j = 1, #layerTransNames do
            realPowers[layerTransNames[j]] = self.Powers[layerTransNames[j]] * remaining
        end
        remaining = remaining * math.max(0, 1 - sortedPriority[i].total / #layerTransNames)
    end

    return realPowers
end
