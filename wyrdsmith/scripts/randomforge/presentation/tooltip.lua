-- D82 native line tooltip formatter.
--
-- This module is pure: no widgets, no engine calls, no display-state reads.
-- It receives the already-sampled values and history and returns one block of
-- text.  The native Hoverer/ItemTile keep their own name, action hint, font,
-- colour, scale, follow behaviour and positions; this block is only inserted
-- into that native text.
local Rules = require("randomforge/equipment/quality_rules")
local Special = require("randomforge/equipment/coverage_special_rules")
local Extended = require("randomforge/equipment/coverage_extended_rules")
local Endgame = require("randomforge/presentation/endgame_set_tooltip")
local WreathRules = require("randomforge/equipment/wreath_rules")
local BorrowedTimeRules = require("randomforge/equipment/borrowed_time_rules")
local LighterRules = require("randomforge/equipment/lighter_rules")
local Catalog = require("randomforge/history/boss_catalog")
local Language = require("randomforge/language")
local Reforge = require("randomforge/refinement/reforge")
local text_for = Language.Text

local M = {}

-- D82 exact titles. Keep these as data so tests and callers share one source.
M.TITLES = {
    power = "威力",
    power_multiplier = "威力倍率",
    mitigation = "减伤",
    protection = "防护效能",
    planar = "位面防御",
    forger = "铸造者",
    forged_day = "铸造时日",
    kills = "猎迹",
    history_unavailable = "履历 暂不可用",
    not_recorded = "未记录",
    none = "暂无",
}

local english_titles = {
    power = "Damage",
    power_multiplier = "Damage Multiplier",
    mitigation = "Damage Reduction",
    protection = "Armor Multiplier",
    planar = "Planar Defense",
    forger = "Forged by",
    forged_day = "Forged on",
    kills = "Boss Kills",
    history_unavailable = "History unavailable",
    not_recorded = "Not recorded",
    none = "None yet",
}

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function trim_number(v, digits)
    if not finite(v) then
        return nil
    end
    local s = string.format("%." .. digits .. "f", v)
    if s:find("%.") then
        s = s:gsub("0+$", ""):gsub("%.$", "")
    end
    if s == "-0" then
        s = "0"
    end
    return s
end

function M.FormatNumber(v, digits)
    return trim_number(v, digits or 1)
end

function M.FormatDamage(v)
    return trim_number(v, 1)
end

-- Absorption is a ratio: values outside 0..1 are invalid data, not 150%.
function M.FormatPercent(v)
    if not finite(v) or v < 0 or v > 1 then
        return nil
    end
    local s = trim_number(v * 100, 1)
    return s and (s .. "%") or nil
end

function M.FormatMultiplier(v)
    local s = trim_number(v, 2)
    return s and ("×" .. s) or nil
end

local function percent(v)
    return string.format("%g%%", v * 100)
end

-- Quality-only trait sentence. Reused from the historical text tooltip; it
-- never adds a second strength multiplier and never invents a trait.
function M.Feature(q, prefab, code)
    if prefab == "lighter" then
        return text_for(
            "薇洛 · 攻击叠加灼烧，亲和改变攻击效果",
            "Willow · Stack burns with hits. Affinity changes attacks."
        )
    end
    if prefab == BorrowedTimeRules.prefab then
        local economy = code ~= nil and code >= 9 and code <= 15 and Special.Economy(q) or 0
        local fuel = M.FormatNumber(economy * 100, 1) .. "%"
        return string.format(
            text_for(
                "借来的时间\n攻击燃料消耗减少 %s\n老年手持有燃料的警钟，敌方直击预计达 %g 岁时触发\n最多暂缓 %g 年老化 · %g 秒",
                "Borrowed Time\nAttack Fuel Saved %s\nWield while old and fueled. Enemy hits reaching age %g trigger it\nDefer up to %g years of aging for %g s"
            ),
            fuel,
            BorrowedTimeRules.trigger_age,
            BorrowedTimeRules.capacity[q],
            BorrowedTimeRules.window[q]
        )
    end
    local workshop = require("randomforge/compat/workshop_specials").Describe(prefab, q)
    if workshop then
        return workshop
    end
    if code == 6 and prefab == "ruinshat" then
        local each, cap = require("randomforge/equipment/trait_rules").Glow(q)
        return each > 0 and string.format("晶辉回响：挡伤抵扣冷却 %g秒/次，最多%g秒", each, cap) or nil
    elseif code == 7 and prefab == "wathgrithr_shield" then
        local ratio, cap = require("randomforge/equipment/trait_rules").Echo(q)
        return ratio > 0 and string.format("破阵回震：招架伤害的%s，单目标上限%g", percent(ratio), cap)
            or nil
    end
    if not code or code < 9 or code > 15 or q <= 2 then
        return nil
    end
    local p = Special.Profile(prefab) or Extended.Profile(prefab)
    if not p then
        return nil
    end
    if p.kind == "endgame_set" then
        return Endgame.Describe(prefab, p.description)
    end
    local b, e, l = Special.Bonus(q), Special.Economy(q), Special.Range(q)
    local text = {
        summon_echo = "影触手伤害 +" .. percent(b),
        lifesteal_echo = "吸血回复 +" .. percent(b),
        range_extend = string.format("攻击与命中距离 +%g", l),
        wet_electric = "湿目标电击系数 +" .. percent(b),
        attack_wear_thrift = "成长后战斗磨损 -" .. percent(e),
        spell_wear_thrift = "施法磨损 -" .. percent(e),
        conditional_wear_thrift = "对原生加伤目标攻击磨损 -" .. percent(e),
        dapper_negative = "持有理智损耗 -" .. percent(e),
        dapper_positive = "持有理智回复 +" .. percent(b),
        sanity_thrift = "受击理智损耗 -" .. percent(e),
        resist_wear_thrift = "抵抗落石时磨损 -" .. percent(e),
        waterproof_extend = "本件剩余透水 -" .. percent(b),
        stationary_armor = "静止时护甲磨损 -" .. percent(e),
        insanity_armor = "常规理智模式护甲磨损 -" .. percent(e),
        wag_armor = "目标追踪时护甲磨损 -" .. percent(e),
        lunge_cooldown = "冲刺冷却 -" .. percent(e),
        nabbag_wear = "非空档近战磨损 -" .. percent(e),
        freshness_damage = string.format("失鲜时追加伤害，上限%g", 59.5 * b),
        thorn_echo = string.format(
            "荆棘触发追加回刺 %g，3秒冷却",
            (TUNING and TUNING.ARMORBRAMBLE_DMG or 22.6666666667) * b
        ),
        fire_echo = string.format("点燃反击追加灼击 %g，3秒冷却", 10 * b),
    }
    return p.name .. "：" .. (text[p.kind] or "品质特色增强")
end

local function has_flag(flags, bit)
    return math.floor((flags or 0) / bit) % 2 == 1
end

local function valid_quality(q, s)
    return Rules.qualities[q] ~= nil and type(s) == "number" and s >= 0 and s <= 10 and s == math.floor(s)
end

local function quality_line(q, s)
    return string.format(text_for("%s · 强度 %d/10", "%s · Strength %d/10"), Rules.QualityName(q), s)
end

local function boss_name(id)
    local ok, name = pcall(Catalog.Name, id)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

local function boss_entries(history)
    local entries = {}
    local bosses = history and history.bosses
    if type(bosses) ~= "table" then
        return entries
    end
    for id, count in pairs(bosses) do
        if type(id) == "string" and finite(count) and count >= 1 then
            entries[#entries + 1] = {
                id = id,
                name = boss_name(id) or text_for("未知首领", "Unknown Boss"),
                count = count,
            }
        end
    end
    table.sort(entries, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.id < b.id
    end)
    return entries
end

local function boss_lines(history)
    local titles = text_for(M.TITLES, english_titles)
    local entries = boss_entries(history)
    local complete = history and history.complete == true
    if #entries == 0 then
        if complete then
            return { titles.kills .. " " .. titles.none }
        end
        return { titles.kills .. " " .. titles.not_recorded }
    end
    local prefix = titles.kills .. (complete and " " or text_for("（仅已记录） ", " (recorded only) "))
    local lines = {}
    for index = 1, #entries, 3 do
        local row = {}
        for j = index, math.min(index + 2, #entries) do
            local entry = entries[j]
            row[#row + 1] = entry.name .. " ×" .. trim_number(entry.count, 0)
        end
        lines[#lines + 1] = (index == 1 and prefix or "  ") .. table.concat(row, text_for("、", ", "))
    end
    return lines
end

local function append_wreath_effects(lines, q, s, context)
    local bonuses = WreathRules.bonuses[q]
    if bonuses.sanity > 0 then
        lines[#lines + 1] =
            string.format(text_for("佩戴时回理智 +%s", "Sanity Gain While Worn +%s"), percent(bonuses.sanity))
    end
    if context == nil then
        return
    end
    if bonuses.elixir > 0 then
        lines[#lines + 1] = string.format(
            text_for("夜视和抗减速灵药时长 +%s", "Night Vision and Vigor Elixir Duration +%s"),
            percent(bonuses.elixir)
        )
    end
    if bonuses.health > 0 then
        lines[#lines + 1] = string.format(
            text_for("阿比盖尔：最大生命 +%s", "Abigail: Max Health +%s"),
            percent(bonuses.health)
        )
    end
    if context == "shadow" then
        if bonuses.shadow_damage > 0 then
            lines[#lines + 1] = string.format(
                text_for("暗影亲和：普攻 +%s", "Shadow affinity: Attack +%s"),
                percent(bonuses.shadow_damage)
            )
        end
        local reduction = WreathRules.DamageReduction(q, s)
        if reduction > 0 then
            lines[#lines + 1] = text_for("暗影亲和减伤 ", "Shadow Affinity Damage Reduction ")
                .. percent(reduction)
        end
    elseif context == "lunar" and bonuses.lunar_damage > 0 then
        lines[#lines + 1] = string.format(
            text_for(
                "月亮亲和：位面伤害 +%d · 位面防御 +%d",
                "Lunar affinity: Planar Damage +%d · Planar Defense +%d"
            ),
            bonuses.lunar_damage,
            bonuses.lunar_defense
        )
        lines[#lines + 1] = string.format(
            text_for(
                "月亮印记：易伤 +%s · 队伍位伤 +%s",
                "Lunar mark: Vulnerability +%s · Team planar +%s"
            ),
            percent(bonuses.lunar_vulnerability),
            string.format("%g", bonuses.lunar_team_planar)
        )
    end
end

-- Build the expanded history block. status is the HistoryState.Read status:
-- "known", "unknown" or "unavailable".  Unknown/partial records never claim
-- "暂无": a partial record states "仅已记录" and an unavailable one says so.
function M.HistoryLines(prefab, q, s, code, history, status, inactive, paired_line)
    local titles = text_for(M.TITLES, english_titles)
    local lines = {}
    local feature = not inactive and M.Feature(q, prefab, code) or nil
    if feature ~= nil then
        lines[#lines + 1] = feature
        if paired_line ~= nil then
            lines[#lines + 1] = paired_line
        end
    end
    local adapter = Rules.Adapter(prefab)
    local is_weapon = adapter == "weapon" or adapter == "hybrid"

    if status == "terminal" then
        if is_weapon and history ~= nil then
            for _, line in ipairs(boss_lines(history)) do
                lines[#lines + 1] = line
            end
        end
        return lines
    end

    if status == "unavailable" then
        lines[#lines + 1] = titles.history_unavailable
        return lines
    end

    if status ~= "known" or type(history) ~= "table" then
        lines[#lines + 1] = titles.forger .. " " .. titles.not_recorded
        lines[#lines + 1] = titles.forged_day .. " " .. titles.not_recorded
        if is_weapon then
            lines[#lines + 1] = titles.kills .. " " .. titles.not_recorded
        end
        return lines
    end

    local forger = history.forger
    if type(forger) == "string" and forger ~= "" then
        lines[#lines + 1] = titles.forger .. " " .. forger
    else
        lines[#lines + 1] = titles.forger .. " " .. titles.not_recorded
    end

    local day = history.day
    if finite(day) and day >= 1 and day == math.floor(day) then
        lines[#lines + 1] = titles.forged_day
            .. string.format(text_for(" 原世界第%d天", " Day %d of the original world"), day)
    else
        lines[#lines + 1] = titles.forged_day .. " " .. titles.not_recorded
    end

    if is_weapon then
        local row_history = {
            bosses = history.bosses,
            complete = history.complete == true,
        }
        for _, line in ipairs(boss_lines(row_history)) do
            lines[#lines + 1] = line
        end
    end
    return lines
end

local function reforge_line(prefab, count, is_equipment)
    local durability = require("randomforge/equipment/durability")
    local maximum = durability.max_reforges
    local growth = durability.HasReforgeGrowth(prefab)
    local label = growth and text_for("复铸成长 %d/%d", "Reforges %d/%d")
        or text_for("复铸记录 %d/%d", "Reforges %d/%d")
    local kind = is_equipment and count == maximum and durability.ReforgeMendingKind(prefab)
    local recovery = ""
    if kind == "fueled" then
        recovery = text_for(" · 脱战恢复燃料", " · Refuels outside combat")
    elseif kind == "perishable" then
        recovery = text_for(" · 脱战恢复保鲜", " · Refreshes outside combat")
    elseif kind then
        recovery = text_for(" · 脱战恢复耐久", " · Repairs outside combat")
    end
    return string.format(label, count, maximum) .. recovery
end

-- values is the DisplayState sample: { flags, damage, absorption, planar }.
-- Only flagged, finite values are printed; a missing getter omits the line
-- instead of fabricating 0 or a dash.
function M.Format(item, q, s, values, history, status, expanded, code, reforges, can_reforge, controller, context)
    if item == nil or not valid_quality(q, s) then
        return ""
    end
    if item._rf_remnant_source ~= nil then
        local prefab = item._rf_remnant_source:value()
        if not Rules.supported[prefab] then
            return ""
        end
        local name = STRINGS.NAMES[string.upper(prefab)] or prefab
        local lines = {
            quality_line(q, s),
            text_for("原装备 ", "Original Gear ") .. name,
        }
        if controller then
            lines[#lines + 1] =
                text_for("靠近炼金引擎后选择「复铸」", "Select Reforge near an Alchemy Engine")
        else
            lines[#lines + 1] =
                text_for("炼金引擎旁右键物品栏玉佩", "Right-click the remnant near an Alchemy Engine")
            lines[#lines + 1] = text_for("或拿起玉佩左键点击引擎", "Or hold it and left-click the Engine")
        end
        lines[#lines + 1] = Reforge.CostText(reforges)
        if expanded then
            lines[#lines + 1] = reforge_line(prefab, reforges or 0, false)
        end
        if expanded and Reforge.GemCost(reforges) > 0 then
            lines[#lines + 1] =
                text_for("借彩虹宝石引来月光。", "An Iridescent Gem draws down the moonlight.")
            lines[#lines + 1] = text_for(
                "可拆解唤月者魔杖取得彩虹宝石。",
                "Deconstruct a Moon Caller's Staff to recover an Iridescent Gem."
            )
            for _, line in ipairs(M.HistoryLines(prefab, q, s, nil, history, status)) do
                lines[#lines + 1] = line
            end
        end
        return table.concat(lines, "\n")
    end
    local adapter = Rules.Adapter(item.prefab)
    if adapter == nil then
        return ""
    end

    local lines = { quality_line(q, s) }
    local titles = text_for(M.TITLES, english_titles)
    local flags = type(values) == "table" and type(values.flags) == "number" and values.flags or 0
    local multiplier = M.FormatMultiplier(Rules.Multiplier(q, s))

    local is_weapon = adapter == "weapon" or adapter == "hybrid"
    local is_armor = adapter == "fixed_armor" or adapter == "hybrid"

    local empty_lighter = item.prefab == "lighter" and item.HasTag ~= nil and item:HasTag("fueldepleted")
    if empty_lighter then
        lines[#lines + 1] = titles.power .. " " .. M.FormatDamage(LighterRules.empty_damage)
        lines[#lines + 1] = text_for("燃料耗尽 · 强化停用", "Out of fuel · Bonuses inactive")
    elseif is_weapon then
        if has_flag(flags, 1) and finite(values.damage) and values.damage >= 0 then
            local damage = M.FormatDamage(values.damage)
            if damage ~= nil then
                lines[#lines + 1] = titles.power .. " " .. damage
            end
        end
        if multiplier ~= nil then
            lines[#lines + 1] = titles.power_multiplier .. " " .. multiplier
        end
    end

    if is_armor then
        if has_flag(flags, 2) then
            local mitigation = M.FormatPercent(values and values.absorption)
            if mitigation ~= nil then
                lines[#lines + 1] = titles.mitigation .. " " .. mitigation
            end
        end
        if multiplier ~= nil then
            lines[#lines + 1] = titles.protection .. " " .. multiplier
        end
    end

    if not empty_lighter and has_flag(flags, 4) and finite(values.planar) and values.planar > 0 then
        local planar = trim_number(values.planar, 1)
        if planar ~= nil then
            lines[#lines + 1] = titles.planar .. " " .. planar
        end
    end

    if expanded then
        if reforges ~= nil then
            lines[#lines + 1] = reforge_line(item.prefab, reforges, true)
        end
        if can_reforge then
            lines[#lines + 1] = controller and text_for("复铸地点 · 炼金引擎", "Reforge at an Alchemy Engine")
                or text_for("拿起装备左键点击炼金引擎", "Hold the item and left-click the Alchemy Engine")
            lines[#lines + 1] = Reforge.CostText(reforges)
        end
        if item.prefab == WreathRules.prefab then
            append_wreath_effects(lines, q, s, context)
        end
        local paired_line = Endgame.PairedWeaponLine(item, q)
        for _, line in ipairs(M.HistoryLines(item.prefab, q, s, code, history, status, empty_lighter, paired_line)) do
            lines[#lines + 1] = line
        end
    end

    return table.concat(lines, "\n")
end

return M
