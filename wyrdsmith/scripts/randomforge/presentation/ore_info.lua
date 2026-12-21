local Catalog = require("randomforge/meteors/catalog")
local Refine = require("randomforge/refinement/slot_rules")
local Language = require("randomforge/language")

local M = {}

function M.IsOre(prefab)
    return Catalog.OreTier(prefab) ~= nil
end

function M.Describe(prefab)
    local code = Refine.ForOre(prefab)
    local tier = Catalog.OreTier(prefab)
    if code == nil or tier == nil then
        return nil
    end
    local parts = {}
    if Refine.Supports(code, "weapon") then
        parts[#parts + 1] = Language.Text("武器", "Weapon")
    end
    if Refine.Supports(code, "fixed_armor") then
        local profile = Refine.Get(code)
        local armor = profile.effect
                and profile.effect.waterproof
                and Language.Text("有防水属性的盔甲", "Armor with waterproofness")
            or Language.Text("盔甲", "Armor")
        parts[#parts + 1] = armor
    end
    return table.concat({
        Language.Text("品质：", "Quality: ") .. "「" .. Catalog.OreGrade(tier) .. "」",
        Language.Text("适配：", "Equipment: ") .. table.concat(parts, Language.Text("、", ", ")),
        Language.Text("精炼效果：", "Refinement: ") .. Refine.Describe(code),
    }, "\n")
end

return M
