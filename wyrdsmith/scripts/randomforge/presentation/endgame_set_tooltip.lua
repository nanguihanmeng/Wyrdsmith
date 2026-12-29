local Rules = require("randomforge/equipment/endgame_set_rules")
local Text = require("randomforge/language").Text
local M = {}

local lunar_armor = "Reduces heavy hits. Matching armor builds follow-up strikes."
local english = {
    lunarplanthat = "Strike back after taking damage to recover health. Matching armor builds follow-up strikes.",
    armor_lunarplant = lunar_armor,
    armor_lunarplant_husk = lunar_armor,
    sword_lunarplant = "Higher sanity increases strike damage.",
    voidclothhat = "Move faster after enemy damage. Matching armor converts life into a shield.",
    armor_voidcloth = "Reduces successive attacks. Matching armor converts life into a shield.",
    voidcloth_scythe = "Low health and successive hits increase damage. Enemy health damage clears stacks.",
}

function M.Describe(prefab, description)
    return Text(description, english[prefab])
end

function M.PairedWeaponLine(item, quality)
    if quality <= 2 or item.HasTag == nil or not item:HasTag(Rules.paired_weapon_tag) then
        return nil
    end
    if item.prefab == Rules.lunar.weapon then
        return Text("理智增伤效果提高 25%", "Sanity damage bonus increased by 25%.")
    end
    local scythe = Rules.scythe[quality]
    if item.prefab == Rules.void.weapon and scythe ~= nil and scythe.full ~= nil then
        return string.format(
            Text("每次有效命中叠两层，最多 %d 层", "Gain two stacks per hit, up to %d."),
            scythe.full
        )
    end
end

return M
