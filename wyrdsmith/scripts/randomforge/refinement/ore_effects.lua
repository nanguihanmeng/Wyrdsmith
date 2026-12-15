local Refine = require("randomforge/refinement/slot_rules")

local M = {}
local SPEED_KEY = "rf_meteor_savanna"
local WEAR_KEY = "rf_meteor_forest"
-- These consumables apply their remaining healing after Eat or Heal has returned.
local DELAYED_HEALING = {
    jellybean = true,
    tillweedsalve = true,
    halloweenpotion_health_small_buff = true,
    halloweenpotion_health_large_buff = true,
    merm_heal = true,
}

function M.HasWaterproofness(item)
    local component = item.components.waterproofer
    return component ~= nil and component:GetEffectiveness() > 0
end

function M.Best(player, family)
    if player:HasTag("playerghost") then
        return nil
    end
    local best
    for _, item in pairs(player.components.inventory.equipslots) do
        local identity = item.components.rf_identity
        local record = identity ~= nil and not identity:IsQuarantined() and identity.record or nil
        local _, profile = Refine.Find(record, family)
        if
            profile ~= nil
            and profile.family == family
            and item:IsValid()
            and not item:HasTag("broken")
            and (item.prefab ~= "lighter" or player.prefab == "willow")
            and (family ~= "marsh" or M.HasWaterproofness(item))
            and (best == nil or profile.quality > best.quality)
        then
            best = profile
        end
    end
    return best
end

local function InstallMovement(player, inventory, locomotor)
    local listening = {}
    local function refresh()
        local best = M.Best(player, "savanna")
        locomotor:SetExternalSpeedMultiplier(player, SPEED_KEY, best and 1 + best.percent / 100 or 1)
    end
    local function equip(_, data)
        local item = data ~= nil and data.item or nil
        if item ~= nil and not listening[item] then
            listening[item] = true
            player:ListenForEvent("randomforge_dirty", refresh, item)
        end
        refresh()
    end
    player:ListenForEvent("equip", equip)
    player:ListenForEvent("unequip", function(_, data)
        local item = data ~= nil and data.item or nil
        if item ~= nil and listening[item] then
            listening[item] = nil
            player:RemoveEventCallback("randomforge_dirty", refresh, item)
        end
        refresh()
    end)
    player:ListenForEvent("ms_becameghost", refresh)
    player:ListenForEvent("ms_respawnedfromghost", refresh)
    for _, item in pairs(inventory.equipslots) do
        equip(player, { item = item })
    end
end

local function WithConsumable(health, item, fn, ...)
    if health == nil or not health._rf_meteor_healing or item == nil then
        return fn(...)
    end
    local previous = health._rf_meteor_consumable
    health._rf_meteor_consumable = item.prefab
    local ok, result, reason = pcall(fn, ...)
    health._rf_meteor_consumable = previous
    if not ok then
        error(result, 0)
    end
    return result, reason
end

function M.InstallHealer(healer)
    local original = healer.Heal
    healer.Heal = function(self, target, ...)
        return WithConsumable(target.components.health, self.inst, original, self, target, ...)
    end
end

local function InstallHealing(player, health)
    health._rf_meteor_healing = true
    local original = health.DoDelta
    health.DoDelta = function(self, amount, overtime, cause, ...)
        if amount > 0 and cause ~= nil and (cause == self._rf_meteor_consumable or DELAYED_HEALING[cause]) then
            local best = M.Best(player, "grass")
            if best ~= nil then
                amount = amount * (1 + best.percent / 100)
            end
        end
        return original(self, amount, overtime, cause, ...)
    end
    local eater = player.components.eater
    if eater ~= nil then
        local eat = eater.Eat
        eater.Eat = function(self, food, ...)
            return WithConsumable(health, food, eat, self, food, ...)
        end
    end
end

local function InstallSanity(player, sanity)
    local original = sanity.GetAuraMultipliers
    sanity.GetAuraMultipliers = function(self, ...)
        local multiplier = original(self, ...)
        local best = M.Best(player, "birch")
        if best ~= nil and (self.neg_aura_absorb or 0) <= 0 then
            return multiplier * (1 - best.percent / 100)
        end
        return multiplier
    end
end

local function InstallArmorWear(player, inventory)
    local original = inventory.ApplyDamage
    local active = false
    inventory.ApplyDamage = function(self, ...)
        local best = not active and M.Best(player, "forest") or nil
        if best == nil then
            return original(self, ...)
        end
        active = true
        local touched = {}
        for _, equipment in pairs(self.equipslots) do
            local armor = equipment.components.armor
            local modifiers = armor ~= nil and armor.conditionlossmultipliers or nil
            if modifiers ~= nil then
                touched[#touched + 1] = modifiers
                modifiers:SetModifier(player, 1 - best.percent / 100, WEAR_KEY)
            end
        end
        local ok, remaining, special = pcall(original, self, ...)
        for _, modifiers in ipairs(touched) do
            modifiers:RemoveModifier(player, WEAR_KEY)
        end
        active = false
        if not ok then
            error(remaining, 0)
        end
        return remaining, special
    end
end

local function InstallWaterproofness(player, inventory)
    local original = inventory.GetWaterproofness
    inventory.GetWaterproofness = function(self, slot, ...)
        local waterproofness = original(self, slot, ...)
        if slot ~= nil or waterproofness >= 1 then
            return waterproofness
        end
        local best = M.Best(player, "marsh")
        return best ~= nil and math.min(1, waterproofness + best.percent / 100) or waterproofness
    end
end

function M.InstallPlayer(player)
    local components = player.components
    if components.locomotor ~= nil then
        InstallMovement(player, components.inventory, components.locomotor)
    end
    if components.health ~= nil then
        InstallHealing(player, components.health)
    end
    if components.sanity ~= nil then
        InstallSanity(player, components.sanity)
    end
    InstallArmorWear(player, components.inventory)
    InstallWaterproofness(player, components.inventory)
end

return M
