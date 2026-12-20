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


-- Same as love-bone's MSkeleton:Validate, except it clears every bone's children first and doesnt print: the original
-- adds each bone to its parent's children again on every call, and animateable.lua validates after each bone it adds,
-- so a body's update walked every bone many times over(about 300 visits for 9 bones)
local MSkeleton = util.Meta.Skeleton
function MSkeleton:Validate()
    self.Valid = true
    for _, bone in pairs(self.Bones) do
        bone.Children = nil
    end
    for boneName, bone in pairs(self.Bones) do
        local parentName = bone:GetParent()
        if parentName then
            if not self.Bones[parentName] then
                print("Validation failed: Could not find parent '" .. parentName .. "' for bone '" .. boneName .. "'")
                self.Valid = false
                break
            elseif parentName == boneName then
                print("Validation failed: Bone '" .. parentName .. "' cannot be its own parent")
                self.Valid = false
                break
            end
            local parent = self.Bones[parentName]
            parent.Children = parent.Children or {}
            table.insert(parent.Children, boneName)
        elseif boneName ~= util.SKELETON_ROOT_NAME then
            print("Validation failed: No parent found for bone '" .. boneName .. "'")
            self.Valid = false
            break
        end
    end
    if self.Valid then
        self:BuildRenderOrder()
    end
    return self.Valid
end


-- Same as love-bone's MActor:GetAttachmentRenderOrder, except it keeps the list it sorted and gives it again while
-- nothing it was sorted by changed: the same attachments, the same layers(bone layer + attachment offset), the same
-- flip and the same bone order. The original built and sorted a new list on every draw, for every body on screen
local MActor = util.Meta.Actor
local originalRenderOrder = MActor.GetAttachmentRenderOrder

local function renderOrderStill(actor, cached)
    -- True when the kept list is what the original would build now
    local skeleton = actor:GetSkeleton()
    local transformer = actor:GetTransformer()
    if cached.boneOrder ~= skeleton.RenderOrder or cached.flipH ~= transformer.FlipH or cached.flipV ~= transformer.FlipV then
        return false
    end
    local count = 0
    for i = 1, #cached.boneOrder do
        local list = actor.Attachments[cached.boneOrder[i]]
        if list ~= nil then
            for _ in pairs(list) do
                count = count + 1
            end
        end
    end
    if count ~= #cached.list then
        return false
    end
    for i = 1, #cached.list do
        local entry = cached.list[i]
        local bone = skeleton:GetBone(entry[1])
        local attachment = actor:GetAttachment(entry[1], entry[2])
        if bone == nil or attachment == nil or bone:GetLayer() + attachment:GetLayerOffset() ~= entry[3] then
            return false
        end
    end
    return true
end

function MActor:GetAttachmentRenderOrder()
    local cached = self.keptRenderOrder
    if cached == nil or not renderOrderStill(self, cached) then
        local transformer = self:GetTransformer()
        cached = {list = originalRenderOrder(self), boneOrder = self:GetSkeleton().RenderOrder,
            flipH = transformer.FlipH, flipV = transformer.FlipV}
        self.keptRenderOrder = cached
    end
    return cached.list
end


-- Same as love-bone's MActor:DrawAttachment, except it keeps the color in locals instead of a new table per attachment
function MActor:DrawAttachment(transformed, boneName, attachName)
    local r, g, b, a = love.graphics.getColor()
    local boneData = transformed[boneName]
    local attachment = self:GetAttachment(boneName, attachName)
    local vis = attachment:GetVisual()
    if not vis then
        print("Invalid attachment:", boneName, attachName)
        return
    end
    love.graphics.push()
    -- Bone Transformations
    love.graphics.translate(unpack(boneData.translation))
    love.graphics.rotate(boneData.rotation)
    love.graphics.scale(unpack(boneData.scale))
    -- Attachment Transformations
    love.graphics.translate(attachment:GetTranslation())
    love.graphics.rotate(attachment:GetRotation())
    love.graphics.scale(attachment:GetScale())
    love.graphics.setColor(attachment:GetColor())
    vis:Draw()
    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
end
