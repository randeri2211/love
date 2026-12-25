local lovebone = require "libraries.love-bone.lovebone"
local Animateable = require "animations.animateable"
local Animation = require "animations.animation"
local ToolLook = require "animations.toolLook"

-- The body plan the player and humanoid enemies share: a torso with a head, two legs and two arms, each arm an upper
-- arm(the "hand" bones, what poses turn) and a forearm that bends at the elbow(straight unless a pose bends it)
-- With a skin, every part is a piece of one skin sheet(assets/art*/skins/<skin>.png, laid out like SHEET)
-- Without one, head, torso and legs are white, the right hand blue and the left hand red
local Humanoid = {}

Humanoid.BONES = {"head", "torso", "right_hand", "left_hand", "right_forearm", "left_forearm", "right_leg", "left_leg"}
Humanoid.FOREARM_OF = {right_hand = "right_forearm", left_hand = "left_forearm"}

-- Skins and armor are 64 art pixels to a tile, twice the blocks', like the tool sprites,
-- so a character can carry finer detail than the blocks
Humanoid.PIXELS = 64
Humanoid.UNIT = Humanoid.PIXELS / 16    -- Art pixels for every pixel of the 16 pixel layout

-- Skin sheet layout(see animations/skinSheet), made UNIT times bigger
-- ARMOR_SHEET the same for the armor sheets by slot then part, only the cells a slot uses(see skinSheet)
local function scaledCell(p)
    local U = Humanoid.UNIT
    return {x = p.x * U, y = p.y * U, w = p.w * U, h = p.h * U, pivot = {p.pivot[1] * U, p.pivot[2] * U}}
end
local layout = require "animations.skinSheet"
Humanoid.SHEET = {}
for part, p in pairs(layout) do
    if type(p) == "table" and p.pivot ~= nil then
        Humanoid.SHEET[part] = scaledCell(p)
    end
end
Humanoid.ARMOR_SHEET = {}
for _, cell in ipairs(layout.armor.cells) do
    Humanoid.ARMOR_SHEET[cell.slot] = Humanoid.ARMOR_SHEET[cell.slot] or {}
    Humanoid.ARMOR_SHEET[cell.slot][cell.part] = scaledCell(cell)
end
Humanoid.ART_SCALE = TILE_SIZE / Humanoid.PIXELS    -- Screen pixels per skin art pixel
Humanoid.FAR_SHADE = 0.7    -- The far arm and leg are drawn darker, they are behind the body
Humanoid.LIE_LIFT = 8       -- Pixels a body lying down is raised, about half the torso width

-- Held items are sprites of the tools sheet(see animations/toolLook), riding on the arms as extra attachments(see
-- setHeld), so they move, mirror and layer with their arm. A wand or staff is put together from its parts and runs out
-- of the hand like the arm goes on, an off hand item(focus, tome, shield) is one sprite placed by its middle and kept
-- upright whatever the arm does
-- The main item is always in the right arm and the off hand item in the left, a right handed body: facing right
-- the main item is behind the body and the off hand item in front
Humanoid.HELD_ARMS = {main = "right_forearm", off = "left_forearm"}    -- Held at the hand, the end of the forearm
Humanoid.HEAD_LEVEL = 0.6       -- How much of a lean the head turns back, to keep looking ahead(see bend)
Humanoid.HELD_BOB_SPEED = 3     -- Radians a second a floating item(a focus, a tome) bobs at

-- Armor: each material's pieces on one sheet(assets/art*/armor/<material>.png), a cell of ARMOR_SHEET for every part
-- a slot covers. A worn piece rides on the bones it covers(bone = part), over them
Humanoid.ARMOR_COVERS = {
    head = {head = "head"},
    chest = {torso = "torso", right_hand = "upperArm", left_hand = "upperArm"},     -- Shoulder pads on the upper arms
    legs = {right_leg = "leg", left_leg = "leg"},       -- The chestplate covers the hips
    feet = {right_leg = "leg", left_leg = "leg"},       -- Boots over the leggings
}
Humanoid.ARMOR_LAYER = {legs = 0.01, feet = 0.02, head = 0.01, chest = 0.02}     -- Boots over the leggings

local PART_OF = {head = "head", torso = "torso", right_hand = "upperArm", left_hand = "upperArm", right_forearm = "forearm",
    left_forearm = "forearm", right_leg = "leg", left_leg = "leg"}

local skins = {}    -- Skin sheet images by name, shared by every humanoid wearing that skin
local armorSheets = {}  -- Armor sheet images by material, loaded the first time a piece of it is worn

local function skinImage(skin)
    if skins[skin] == nil then
        -- Crisp art pixels like the tiles, a mod's skin from its own art(see findArt)
        skins[skin] = artImage(findArt("skins/" .. skin .. ".png") or ART_FOLDER .. "skins/" .. skin .. ".png")
    end
    return skins[skin]
end


local function armorImage(material)
    -- A material's armor sheet, a mod's or the game's(see findArt), none when no one has it
    if armorSheets[material] == nil then
        local path = findArt("armor/" .. material:lower() .. ".png")
        armorSheets[material] = path ~= nil and artImage(path) or false
    end
    return armorSheets[material] or nil
end


local function skinVisual(image, part, slot)
    -- One part of the sheet, turned so the upright art runs down the bone(bone angle 0 points down the body)
    -- slot picks that slot's cell of an armor sheet(see ARMOR_SHEET), a skin has none
    local p = slot and Humanoid.ARMOR_SHEET[slot][part] or Humanoid.SHEET[part]
    local visual = lovebone.newVisual(image, p.x, p.y, p.w, p.h, image:getDimensions())
    visual:SetRotation(-math.pi / 2)
    visual:SetOrigin(p.pivot[1], p.pivot[2])
    visual:SetScale(Humanoid.ART_SCALE, Humanoid.ART_SCALE)
    return visual
end


local function buildSkinned(anim, skin)
    -- Bones placed from the sheet: the root is the neck, the hips are at the bottom of the torso
    local S = Humanoid.ART_SCALE
    local sheet = Humanoid.SHEET
    local image = skinImage(skin)
    local torsoLength = (sheet.torso.h - sheet.torso.pivot[2]) * S
    local shoulder = sheet.upperArm.pivot[2] * S
    local elbow = (sheet.upperArm.h - sheet.upperArm.pivot[2]) * S      -- Shoulder to elbow
    local function visual(bone)
        return skinVisual(image, PART_OF[bone])
    end
    anim:addBone("torso", nil, 2, {0, 0}, nil, nil, nil, visual("torso"))
    anim:addBone("head", "torso", 2, {0, 0}, nil, nil, nil, visual("head"))
    anim:addBone("right_leg", "torso", 1, {torsoLength, 0}, nil, nil, nil, visual("right_leg"))
    anim:addBone("left_leg", "torso", 3, {torsoLength, 0}, nil, nil, nil, visual("left_leg"))
    anim:addBone("right_hand", "torso", 1, {shoulder, 0}, nil, nil, nil, visual("right_hand"))
    anim:addBone("left_hand", "torso", 4, {shoulder, 0}, nil, nil, nil, visual("left_hand"))
    anim:addBone("right_forearm", "right_hand", 1, {elbow, 0}, nil, nil, nil, visual("right_forearm"))
    anim:addBone("left_forearm", "left_hand", 4, {elbow, 0}, nil, nil, nil, visual("left_forearm"))

    anim.torsoLength, anim.shoulderDrop = torsoLength, shoulder     -- Neck to hips, neck to shoulders
    anim.feetDrop = torsoLength + (sheet.leg.h - sheet.leg.pivot[2]) * S    -- Neck to feet
    anim.mirrorable = true
    anim.forearmLength = (sheet.forearm.h - sheet.forearm.pivot[2]) * S     -- Elbow to hand tip
    return elbow + anim.forearmLength
end


local function buildPlain(anim, width, height)
    -- Colored boxes, sized from the body
    local headHeight = height / 6
    local headWidth = width / 3
    local torsoHeight = height / 2
    local torsoWidth = width / 2
    local legHeight = height - torsoHeight - headHeight
    local legWidth = width / 3
    local handHeight = torsoHeight * 4 / 3
    local handWidth = legWidth

    local half = handHeight / 2     -- Upper arm and forearm
    local leftHandData = love.image.newImageData(half, handWidth)
    leftHandData:mapPixel(fullRed)
    local rightHandData = love.image.newImageData(half, handWidth)
    rightHandData:mapPixel(fullBlue)

    anim:addBone("torso", nil, 2, {0, 0}, torsoWidth, torsoHeight)
    anim:addBone("head", "torso", 2, {-headHeight, 0}, headWidth, headHeight)
    anim:addBone("right_leg", "torso", 1, {torsoHeight, 0}, legWidth, legHeight)
    anim:addBone("left_leg", "torso", 3, {torsoHeight, 0}, legWidth, legHeight)
    anim:addBone("right_hand", "torso", 1, {0, 0}, handWidth, half, rightHandData)
    anim:addBone("left_hand", "torso", 4, {0, 0}, handWidth, half, leftHandData)
    anim:addBone("right_forearm", "right_hand", 1, {half, 0}, handWidth, half, rightHandData)
    anim:addBone("left_forearm", "left_hand", 4, {half, 0}, handWidth, half, leftHandData)

    anim.torsoLength, anim.shoulderDrop = torsoHeight, 0
    anim.feetDrop = torsoHeight + legHeight
    anim.forearmLength = half
    return handHeight
end


function Humanoid.build(width, height, skin)
    -- Skeleton, attachments and actor for a width x height body, returns the rig and the hand length
    -- skin is a sheet name in assets/skins, without one the parts are colored boxes
    local anim = Animateable:new()
    local handLength
    if skin ~= nil then
        handLength = buildSkinned(anim, skin)
    else
        handLength = buildPlain(anim, width, height)
    end

    -- The actor goes AFTER all the bones
    anim:newActor()
    for i, bone in ipairs(Humanoid.BONES) do
        anim:SetAttachment(bone)
    end
    anim.handLength = handLength    -- Shoulder to hand tip with the arm straight
    anim.held = {}      -- What each hand holds and how(see setHeld, setHeldPose)
    anim.armor = {}     -- The armor pieces worn by slot(see setArmor)
    anim.shade = {}     -- Brightness per bone, the far limbs are darker(see face)
    anim.tint = {1, 1, 1}
    anim.alpha = 1

    -- The skeleton is built pointing right, turned so it stands up(bone angle 0 then points down)
    anim.actor:GetTransformer():GetRoot().rotation = math.rad(90)
    -- The bone poses it draws with are worked out by an update, so one is done now: a humanoid drawn before its first
    -- update(made and drawn in the same frame, like a new world) would crash on a missing pose
    anim.actor:Update(0)
    return anim, handLength
end


function Humanoid.walk(anim, cycleTime, frames)
    -- A looping animation from plain data: frames are {part of the cycle 0 to 1, {bone = degrees}}
    -- Bones a frame leaves out are at 0 for that frame
    local animation = Animation:new(anim.skeleton)
    -- Animation:new builds its animation before the skeleton is set, this one starts from the skeleton bind pose
    animation:newAnimation()
    for i, frame in ipairs(frames) do
        for j, bone in ipairs(Humanoid.BONES) do
            animation:AddKeyFrame(bone, frame[1] * cycleTime, math.rad(frame[2][bone] or 0), nil, nil)
        end
    end
    return animation
end


local function applyColors(anim)
    -- Far limb shade, tint(hit flash) and alpha(blink, fade) together
    local tint = anim.tint
    for i, bone in ipairs(Humanoid.BONES) do
        local shade = anim.shade[bone] or 1
        anim.attachments[bone]:SetColor(shade * tint[1], shade * tint[2], shade * tint[3], anim.alpha)
    end
    -- Armor shaded with the bone it is on
    for slot, pieces in pairs(anim.armor or {}) do
        for i, piece in ipairs(pieces) do
            local shade = anim.shade[piece.bone] or 1
            piece.attachment:SetColor(shade * tint[1], shade * tint[2], shade * tint[3], anim.alpha)
        end
    end
    -- Held items in the color of their part, shaded with their arm
    for slot, held in pairs(anim.held or {}) do
        local shade = anim.shade[Humanoid.HELD_ARMS[slot]] or 1
        for i, part in ipairs(held.parts) do
            local c = part.tint
            part.attachment:SetColor(shade * tint[1] * c[1], shade * tint[2] * c[2], shade * tint[3] * c[3], anim.alpha)
        end
    end
end


local function placeHeld(anim)
    -- Held items mirrored to the way the body faces and layered with their arm: just over it, or over the torso
    -- for an item held in front of the body(a shield), even in the far arm
    local S = Humanoid.ART_SCALE
    local left = anim.facing == "left"
    for slot, held in pairs(anim.held or {}) do
        local armLayer = anim.bones[Humanoid.HELD_ARMS[slot]]:GetLayer()
        local base = 0.5
        if held.pose.front then
            base = math.max(0.5, anim.bones["torso"]:GetLayer() + 0.5 - armLayer)
        end
        for i, part in ipairs(held.parts) do
            part.layer = base + i * 0.01
            part.attachment:SetLayerOffset(part.layer)      -- A core over its rod
            -- Along pieces turn with the arm, so mirroring flips them across it, upright ones flip sideways
            local s = part.scale or S
            if part.upright then
                part.visual:SetScale(left and -s or s, s)
            else
                part.visual:SetScale(s, left and -s or s)
            end
        end
    end
end


local function applyFacing(anim, direction)
    -- The near hand and leg draw in front and the far ones behind the torso, darker
    local near, far
    if direction == "right" then
        anim.bones["right_hand"]:SetLayer(1)
        anim.bones["left_hand"]:SetLayer(4)
        anim.bones["right_leg"]:SetLayer(1)
        anim.bones["left_leg"]:SetLayer(3)
        near, far = "left", "right"
    elseif direction == "left" then
        anim.bones["right_hand"]:SetLayer(4)
        anim.bones["left_hand"]:SetLayer(1)
        anim.bones["right_leg"]:SetLayer(3)
        anim.bones["left_leg"]:SetLayer(1)
        near, far = "right", "left"
    else
        return
    end
    anim.shade[far .. "_hand"], anim.shade[far .. "_leg"] = Humanoid.FAR_SHADE, Humanoid.FAR_SHADE
    anim.shade[near .. "_hand"], anim.shade[near .. "_leg"] = 1, 1
    -- A forearm goes with its upper arm, a hair over it so the elbow overlaps the same way every frame
    for arm, forearm in pairs(Humanoid.FOREARM_OF) do
        anim.bones[forearm]:SetLayer(anim.bones[arm]:GetLayer() + 0.1)
        anim.shade[forearm] = anim.shade[arm]
    end
    anim.facing = direction
    applyColors(anim)
    placeHeld(anim)

    -- Skin art is drawn facing right, mirrored around each bone to face left(the skeleton angles stay the same)
    if anim.mirrorable then
        local S = Humanoid.ART_SCALE
        local sx = direction == "left" and -S or S
        for i, bone in ipairs(Humanoid.BONES) do
            anim.attachments[bone]:GetVisual():SetScale(sx, S)
        end
        for slot, pieces in pairs(anim.armor or {}) do
            for i, piece in ipairs(pieces) do
                piece.visual:SetScale(sx, S)
            end
        end
    end
end


function Humanoid.face(anim, direction)
    -- Turns the body to face direction("left" or "right"), only when it isnt already(this is asked every frame)
    if direction ~= anim.facing then
        applyFacing(anim, direction)
    end
end


function Humanoid.setArmor(anim, slot, material)
    -- Wears a material's piece in an armor slot(see ARMOR_COVERS), nil takes it off. Only skinned bodies wear armor,
    -- a material without a sheet shows nothing
    local onBones = anim.actor.Attachments
    for i, piece in ipairs(anim.armor[slot] or {}) do
        onBones[piece.bone][piece.name] = nil
    end
    anim.armor[slot] = {}
    local image = material and anim.mirrorable and armorImage(material)
    if image then
        for bone, part in pairs(Humanoid.ARMOR_COVERS[slot]) do
            local piece = {bone = bone, visual = skinVisual(image, part, slot), name = "armor_" .. slot}
            piece.attachment = lovebone.newAttachment(piece.visual)
            piece.attachment:SetLayerOffset(Humanoid.ARMOR_LAYER[slot])
            anim.actor:SetAttachment(bone, piece.name, piece.attachment)
            table.insert(anim.armor[slot], piece)
        end
    end
    if anim.facing ~= nil then
        applyFacing(anim, anim.facing)    -- Mirrored, shaded and layered like the body
    end
end


local function spriteVisual(name, x, y)
    -- A sprite of the tools sheet with its anchor at x, y sprite pixels from the hand tip(0, 0 for an upright one)
    local s = ToolLook.sprite(name)
    local image = ToolLook.image()
    local visual = lovebone.newVisual(image, s.x, s.y, s.w, s.h, image:getDimensions())
    visual:SetOrigin(s.anchor[1] - x, s.anchor[2] - y)
    return visual, s
end


function Humanoid.setHeld(anim, slot, pieces)
    -- What a hand holds(slot "main" or "off", see HELD_ARMS): a list of sprite pieces(see ToolLook.pieces and
    -- ToolLook.offHand), drawn in order(the rod over its cores), nil or {} for nothing. The pose it is held in stays
    -- (see setHeldPose)
    local bone = Humanoid.HELD_ARMS[slot]
    local held = anim.held[slot] or {pose = {angle = 0}}
    local onArm = anim.actor.Attachments[bone]
    for i, part in ipairs(held.parts or {}) do
        onArm[part.name] = nil      -- The old pieces come off the arm
    end
    held.parts = {}
    for i, info in ipairs(pieces or {}) do
        local part
        if info.upright then
            -- An off hand item: placed by its middle, its picture can change with the pose(see setHeldPose)
            local visual, s = spriteVisual(info.sprite, 0, 0)
            part = {visual = visual, scale = ToolLook.SCALE, tint = info.tint or {1, 1, 1}, sprite = s, info = info,
                upright = true, shown = info.sprite, reach = 0}
        else
            -- A wand or staff part: placed by its anchor, info.x and info.y from the grip
            local visual, s = spriteVisual(info.sprite, info.x, info.y)
            -- Grip to its far end, a mote circling it doesnt count
            part = {visual = visual, scale = ToolLook.SCALE, tint = info.tint or {1, 1, 1}, sprite = s, info = info,
                reach = info.orbit == nil and (info.x - s.anchor[1] + s.w) * ToolLook.SCALE or 0}
        end
        part.attachment = lovebone.newAttachment(part.visual)
        part.name = "held_" .. slot .. "_" .. i
        anim.actor:SetAttachment(bone, part.name, part.attachment)
        table.insert(held.parts, part)
    end
    anim.held[slot] = held
    applyColors(anim)
    placeHeld(anim)
end


function Humanoid.heldReach(anim, slot, pose)
    -- How far past the hand tip an along item held in pose ends(the tip of a wand or staff), 0 for nothing or
    -- an upright item. pose is the one it will be held in(the cast pose), its slide counts
    local held = anim.held[slot]
    local reach = 0
    for i, part in ipairs(held and held.parts or {}) do
        reach = math.max(reach, part.reach)
    end
    if reach > 0 and pose ~= nil then
        reach = reach + (pose.slide or 0) * Humanoid.UNIT * Humanoid.ART_SCALE
    end
    return reach
end


function Humanoid.setHeldPose(anim, slot, pose)
    -- How a hand holds its item: angle is degrees forward from the arm for along pieces(0 goes on like the arm, 90
    -- points forward from a hanging arm), stand points one straight up whatever the arm does(a staff like a cane)
    -- slide moves it along itself by art pixels(the hand further down a staff), lift is art pixels it sits above the
    -- hand, bob how far a floating item goes up and down, step how far it goes up and down with the steps(see stride),
    -- front draws it over the torso(a shield), piece shows another picture of the item in this pose(a closed tome)
    local held = anim.held[slot]
    if held == nil then
        return
    end
    local front = held.pose.front
    held.pose = pose
    local swapped = false
    local first = held.parts and held.parts[1]
    if first ~= nil and first.upright then
        local want = pose.piece and first.info.alt[pose.piece] or first.info      -- {sprite, tint}
        if want.sprite ~= first.shown then
            first.shown, first.tint = want.sprite, want.tint
            first.visual, first.sprite = spriteVisual(want.sprite, 0, 0)
            first.attachment:SetVisual(first.visual)
            swapped = true
        end
    end
    if swapped then
        applyColors(anim)
    end
    if swapped or (pose.front or false) ~= (front or false) then
        placeHeld(anim)     -- Also mirrors a swapped picture for the facing
    end
end


-- Each hand's hold pose(see holdSetup): the arm bent to hold its item, over the walk swing
Humanoid.HOLD_BONES = {main = {"right_hand", "right_forearm"}, off = {"left_hand", "left_forearm"}}


function Humanoid.heldOf(stack)
    -- What a hand shows for an equipment stack: the pieces(see setHeld) and the kind of item, wands and staves put
    -- together from their parts(see ToolLook.pieces)
    if not stack then
        return nil, nil
    end
    local item = ITEM_REGISTRY[stack.item]
    if item == nil then
        return nil, nil
    end
    if item.hold ~= nil then
        return ToolLook.pieces(stack), item.hold      -- "wand" or "staff"(see Tools.KINDS)
    elseif item.offHand ~= nil then
        local piece = ToolLook.offHand(stack.item)
        return piece and {piece}, item.offHand:lower()      -- "focus", "tome", "shield"
    end
    return nil, nil
end


function Humanoid.heldKey(stack)
    -- Changes whenever what a hand holds looks different(another item, other parts)
    if not stack then
        return ""
    end
    local parts = type(stack.data) == "table" and stack.data.parts
    return stack.item .. (parts and (":" .. table.concat(parts, ",")) or "")
end


function Humanoid.holdSetup(anim)
    -- A layer on each arm that bends it to hold a shield or staff(see showEquipment), over the walk swing and under a
    -- cast pose, off until the hand holds one
    local transformer = anim.actor:GetTransformer()
    anim.holdPoses = {}
    for slot, bones in pairs(Humanoid.HOLD_BONES) do
        anim.holdPoses[slot] = {[bones[1]] = {rotation = 0}, [bones[2]] = {rotation = 0}}
        transformer:SetTransform("hold_" .. slot, anim.holdPoses[slot], bones)
        transformer:SetPriority("hold_" .. slot, 1, bones)
    end
end


function Humanoid.showEquipment(anim, equipment, poses)
    -- Puts the main hand and off hand stacks of equipment in the hands, built again only when they look different,
    -- each held in poses[its kind](HELD_POSES.walk or .cast). Needs holdSetup for the arm bends
    -- Returns the kind each hand holds, {main = "wand", off = "shield"}
    -- Armor: each slot's material, put on again only when it changed
    anim.wornArmor = anim.wornArmor or {}
    for i, armorSlot in ipairs(ARMOR_SLOTS) do
        local slot = armorSlot.name
        local stack = equipment[slot]
        local item = stack and ITEM_REGISTRY[stack.item]
        local material = item and item.armor and item.armor.set or false
        if anim.wornArmor[slot] ~= material then
            anim.wornArmor[slot] = material
            Humanoid.setArmor(anim, slot, material or nil)
        end
    end
    local key = Humanoid.heldKey(equipment.mainHand) .. "|" .. Humanoid.heldKey(equipment.offHand)
    if key ~= anim.heldKey then
        anim.heldKey = key
        anim.heldKinds = {}
        for slot, name in pairs({main = "mainHand", off = "offHand"}) do
            local pieces, kind = Humanoid.heldOf(equipment[name])
            Humanoid.setHeld(anim, slot, pieces)
            anim.heldKinds[slot] = kind
        end
    end
    local transformer = anim.actor:GetTransformer()
    local forward = anim.facing == "left" and 1 or -1       -- Turning an arm this way points it forward
    for slot, bones in pairs(Humanoid.HOLD_BONES) do
        local kind = anim.heldKinds[slot]
        if kind ~= nil then
            Humanoid.setHeldPose(anim, slot, poses[kind])
        end
        -- An item that needs the arm bent(a shield, a staff) holds it bent: upper arm and elbow
        local hold = kind and HELD_POSES.walk[kind]
        if hold ~= nil and hold.arm ~= nil and anim.holdPoses ~= nil then
            anim.holdPoses[slot][bones[1]].rotation = forward * math.rad(hold.arm)
            anim.holdPoses[slot][bones[2]].rotation = forward * math.rad(hold.elbow or 0)
            transformer:SetPower("hold_" .. slot, 1)
        elseif anim.holdPoses ~= nil then
            transformer:SetPower("hold_" .. slot, 0)
        end
    end
    return anim.heldKinds
end


function Humanoid.updateHeld(anim, time)
    -- Places held items for this frame, after the rig update(the arm angles come from the pose it worked out)
    -- An along piece turns with its arm, an upright one is turned back to stand up. Both can then be lifted straight up
    -- anim.stride is the walk cycle in radians while walking(nil standing), what a held item steps with
    local transformer = anim.actor:GetTransformer()
    local forward = anim.facing == "left" and 1 or -1      -- Turning the arm's way this far points it forward
    local unit = Humanoid.UNIT * Humanoid.ART_SCALE              -- Screen pixels per art pixel of the 16 pixel layout
    for slot, held in pairs(anim.held) do
        local armAngle = transformer:GetAngle(Humanoid.HELD_ARMS[slot])
        local pose = held.pose
        local up = (pose.lift or 0) + (pose.bob or 0) * math.sin(time * Humanoid.HELD_BOB_SPEED)
        if pose.step and anim.stride then
            up = up + pose.step * math.sin(anim.stride) ^ 2   -- Up and down twice a cycle, once a step
        end
        up = up * unit
        local rotation      -- Of each piece against the arm
        if pose.stand then
            rotation = -math.pi / 2 - armAngle      -- Pointing up the screen
        else
            rotation = forward * math.rad(pose.angle or 0)
        end
        local slide = (pose.slide or 0) * unit
        -- From the hand tip: along the item by slide, then straight up(world up turned into the arm's frame)
        local x = anim.forearmLength + slide * math.cos(rotation) - up * math.sin(armAngle)
        local y = slide * math.sin(rotation) - up * math.cos(armAngle)
        for i, part in ipairs(held.parts) do
            part.attachment:SetRotation(part.upright and -armAngle or rotation)
            part.attachment:SetTranslation(x, y)
            if part.info and part.info.orbit then
                -- A mote goes around its orbit, over the whole tool in front of it and under the rod behind it
                local ox, oy, front = ToolLook.orbit(part.info, time * ToolLook.ORBIT_SPEED)
                part.visual:SetOrigin(part.sprite.anchor[1] - ox, part.sprite.anchor[2] - oy)
                part.attachment:SetLayerOffset(front and part.layer or held.parts[1].layer - 0.005)
            end
        end
    end
end


function Humanoid.setAlpha(anim, alpha)
    -- See through body, used to blink while immune
    if anim.alpha ~= alpha then
        anim.alpha = alpha
        applyColors(anim)
    end
end


function Humanoid.setTint(anim, r, g, b)
    -- Color multiplied over the whole body, like the red flash when hit
    local tint = anim.tint
    if tint[1] ~= r or tint[2] ~= g or tint[3] ~= b then
        anim.tint = {r, g, b}
        applyColors(anim)
    end
end


function Humanoid.tilt(anim, feetX, feetY, angle)
    -- Turns the whole body around its feet, angle 0 stands and 90 degrees lies with the head to the right
    -- Lying bodies are lifted a little so they rest on the ground instead of half in it
    local root = anim.actor:GetTransformer():GetRoot()
    root.rotation = math.pi / 2 + angle
    local lift = math.abs(math.sin(angle)) * Humanoid.LIE_LIFT
    root.translation = {feetX - math.cos(root.rotation) * anim.feetDrop, feetY - lift - math.sin(root.rotation) * anim.feetDrop}
end


function Humanoid.bend(anim, side, pose)
    -- Leans a standing body(from the next place on) from its hips and spreads its legs, over the walk. pose is in radians, forward is
    -- the side it faces(1 right, -1 left): lean, front and back(the legs, 0 hangs down), and ground: 1 keeps the feet on
    -- the floor(the hips sink as the legs spread), 0 is in the air. nil stands up again
    -- Returns how far the shoulders moved, and how much the arms turned with the back(take it off their own angles)
    local transformer = anim.actor:GetTransformer()
    if anim.bendPose == nil then
        if pose == nil then
            return 0, 0, 0
        end
        local bones = {"torso", "head", "right_leg", "left_leg"}
        anim.bendPose = {}
        for i, bone in ipairs(bones) do
            anim.bendPose[bone] = {rotation = 0}
        end
        transformer:SetTransform("bend", anim.bendPose, bones)
        transformer:SetPriority("bend", 1, bones)
    end
    transformer:SetPower("bend", pose ~= nil and 1 or 0)
    anim.leanX, anim.leanY = 0, 0
    if pose == nil then
        return 0, 0, 0
    end
    local turned = side * pose.lean
    anim.bendPose.torso.rotation = turned
    anim.bendPose.head.rotation = -turned * Humanoid.HEAD_LEVEL
    anim.bendPose.left_leg.rotation = -side * pose.front - turned
    anim.bendPose.right_leg.rotation = -side * pose.back - turned
    -- The rig hangs from the neck, so the neck goes around the hips
    local leg = anim.feetDrop - anim.torsoLength
    local sink = leg * (1 - math.max(math.cos(pose.front), math.cos(pose.back))) * pose.ground
    local function moved(length)
        return side * math.sin(pose.lean) * length, (1 - math.cos(pose.lean)) * length + sink
    end
    anim.leanX, anim.leanY = moved(anim.torsoLength)
    local dx, dy = moved(anim.torsoLength - anim.shoulderDrop)
    return dx, dy, turned
end


function Humanoid.rootY(anim, y, height)
    -- Height of the neck(where the rig hangs from and the hands are) for a body centered at y, feet at the bottom
    return y + height / 2 - anim.feetDrop
end


function Humanoid.place(anim, x, y, height)
    -- Hangs the rig so its feet are at the bottom of the body, its neck moved by a lean(see bend)
    anim.actor:GetTransformer():GetRoot().translation = {x + (anim.leanX or 0), Humanoid.rootY(anim, y, height) + (anim.leanY or 0)}
end

return Humanoid
