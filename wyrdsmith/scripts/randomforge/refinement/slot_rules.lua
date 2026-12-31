local Catalog = require("randomforge/meteors/catalog")
local Language = require("randomforge/language")

local M = {
    Window = 4,
    Radius = 3,
    Hits = 3,
}

local profiles = {
    { family = "dragonfly", quality = 1, ratio = 0.15, targets = 2 },
    { family = "dragonfly", quality = 2, ratio = 0.30, targets = 3 },
    { family = "dragonfly", quality = 3, ratio = 0.60, targets = 4 },
    { family = "oasis", quality = 1, insulation = 10, fire_scale = 0.95 },
    { family = "oasis", quality = 2, insulation = 20, fire_scale = 0.90 },
    { family = "oasis", quality = 3, insulation = 30, fire_scale = 0.85 },
    { family = "mosaic", quality = 1, damage_bonus = 5 },
    { family = "mosaic", quality = 2, damage_bonus = 10 },
    { family = "mosaic", quality = 3, damage_bonus = 20 },
    { family = "lunar", quality = 1, planar = "planardamage", share = 0.1 },
    { family = "lunar", quality = 2, planar = "planardamage", share = 0.2 },
    { family = "lunar", quality = 3, planar = "planardamage", share = 0.5 },
    { family = "rocky", quality = 1, planar = "planardefense", share = 0.1 },
    { family = "rocky", quality = 2, planar = "planardefense", share = 0.2 },
    { family = "rocky", quality = 3, planar = "planardefense", share = 0.5 },
}
local equipped_effects = {
    { family = "savanna", label = "移动速度 +%d%%", en = "Movement speed +%d%%", values = { 5, 10, 15 } },
    {
        family = "grass",
        label = "食物与药物回血 +%d%%",
        en = "Food and medicine healing +%d%%",
        values = { 5, 10, 15 },
    },
    {
        family = "birch",
        label = "负理智光环消耗 −%d%%",
        en = "Negative sanity aura drain −%d%%",
        values = { 5, 10, 15 },
    },
    {
        family = "forest",
        label = "护甲挡伤磨损 −%d%%",
        en = "Armor damage wear −%d%%",
        values = { 5, 10, 15 },
        armor_only = true,
    },
    {
        family = "marsh",
        label = "防水率 +%d 个百分点",
        en = "Waterproofing +%d percentage points",
        values = { 3, 6, 10 },
        armor_only = true,
        waterproof = true,
    },
}
-- Append in save-code order.
for _, effect in ipairs(equipped_effects) do
    for quality, percent in ipairs(effect.values) do
        profiles[#profiles + 1] = { family = effect.family, quality = quality, percent = percent, effect = effect }
    end
end
local ore_codes = {}
M.slot_fields = { "meteor_refine", "meteor_refine2", "meteor_refine3" }
M.recipes = {
    [2] = { 3, 0, "rf_slot_crystal_2", "紫晶体" },
    [3] = { 6, 3, "rf_slot_crystal_3", "橙金晶体" },
}
-- The menu label uses the same quantities as the server-side debit.
for _, recipe in pairs(M.recipes) do
    local common, rare = recipe[1], recipe[2]
    local label = string.format("%s · %d 凡品", recipe[4], common)
    if rare > 0 then
        label = label .. string.format(" + %d 珍品", rare)
    end
    recipe[4] = label
end

for code, profile in ipairs(profiles) do
    profile.ore = Catalog.OrePrefab(profile.family, profile.quality)
    profile.name = Catalog.Families[profile.family][2][profile.quality]
    ore_codes[profile.ore] = code
end

function M.Get(code)
    return profiles[code]
end

function M.ForOre(prefab)
    return ore_codes[prefab]
end

function M.CrystalSlot(prefab)
    for slot = 2, 3 do
        if M.recipes[slot][3] == prefab then
            return slot
        end
    end
end

function M.Find(record, family)
    if record == nil then
        return
    end
    for _, field in ipairs(M.slot_fields) do
        local code = record[field]
        local profile = M.Get(code)
        if profile ~= nil and profile.family == family then
            return code, profile
        end
    end
end

function M.ValidateSlots(record, adapter)
    local count = record.meteor_slots
    if count == nil then
        count = 1
    end
    if count ~= 1 and count ~= 2 and count ~= 3 then
        return false
    end
    local families = {}
    for slot, field in ipairs(M.slot_fields) do
        local code = record[field]
        if code ~= nil then
            if slot > count or not M.Supports(code, adapter) then
                return false
            end
            local family = M.Get(code).family
            if families[family] then
                return false
            end
            families[family] = true
        end
    end
    return true
end

function M.DamageMultiplier(code)
    local profile = M.Get(code)
    return profile ~= nil and profile.damage_bonus ~= nil and 1 + profile.damage_bonus / 100 or 1
end

function M.Supports(code, adapter)
    local profile = M.Get(code)
    if profile == nil then
        return false
    end
    if profile.effect ~= nil then
        return adapter == "fixed_armor"
            or adapter == "hybrid"
            or (adapter == "weapon" and not profile.effect.armor_only)
    end
    local armor = profile.insulation ~= nil or profile.planar == "planardefense"
    return adapter == "hybrid" or adapter == (armor and "fixed_armor" or "weapon")
end

function M.PlanarBonus(code)
    local profile = M.Get(code)
    if profile == nil or profile.planar == nil then
        return
    end
    local key = profile.planar == "planardamage" and "SWORD_LUNARPLANT_PLANAR_DAMAGE" or "ARMOR_LUNARPLANT_PLANAR_DEF"
    return profile.planar, TUNING[key] * profile.share
end

function M.CanRefine(adapter, current, next_code)
    if not M.Supports(next_code, adapter) then
        return false
    end
    if current == nil or current == 0 then
        return true
    end
    local old, new = M.Get(current), M.Get(next_code)
    return old ~= nil and old.family == new.family and new.quality > old.quality
end

function M.Describe(code)
    local profile = M.Get(code)
    if profile == nil then
        return nil
    end
    if profile.ratio ~= nil then
        return string.format(
            Language.Text(
                "余焰溅射 · 每个额外目标 %.0f%% · 最多 %d 个\n脱战 %d 秒或直击击杀刷新首刀 · %d 秒内同目标 %d 击可再触发",
                "Ember splash · %.0f%% per extra target · up to %d\nOpener after %ds out of combat or on direct kill · within %ds, %d hits on one target also trigger a splash"
            ),
            profile.ratio * 100,
            profile.targets,
            M.Window,
            M.Window,
            M.Hits
        )
    end
    if profile.damage_bonus ~= nil then
        return string.format(Language.Text("普通伤害 +%d%%", "Normal damage +%d%%"), profile.damage_bonus)
    end
    if profile.effect ~= nil then
        return string.format(Language.Text(profile.effect.label, profile.effect.en), profile.percent)
    end
    local channel, bonus = M.PlanarBonus(code)
    if channel ~= nil then
        local label = channel == "planardamage" and Language.Text("位面伤害", "Planar damage")
            or Language.Text("位面防护", "Planar defense")
        return string.format("%s +%g", label, bonus)
    end
    return string.format(
        Language.Text("夏季隔热 +%d · 火焰伤害 −%.0f%%", "Summer insulation +%d · Fire damage −%.0f%%"),
        profile.insulation,
        (1 - profile.fire_scale) * 100
    )
end

return M
