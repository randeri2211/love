-- What fills a health or mana bar(see components/hpBar and components/manaBar), never over its most
-- The bars are plain tables that get saved, so these are functions on them
local Bars = {}


function Bars.heal(hpBar, amount)
    hpBar.currentHP = math.min(hpBar.maxHP, hpBar.currentHP + amount)
end


function Bars.addMana(manaBar, amount)
    manaBar.currentMana = math.min(manaBar.maxMana, manaBar.currentMana + amount)
end

return Bars
