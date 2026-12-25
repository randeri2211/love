local Slab = require "libraries.Slab"
local SlotWidget = require "ui.slotWidget"
local ManaNetwork = require "world_utils.manaNetwork"
local Scrolls = require "items.scrolls"
local Sheet = require "ui.sheet"
local SpellView = require "ui.spellView"
local Theme = require "ui.theme"

-- The Spell Turret screen, shown in the middle while a turret is open(see CharacterScreen)
-- Its scroll slot with the spell in it, what it aims at, and its tier, kind and stats with the most complex scroll it takes
local TurretPanel = {}

local HINT_COLOR = Theme.COLORS.textDim
local GOOD_COLOR = Theme.COLORS.good
local BAD_COLOR = Theme.COLORS.bad

local W, H = 760, 520
local SPELL_W = 330
local STAGE_H = 200         -- Its spell's circle


function TurretPanel:new(screen)
    local panel = {}
    setmetatable(panel, self)
    self.__index = self

    panel.screen = screen
    panel.hint = nil
    panel.sheet = Sheet:new("TurretPage")
    panel.hovered = nil     -- Its scroll while the mouse is over it, for its tooltip
    return panel
end


function TurretPanel:shiftIn(turret, stack)
    -- Shift+click from the inventory(see CharacterScreen:shiftClick), returns how many went in
    local moved
    turret.scroll, moved = SlotWidget.fill(turret.scroll, stack, function(s) return turret:canTake(s) end)
    return moved
end


function TurretPanel:size()
    return W, H
end


function TurretPanel:hoveredStack()
    return self.hovered
end


function TurretPanel:drawSpell(turret, h)
    local sheet = self.sheet
    local y = sheet:heading("Spell", 0, 0, SPELL_W)
    local before = turret.scroll
    local reason, over
    turret.scroll, reason, over = SlotWidget.update(sheet, turret.scroll, 0, y, self.screen,
        function(stack) return turret:canTake(stack) end, "Scroll")
    if over then
        self.hovered = turret.scroll or nil
    end
    if turret.scroll ~= before then
        self.hint = nil
    end
    self.hint = reason or self.hint
    if self.hint ~= nil then
        sheet:wrapped(self.hint, 58, y + 2, SPELL_W - 58, BAD_COLOR)
    elseif turret.scroll then
        sheet:text(sheet:fit("Casting " .. tostring(turret.scroll.data.name), SPELL_W - 58), 58, y + 12, GOOD_COLOR)
    else
        sheet:text("Put a Bound Scroll in", 58, y + 12, HINT_COLOR)
    end
    y = y + SlotWidget.CELL + 8
    local spell = Scrolls.spellOf(turret.scroll or nil)
    SpellView.circle(spell, 0, y, SPELL_W, STAGE_H)
    y = y + STAGE_H + 8
    if spell ~= nil then
        y = SpellView.runes(sheet, spell, 0, y, SPELL_W)
        SpellView.stats(sheet, SpellView.rows(spell, turret:caster()), 0, y, SPELL_W, h)
    end
end


function TurretPanel:drawTurret(turret, x, w)
    local sheet = self.sheet
    local caster = turret:caster()
    local cs = caster.combatStats
    local y = sheet:heading(string.format("Level %d turret", caster.level or 1), x, 0, w)
    y = sheet:wrapped(turret.info.kind.text, x, y, w, HINT_COLOR)

    y = sheet:heading("Aims at", x, y + 10, w)
    local half = math.floor((w - 8) / 2)
    for i, option in ipairs({{"nearest", "Nearest"}, {"weakest", "Lowest hp"}}) do
        if sheet:button(option[2], x + (i - 1) * (half + 8), y, half, 28, {selected = turret.aim == option[1]}) then
            turret.aim = option[1]
        end
    end
    sheet:text(string.format("Sees enemies %d tiles away", TURRET_RANGE), x, y + 34, HINT_COLOR)

    y = sheet:heading("Stats", x, y + 68, w)
    local function percent(value)
        return string.format("%d%%", math.floor(value * 100 + 0.5))
    end
    y = sheet:row("Int / Con / Wis", string.format("%d / %d / %d", caster.stats.intelligence, caster.stats.concentration, caster.stats.wisdom), x, y, w)
    y = sheet:row("Spell damage", percent(cs.spellDamage), x, y, w)
    y = sheet:row("Cast speed", percent(cs.castSpeed), x, y, w)
    y = sheet:row("Cooldown", percent(cs.spellCooldown), x, y, w)
    y = sheet:row("Mana cost", percent(cs.spellManaCost), x, y, w)
    y = sheet:row("Max complexity", cs.maxComplexity, x, y, w)

    y = sheet:heading("Mana", x, y + 10, w)
    local node = ManaNetwork.nodeNear(turret:center())
    if node == nil then
        sheet:text("No mana network in reach", x, y, BAD_COLOR)
    else
        sheet:row("Its network", math.floor(ManaNetwork.stored(node)), x, y, w, GOOD_COLOR)
    end
end


function TurretPanel:update(x, y, windowW, windowH, turret)
    Slab.BeginWindow("SpellTurret", {
        Title = turret.info.title, X = x, Y = y, W = windowW, H = windowH,
        AllowMove = false, AllowResize = false, AutoSizeWindow = false, ShowMinimize = false, NoSavedSettings = true,
    })
        local w, h = Sheet.inner(windowW, windowH)
        self.hovered = nil
        self.sheet:begin(w, h)
        self:drawSpell(turret, h)
        self:drawTurret(turret, SPELL_W + 26, w - SPELL_W - 26)
        self.sheet:finish()
    Slab.EndWindow()
end

return TurretPanel
