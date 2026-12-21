local Catalog = require("randomforge/meteors/catalog")
local Refine = require("randomforge/refinement/slot_rules")
local Language = require("randomforge/language")

local M = {}

function M.IsOre(prefab)
    return Catalog.OreTier(prefab) ~= nil
end

-- Return the same pieces used in the plain tooltip so presentation never
-- needs to search translated labels or infer the quality from a name.
function M.QualityLine(prefab)
    local tier = Catalog.OreTier(prefab)
    if tier == nil then
        return nil
    end
    return Language.Text("品质：", "Quality: "), "「" .. Catalog.OreGrade(tier) .. "」", tier
end

function M.Describe(prefab)
    local code = Refine.ForOre(prefab)
    local prefix, grade = M.QualityLine(prefab)
    if code == nil or grade == nil then
        return nil
    end
    local parts = {}
    local profile = Refine.Get(code)
    if Refine.Supports(code, "weapon") then
        local melee = profile.ratio ~= nil or profile.damage_bonus ~= nil
        parts[#parts + 1] = melee
                and Language.Text(
                    "近战武器（打火机限薇洛近战形态）",
                    "Melee weapon (lighter: Willow, melee form)"
                )
            or Language.Text("武器", "Weapon")
    end
    if Refine.Supports(code, "fixed_armor") then
        local armor = profile.effect
                and profile.effect.waterproof
                and Language.Text("有防水属性的盔甲", "Armor with waterproofness")
            or Language.Text("盔甲", "Armor")
        parts[#parts + 1] = armor
    end
    return table.concat({
        prefix .. grade,
        Language.Text("适配：", "Equipment: ") .. table.concat(parts, Language.Text("、", ", ")),
        Language.Text("精炼效果：", "Refinement: ") .. Refine.Describe(code),
    }, "\n")
end

return M
