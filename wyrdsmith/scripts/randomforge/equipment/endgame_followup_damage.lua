local Special = require("components/spdamageutil")
local M = {}

local function resist(entity, attacker, weapon)
    local resistance = entity.components.damagetyperesist
    return resistance ~= nil and resistance:GetResist(attacker, weapon) or 1
end

local function gear_defense(target, attacker, weapon)
    local multiplier, absorption, planar = 1, 0, 0
    local inventory = target.components.inventory
    if inventory ~= nil and not inventory.ignorecombat and not inventory:IsItemEquipped(attacker) then
        for _, item in pairs(inventory.equipslots) do
            multiplier = multiplier * resist(item, attacker, weapon)
            local armor = item.components.armor
            absorption = math.max(absorption, armor and armor:GetAbsorption(attacker, weapon) or 0)
            planar = planar + Special.GetSpDefenseForType(item, "planar")
        end
    end
    local rideable = target.components.rideable
    local saddle = rideable and rideable.saddle
    if saddle ~= nil and saddle.components.saddler ~= nil then
        return multiplier,
            absorption,
            planar,
            resist(saddle, attacker, weapon),
            saddle.components.saddler:GetAbsorption(),
            Special.GetSpDefenseForType(saddle, "planar")
    end
    return multiplier, absorption, planar, 1, 0, 0
end

function M.Choose(target, attacker, weapon, budget)
    local c = target.components
    local mult, armor, gear_planar, saddle_mult, saddle_armor, saddle_planar = gear_defense(target, attacker, weapon)
    local type_mult = resist(target, attacker, weapon)
    local function estimate(ordinary, planar)
        ordinary = ordinary * mult * (1 - armor) * saddle_mult * (1 - saddle_armor)
        if c.combat.conditionexternaldamagetakenmultipliers ~= nil then
            ordinary = type_mult * c.combat:ApplyConditionExternalDamageTakenMultiplier(ordinary, attacker, weapon)
        end
        ordinary = ordinary * type_mult * c.combat.externaldamagetakenmultipliers:Get()
        if ordinary > 0 and attacker.components.combat.bonusdamagefn ~= nil then
            ordinary = ordinary
                + type_mult * (attacker.components.combat.bonusdamagefn(attacker, target, ordinary, weapon) or 0)
        end
        if ordinary > 0 and c.planarentity ~= nil then
            -- Build 768999 PlanarEntity:AbsorbDamage also plays an FX. Only
            -- evaluate its arithmetic here, before making the single real hit.
            ordinary = (math.sqrt(ordinary * 4 + 64) - 8) * 4
        end
        planar = math.max(0, planar * mult - gear_planar) * saddle_mult - saddle_planar
        local special = planar > 0 and Special.ApplySpDefense(target, { planar = planar }) or nil
        return ordinary + type_mult * Special.CalcTotalDamage(special)
    end
    local low, high = budget * 0.25, budget * 0.75
    if estimate(low, high) > estimate(high, low) then
        return low, high, "planar"
    end
    return high, low, "normal"
end

return M
