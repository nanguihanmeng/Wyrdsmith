local ArmorRules = require("randomforge/equipment/armor_rules")
local M = {}
function M.BaseAbsorption(identity)
    local armor = identity.inst.components.armor
    if armor == nil then
        return nil
    end
    local effect = identity._armor_effect
    return (effect and effect.original or armor.GetAbsorption)(armor)
end

function M.Remove(identity)
    local effect = identity._armor_effect
    if effect == nil then
        return
    end
    effect.factor = 1
    local armor = identity.inst.components.armor
    if armor ~= nil and armor.GetAbsorption == effect.wrapper then
        armor.GetAbsorption = effect.original
        identity._armor_effect = nil
    end
end

function M.Apply(identity, factor)
    local armor = identity.inst.components.armor
    if armor == nil or type(armor.GetAbsorption) ~= "function" then
        return false
    end
    local effect = identity._armor_effect
    if effect == nil then
        effect = { original = armor.GetAbsorption, factor = factor }
        effect.wrapper = function(component, ...)
            local absorption, extra = effect.original(component, ...)
            -- Preserve native tag filtering and mechanisms outside ordinary
            -- fixed armor, including explicit native full-absorption states.
            if
                effect.factor == 1
                or type(absorption) ~= "number"
                or absorption < 0
                or absorption >= 1
                or absorption ~= absorption
            then
                return absorption, extra
            end
            local converted = ArmorRules.Resolve(absorption, effect.factor)
            return converted, extra
        end
        identity._armor_effect = effect
        armor.GetAbsorption = effect.wrapper
    else
        effect.factor = factor
    end
    return true
end

return M
