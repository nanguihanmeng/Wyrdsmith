local M = {}

-- These prefabs retain an item when their native wear channel reaches zero.
local profiles = {
    armor_lunarplant = "forge",
    armor_lunarplant_husk = "forge",
    lunarplanthat = "forge",
    sword_lunarplant = "forge",
    armor_voidcloth = "forge",
    voidclothhat = "forge",
    voidcloth_scythe = "forge",
    shadow_battleaxe = "forge",
    armorwagpunk = "forge",
    wagpunkhat = "forge",
    pocketwatch_weapon = "fuel",
    lighter = "fuel",
    armor_elepheetle = "legion",
    hat_elepheetle = "legion",
    shield_l_sand = "legion",
    neverfade = "neverfade",
    siving_mask_gold = "condition",
    siving_suit = "condition",
    siving_suit_gold = "condition",
    sanityrock_mace = "condition",
    bugzapper = "fuel",
    armor_blue_crystal = "medal",
    armor_medal_obsidian = "medal",
}

function M.Profile(item)
    local profile = profiles[item.prefab]
    if profile == "medal" and not item:HasTag("isimmortal") then
        return nil
    end
    return profile
end

function M.Component(item, profile)
    local c = item.components
    local condition = c.armor or c.finiteuses
    if profile == "fuel" then
        return c.fueled
    elseif profile == "forge" then
        return c.forgerepairable and c.forgerepairable.onrepaired and condition
    elseif profile == "legion" then
        return item.foreverequip_l and item.foreverequip_l.fn_repaired and c.armor
    elseif profile == "neverfade" then
        return item.foliageath_data and item.foliageath_data.fn_recover and c.finiteuses
    elseif profile == "medal" then
        -- The Medal mod completes its break callback on the next tick.
        return item.medal_onrepairfn and c.armor and (c.armor.condition > 0 or item.is_broke) and c.armor
    elseif profile == "condition" then
        return condition
    end
end

function M.Restore(item, profile, player)
    local c = item.components
    local condition = M.Component(item, profile)
    if condition == nil then
        return false
    end
    if profile == "fuel" then
        condition:DoDelta(condition.maxfuel - condition.currentfuel, player)
        return condition:GetPercent() == 1
    end

    local broken = item:HasTag("broken")
    if profile == "neverfade" and broken then
        -- Use the sword's own sheath recovery to restore its attack and art.
        item.foliageath_data.fn_recover(item, TUNING.TOTAL_DAY_TIME * 3, player)
    end
    local maximum = condition == c.armor and condition.maxcondition or condition.total
    local remaining = condition == c.armor and condition.condition or condition:GetUses()
    if remaining < maximum then
        condition:Repair(maximum - remaining)
    end
    if profile == "forge" then
        if broken then
            c.forgerepairable.onrepaired(item, player)
        end
        c.forgerepairable:SetRepairable(false)
    elseif profile == "legion" and broken then
        item.foreverequip_l.fn_repaired(item, nil, player, maximum)
    elseif profile == "medal" and item.is_broke then
        item.medal_onrepairfn(item)
    end
    return item:IsValid() and not item:HasTag("broken") and condition:GetPercent() == 1
end

return M
