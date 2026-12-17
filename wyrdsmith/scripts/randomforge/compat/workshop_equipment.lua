local Rules = require("randomforge/equipment/quality_rules")
local Durability = require("randomforge/equipment/durability")
local Specials = require("randomforge/compat/workshop_specials")

local M = {}
local equipment = {
    ["workshop-1909182187"] = {
        medal_tentaclespike = "weapon",
        sanityrock_mace = "weapon",
        armor_medal_obsidian = "fixed_armor",
        armor_blue_crystal = "fixed_armor",
    },
    ["workshop-1392778117"] = {
        neverfade = "weapon",
        book_weather = "weapon",
        shield_l_log = "hybrid",
        shield_l_sand = "hybrid",
        hat_elepheetle = "fixed_armor",
        armor_elepheetle = "fixed_armor",
        siving_mask = "fixed_armor",
        siving_mask_gold = "fixed_armor",
        siving_suit = "fixed_armor",
        siving_suit_gold = "fixed_armor",
    },
    ["workshop-2039181790"] = {
        bugzapper = "weapon",
        rat_whip = "weapon",
        armor_glassmail = "fixed_armor",
        armor_reed_um = "fixed_armor",
        armor_sharksuit_um = "fixed_armor",
        um_armor_pyre_nettles = "fixed_armor",
        hat_crab_ice = "fixed_armor",
        armor_crab_maxhp = "fixed_armor",
        armor_crab_regen = "fixed_armor",
        kaleidoscope = "weapon",
        pact_sword_sanity = "weapon",
        pact_armor_sanity = "fixed_armor",
    },
    ["workshop-3360553731"] = {
        scallion_whip = "weapon",
        teslabat = "weapon",
    },
    ["workshop-1965741394"] = {
        spear_poison = "weapon",
        spear_obsidian = "weapon",
        cutlass = "weapon",
        armorseashell = "fixed_armor",
        armorlimestone = "fixed_armor",
        armorcactus = "fixed_armor",
        armorobsidian = "fixed_armor",
        oxhat = "fixed_armor",
    },
}

local fuel_or_spoilage = { bugzapper = true, rat_whip = true, scallion_whip = true }

function M.Register(enabled_mods)
    local registered, groups = {}, {}
    for _, mod in ipairs(enabled_mods) do
        for prefab, adapter in pairs(equipment[mod] or {}) do
            Rules.supported[prefab] = true
            Rules.adapters[prefab] = adapter
            if fuel_or_spoilage[prefab] then
                Rules.no_strength_durability[prefab] = true
            end
            registered[prefab] = true
            if groups[prefab] == nil or mod < groups[prefab] then
                groups[prefab] = mod
            end
        end
    end
    return registered, groups
end

function M.Install(inst)
    Specials.Install(inst)
    if inst.prefab ~= "armor_medal_obsidian" and inst.prefab ~= "armor_blue_crystal" then
        return
    end
    local immortal = inst.components.medal_immortal
    if immortal == nil or type(immortal.onimmortal) ~= "function" then
        return
    end
    local original = immortal.onimmortal
    immortal:SetOnImmortal(function(item, ...)
        original(item, ...)
        -- Medal replaces maxcondition when it sets the immortality level.
        Durability.RefreshArmorBase(item.components.rf_identity)
    end)
end

M.InstallExpansion = Specials.InstallExpansion

return M
