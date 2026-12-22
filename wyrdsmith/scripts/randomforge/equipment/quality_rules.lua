-- Frozen D27-D29 tables. Runtime values use these explicit decimals, never a fit.
local M = {}
local Language = require("randomforge/language")
local ArmorRules = require("randomforge/equipment/armor_rules")
local Durability = require("randomforge/equipment/durability")
local VitalityRules = require("randomforge/equipment/vitality_rules")
local PlanarRules = require("randomforge/equipment/planar_rules")
local CoverageProfiles = require("randomforge/equipment/coverage_profiles")
local CoverageSpecialRules = require("randomforge/equipment/coverage_special_rules")
local ExtendedSpecialRules = require("randomforge/equipment/coverage_extended_rules")
local MeteorRefineRules = require("randomforge/refinement/slot_rules")
local LighterRules = require("randomforge/equipment/lighter_rules")
local WreathRules = require("randomforge/equipment/wreath_rules")
local crafting_recipe_names = {
    lighter = LighterRules.recipe,
    [WreathRules.prefab] = WreathRules.recipe,
}
M.versions = {
    quality_probability = "quality-probability-1.0",
    quality_multiplier = "simple-weapon-quality-multiplier-1.0",
    strength_probability = "strength-probability-1.0",
    strength_multiplier = "strength-multiplier-1.0",
}
M.qualities = {
    { name = "粗糙", weight = 150, multiplier = 0.6, color = { 0.30, 0.30, 0.32, 1 } },
    { name = "普通", weight = 166, multiplier = 1, color = { 0.85, 0.85, 0.85, 1 } },
    { name = "优良", weight = 300, multiplier = 1.15, color = { 0.25, 0.85, 0.30, 1 } },
    { name = "精良", weight = 144, multiplier = 1.2518, color = { 0.40, 0.80, 1, 1 } },
    { name = "稀有", weight = 120, multiplier = 1.4217, color = { 0.20, 0.38, 1, 1 } },
    { name = "史诗", weight = 100, multiplier = 1.7097, color = { 0.72, 0.30, 0.95, 1 } },
    { name = "传说", weight = 18, multiplier = 2.1914, color = { 1, 0.55, 0.12, 1 } },
    { name = "逆天", weight = 2, multiplier = 3, color = { 1, 0.16, 0.16, 1 } },
}
local english_qualities = { "Crude", "Common", "Fine", "Superior", "Rare", "Epic", "Legendary", "Transcendent" }

function M.QualityName(quality)
    return Language.Text(M.qualities[quality].name, english_qualities[quality])
end
M.quality_weights = { 150, 166, 300, 144, 120, 100, 18, 2 }
M.strength_weights = { 500, 560, 725, 950, 1175, 1340, 1400, 1268, 950, 632, 500 }
M.adapters = {
    spear = "weapon",
    armorgrass = "fixed_armor",
    armorwood = "fixed_armor",
    footballhat = "fixed_armor",
    armormarble = "fixed_armor",
}
M.supported = { spear = true, armorgrass = true, armorwood = true, footballhat = true, armormarble = true }
M.no_strength_durability = { hambat = true }
for _, prefab in ipairs({ "hambat", "glasscutter", "nightsword", "boomerang" }) do
    M.adapters[prefab] = "weapon"
    M.supported[prefab] = true
end
M.armor_versions = { armor_conversion = ArmorRules.version, armor_quality_factor = ArmorRules.factor_version }
-- P6-01 explicit item contracts. Candidate variants remain outside this list.
M.composite_version = "crafted-composite-equipment-1.0"
M.composite_supported = {}
M.planar_supported = {}
M.repairable_weapons = { sword_lunarplant = true, voidcloth_scythe = true }
M.overflow_supported = { armormarble = 0.95, armordreadstone = 0.9, dreadstonehat = 0.9 }
for _, prefab in ipairs({
    "armordreadstone",
    "dreadstonehat",
    "armor_lunarplant",
    "lunarplanthat",
    "armor_voidcloth",
    "voidclothhat",
}) do
    M.adapters[prefab] = "fixed_armor"
    M.supported[prefab] = true
    M.planar_supported[prefab] = true
    M.composite_supported[prefab] = true
end
for prefab in pairs(M.repairable_weapons) do
    M.adapters[prefab] = "weapon"
    M.supported[prefab] = true
    M.composite_supported[prefab] = true
end
M.upgrade_version = "equipment-upgrade-identity-1.0"
M.upgrade_only = { armor_lunarplant_husk = true, spear_wathgrithr_lightning_charged = true }
for _, prefab in ipairs({ "armor_lunarplant_husk", "armorwagpunk", "wagpunkhat" }) do
    M.adapters[prefab] = "fixed_armor"
    M.supported[prefab] = true
    M.planar_supported[prefab] = true
    M.composite_supported[prefab] = true
end
M.overflow_supported.armorwagpunk = 0.85
M.overflow_supported.wagpunkhat = 0.85
for _, prefab in ipairs({ "spear_wathgrithr_lightning", "spear_wathgrithr_lightning_charged" }) do
    M.adapters[prefab] = "weapon"
    M.supported[prefab] = true
    M.composite_supported[prefab] = true
end
M.exclusive_version = "crafted-exclusive-traits-1.0"
M.exclusive_supported = { ruinshat = true, wathgrithr_shield = true }
M.adapters.ruinshat = "fixed_armor"
M.adapters.wathgrithr_shield = "hybrid"
M.supported.ruinshat = true
M.supported.wathgrithr_shield = true
M.composite_supported.ruinshat = true
M.composite_supported.wathgrithr_shield = true
-- Temporary full absorption never changes the ordinary baseline HP source.
M.overflow_static = { ruinshat = 0.9, wathgrithr_shield = 0.85 }
M.overflow_supported.ruinshat = 0.9
M.overflow_supported.wathgrithr_shield = 0.85
M.coverage_version = "crafted-combat-specials-1.0"
M.coverage_profiles = CoverageProfiles
for prefab, profile in pairs(CoverageProfiles) do
    M.adapters[prefab] = profile.adapter
    M.supported[prefab] = true
    if profile.planar then
        M.planar_supported[prefab] = true
    end
    if profile.overflow then
        M.overflow_supported[prefab] = profile.overflow
    end
    if profile.repairable then
        M.repairable_weapons[prefab] = true
        M.composite_supported[prefab] = true
    end
end
function M.HasCoverageSpecial(prefab)
    return CoverageSpecialRules.Profile(prefab) ~= nil or ExtendedSpecialRules.Profile(prefab) ~= nil
end
M.ruleset = 2
local function base_ruleset(record)
    if record and record.versions and record.versions.exclusive_traits then
        return record.adapter == "hybrid" and 7 or 6
    end
    if record and record.versions and record.versions.planar_defense then
        return record.versions.overflow_health and 5 or 4
    end
    if record and record.versions and record.versions.overflow_health then
        return 3
    end
    return Durability.Enabled(record) and 2 or 1
end
function M.Ruleset(record)
    local base = base_ruleset(record)
    return record and record.versions and record.versions.coverage_specials and base + 8 or base
end
function M.IsKnownRuleset(code)
    return type(code) == "number" and code == math.floor(code) and (code >= 1 and code <= 7 or code >= 9 and code <= 15)
end

function M.Adapter(prefab)
    return M.adapters[prefab]
end

local function integer(x, lo, hi)
    return type(x) == "number" and x >= lo and x <= hi and x == math.floor(x)
end
function M.IsValid(q, s)
    return integer(q, 1, 8) and integer(s, 0, 10)
end
function M.Multiplier(q, s)
    assert(M.IsValid(q, s), "invalid quality/strength")
    return M.qualities[q].multiplier * (1 + 0.05 * s)
end
function M.PlanarMultiplier(q, s)
    assert(M.IsValid(q, s), "invalid quality/strength")
    return PlanarRules.Multiplier(M.qualities[q].multiplier, s)
end
function M.Pick(weights, unit)
    assert(type(unit) == "number" and unit >= 0 and unit < 1, "sample must be in [0,1)")
    local total = 0
    for _, w in ipairs(weights) do
        assert(type(w) == "number" and w >= 0 and w < math.huge, "invalid weight")
        total = total + w
    end
    assert(total > 0 and total < math.huge, "empty or invalid distribution")
    local cumulative = 0
    for i, w in ipairs(weights) do
        cumulative = cumulative + w
        -- Comparing in unit space keeps an explicitly supplied boundary such
        -- as 0.1785 on its upper bucket; multiplying it by total may round down.
        if unit < cumulative / total then
            return i
        end
    end
    error("distribution did not cover valid sample")
end
function M.Roll(rng)
    if rng ~= nil then
        local q = M.Pick(M.quality_weights, rng())
        local s = M.Pick(M.strength_weights, rng()) - 1
        return q, s
    end
    -- Integer draws avoid Lua 5.1's occasionally inclusive unit endpoint.
    local q = M.Pick(M.quality_weights, (math.random(1000) - 0.5) / 1000)
    local s = M.Pick(M.strength_weights, (math.random(10000) - 0.5) / 10000) - 1
    return q, s
end
function M.Encode(q, s)
    assert(M.IsValid(q, s), "invalid identity")
    return 1 + (q - 1) * 11 + s
end
function M.Decode(code)
    if not integer(code, 1, 88) then
        return nil
    end
    return math.floor((code - 1) / 11) + 1, (code - 1) % 11
end
function M.Copy(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do
        copy[M.Copy(k, seen)] = M.Copy(v, seen)
    end
    return copy
end
function M.IsKnownVersions(record)
    if type(record) ~= "table" or type(record.versions) ~= "table" then
        return false
    end
    for k, v in pairs(M.versions) do
        if record.versions[k] ~= v then
            return false
        end
    end
    if record.versions.strength_durability ~= nil and record.versions.strength_durability ~= Durability.version then
        return false
    end
    if
        record.versions.reforge_durability ~= nil
        and not Durability.IsReforgeVersion(record.versions.reforge_durability)
    then
        return false
    end
    if record.versions.overflow_health ~= nil and record.versions.overflow_health ~= VitalityRules.version then
        return false
    end
    if record.versions.planar_defense ~= nil and record.versions.planar_defense ~= PlanarRules.version then
        return false
    end
    if record.versions.composite_equipment ~= nil and record.versions.composite_equipment ~= M.composite_version then
        return false
    end
    if record.versions.identity_upgrade ~= nil and record.versions.identity_upgrade ~= M.upgrade_version then
        return false
    end
    if record.versions.exclusive_traits ~= nil and record.versions.exclusive_traits ~= M.exclusive_version then
        return false
    end
    if record.versions.coverage_specials ~= nil and record.versions.coverage_specials ~= M.coverage_version then
        return false
    end
    if record.adapter == "fixed_armor" or record.adapter == "hybrid" then
        for k, v in pairs(M.armor_versions) do
            if record.versions[k] ~= v then
                return false
            end
        end
    end
    return true
end
function M.ValidateRecord(record, prefab)
    if type(record) ~= "table" then
        return false, "non-table identity"
    end
    if record.schema ~= 1 then
        return false, "unknown schema"
    end
    if not M.IsValid(record.quality, record.strength) then
        return false, "invalid identity"
    end
    if record.source ~= "crafting" then
        return false, "unknown source"
    end
    if
        record.terminal_forge ~= nil
        and (record.terminal_forge ~= true or record.quality ~= 8 or record.strength ~= 10 or record.ledger_id ~= nil)
    then
        return false, "invalid terminal forge identity"
    end
    if record.ledger_checked ~= nil and type(record.ledger_checked) ~= "boolean" then
        return false, "invalid forge ledger check"
    end
    if record.ledger_id ~= nil or record.ledger_day ~= nil then
        if
            type(record.ledger_id) ~= "string"
            or #record.ledger_id > 72
            or record.ledger_id:match("^[%w_%-]+$") == nil
            or not integer(record.ledger_day, 1, 2147483647)
        then
            return false, "invalid forge ledger identity"
        end
    end
    if not M.IsKnownVersions(record) then
        return false, "unknown rules"
    end
    if record.versions.composite_equipment ~= nil and prefab ~= nil and not M.composite_supported[prefab] then
        return false, "composite prefab not enabled"
    end
    if record.versions.exclusive_traits ~= nil and prefab ~= nil and not M.exclusive_supported[prefab] then
        return false, "exclusive prefab not enabled"
    end
    if record.versions.coverage_specials ~= nil and prefab ~= nil and not M.HasCoverageSpecial(prefab) then
        return false, "coverage special prefab not enabled"
    end
    if record.versions.reforge_durability ~= nil then
        if not Durability.ValidReforgeCount(record.reforges) then
            return false, "invalid reforge count"
        end
    elseif record.reforges ~= nil then
        return false, "missing reforge rule"
    end
    if
        record.reforge_legacy_count ~= nil
        and (
            record.versions.reforge_durability ~= Durability.reforge_version
            or not Durability.ValidReforgeCount(record.reforge_legacy_count)
            or record.reforge_legacy_count >= record.reforges
        )
    then
        return false, "invalid legacy reforge growth baseline"
    end
    if Durability.TracksProgress(record, prefab) and not Durability.ValidProgress(record.durability) then
        return false, "invalid durability progress"
    end
    local kind = record.adapter or "weapon" -- P1 schema1 records remain valid.
    if record.versions.planar_defense ~= nil then
        if kind ~= "fixed_armor" or not Durability.Enabled(record) then
            return false, "planar capability mismatch"
        end
        if prefab ~= nil and not M.planar_supported[prefab] then
            return false, "planar prefab not enabled"
        end
    end
    if kind ~= "weapon" and kind ~= "fixed_armor" and kind ~= "hybrid" then
        return false, "unknown adapter"
    end
    if prefab ~= nil and M.Adapter(prefab) ~= kind then
        return false, "adapter mismatch"
    end
    if not MeteorRefineRules.ValidateSlots(record, kind) then
        return false, "invalid meteor refinement"
    end
    return true
end
function M.NewRecord(q, s, prefab)
    assert(M.IsValid(q, s), "invalid identity")
    local kind = M.Adapter(prefab or "spear")
    assert(kind ~= nil, "unsupported prefab")
    local record = { schema = 1, quality = q, strength = s, source = "crafting", versions = M.Copy(M.versions) }
    -- Spoilage is not finite-use durability. Hambat retains vanilla perish time.
    if
        not M.no_strength_durability[prefab]
        and not (CoverageProfiles[prefab] and CoverageProfiles[prefab].durability == false)
    then
        record.versions.strength_durability = Durability.version
        record.durability = { schema = 1, percent = 1 }
    end
    if kind == "fixed_armor" or kind == "hybrid" then
        record.adapter = kind
        for k, v in pairs(M.armor_versions) do
            record.versions[k] = v
        end
    end
    if M.overflow_supported[prefab] then
        record.versions.overflow_health = VitalityRules.version
    end
    if M.composite_supported[prefab] then
        record.versions.composite_equipment = M.composite_version
    end
    if M.exclusive_supported[prefab] then
        record.versions.exclusive_traits = M.exclusive_version
    end
    if M.HasCoverageSpecial(prefab) then
        record.versions.coverage_specials = M.coverage_version
    end
    if M.planar_supported[prefab] then
        assert(kind == "fixed_armor", "planar armor profile requires fixed_armor adapter")
        record.versions.planar_defense = PlanarRules.version
    end
    return record
end
function M.CraftingRecipeName(prefab)
    return crafting_recipe_names[prefab] or prefab
end

function M.IsCraft(item, recipe)
    -- Quantity fields (numtogive and override_numtogive_fn) are intentionally
    -- not part of this decision: the native DoBuild chain emits one builditem
    -- for the first product and spawns the rest directly. Those extra entities
    -- are assigned by randomforge/crafting/crafting at the audited SpawnPrefab boundary.
    local prefab = item ~= nil and item.prefab or nil
    return prefab ~= nil
        and not M.upgrade_only[item.prefab]
        and M.Adapter(item.prefab) ~= nil
        and type(recipe) == "table"
        and recipe.name == M.CraftingRecipeName(prefab)
        and recipe.product == prefab
        and not recipe.manufactured
        and not recipe.is_deconstruction_recipe
end
function M.StrengthColor(s)
    if s == 10 then
        return { 1, 0.85, 0.15, 1 }
    end
    if s ~= nil and s >= 6 then
        return { 0.15, 0.85, 0.85, 1 }
    end
    return { 0.95, 0.18, 0.18, 1 }
end
function M.Describe(q, s, prefab, ruleset)
    assert(M.IsValid(q, s))
    local coverage_special = ruleset and ruleset >= 9 and ruleset <= 15
    if coverage_special then
        ruleset = ruleset - 8
    end
    local isarmor = M.Adapter(prefab) == "fixed_armor" or M.Adapter(prefab) == "hybrid"
    local label = isarmor and "普通护甲效能" or "普通武器伤害"
    local text = string.format(
        "品质：%s  |  强度：%d/10\n%s：品质 ×%.4f · 强度 ×%.2f · 合计 ×%.4f",
        M.qualities[q].name,
        s,
        label,
        M.qualities[q].multiplier,
        1 + 0.05 * s,
        M.Multiplier(q, s)
    )
    if ruleset and ruleset >= 2 then
        text = text .. string.format("\n强度耐久：×%.2f", Durability.Multiplier(s))
    end
    if prefab == "hambat" then
        text = text .. "\n伤害随原生新鲜度更新；腐败时间保持原版"
    end
    if ruleset == 4 or ruleset == 5 then
        text = text
            .. string.format(
                "\n基础位面防御：品质 ×%.4f · 强度 ×%.3f · 合计 ×%.4f",
                PlanarRules.QualityMultiplier(M.qualities[q].multiplier),
                PlanarRules.StrengthMultiplier(s),
                M.PlanarMultiplier(q, s)
            )
    end
    if M.overflow_supported[prefab] and (ruleset == 3 or ruleset == 5 or ruleset == 6 or ruleset == 7) then
        text = text
            .. string.format(
                "\n穿戴最大生命：+%.1f%%（不直接回血）",
                VitalityRules.Fraction(M.overflow_supported[prefab], M.Multiplier(q, s)) * 100
            )
    end
    if M.repairable_weapons[prefab] then
        text = text .. "\n位面攻击与套装效果保持原版；修复保留品质与强度"
    end
    if ruleset == 6 or ruleset == 7 then
        local Traits = require("randomforge/equipment/trait_rules")
        if prefab == "ruinshat" then
            local perhit, cap = Traits.Glow(q)
            text = text
                .. string.format(
                    "\n晶辉回响：每次护盾普通挡伤抵扣%.2f秒冷却，本轮最多%.2f秒",
                    perhit,
                    cap
                )
        elseif prefab == "wathgrithr_shield" then
            local ratio, cap = Traits.Echo(q)
            text = text
                .. string.format(
                    "\n普通攻击伤害：×%.4f\n破阵回震：招架伤害的%.0f%%，次要目标每个上限%.0f；不重复乘伤害倍率",
                    M.Multiplier(q, s),
                    ratio * 100,
                    cap
                )
        end
    end
    if coverage_special then
        local p = CoverageSpecialRules.Profile(prefab) or ExtendedSpecialRules.Profile(prefab)
        if p ~= nil then
            text = text .. "\n" .. p.name .. "：" .. (p.description or p.cn or "品质特色")
        end
    end
    return isarmor and (text .. "\n普通护甲按曲线换算，同层取高，上限95%") or text
end
return M
