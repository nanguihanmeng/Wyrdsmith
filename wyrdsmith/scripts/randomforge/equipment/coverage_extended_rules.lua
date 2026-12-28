local M = { version = "crafted-combat-specials-1.0" }
local B = { 0, 0, 0.04, 0.07, 0.12, 0.18, 0.28, 0.40 }
local E = { 0, 0, 0.025, 0.05, 0.08, 0.12, 0.20, 0.30 }
function M.Bonus(q)
    return B[q]
end
function M.Economy(q)
    return E[q]
end
M.profiles = {
    armormarble = {
        name = "石甲坚守",
        kind = "stationary_armor",
        description = "静止承受攻击时护甲磨损降低",
    },
    armor_bramble = {
        name = "荆棘余震",
        kind = "thorn_echo",
        description = "原生荆棘触发后对合法近战攻击者追加一次小额普通回刺，3秒冷却",
    },
    armordragonfly = {
        name = "炽鳞回响",
        kind = "fire_echo",
        description = "原生点燃反击后对合法近战攻击者追加一次小额普通灼击，3秒冷却",
    },
    hambat = {
        name = "余鲜回响",
        kind = "freshness_damage",
        description = "损失新鲜度时追加少量普通伤害；腐败时间保持原生，额外部分不重复乘Q×S",
    },
    armordreadstone = {
        name = "暗蚀淬甲",
        kind = "insanity_armor",
        description = "佩戴者处于原生疯狂模式时护甲磨损降低；原生自修复不改",
    },
    dreadstonehat = {
        name = "暗蚀淬冠",
        kind = "insanity_armor",
        description = "佩戴者处于原生疯狂模式时护甲磨损降低；原生自修复不改",
    },
    armor_lunarplant = {
        name = "亮茄护甲",
        kind = "endgame_set",
        description = "减轻重击；与亮茄头盔同穿时攻击积蓄追伤",
    },
    armor_lunarplant_husk = {
        name = "亮茄护甲",
        kind = "endgame_set",
        description = "减轻重击；与亮茄头盔同穿时攻击积蓄追伤",
    },
    lunarplanthat = {
        name = "亮茄头盔",
        kind = "endgame_set",
        description = "受伤后还击可回复生命；与亮茄护甲同穿时攻击积蓄追伤",
    },
    sword_lunarplant = {
        name = "亮茄剑",
        kind = "endgame_set",
        description = "理智越高，攻击伤害越高",
    },
    armor_voidcloth = {
        name = "虚空长袍",
        kind = "endgame_set",
        description = "减轻连续来袭；与虚空风帽同穿时攻击可用生命换盾",
    },
    voidclothhat = {
        name = "虚空风帽",
        kind = "endgame_set",
        description = "受伤后加速回场；与虚空长袍同穿时攻击可用生命换盾",
    },
    voidcloth_scythe = {
        name = "虚空镰刀",
        kind = "endgame_set",
        description = "低生命与连续命中提高伤害；受到敌方实际伤害时清除层数",
    },
    armorwagpunk = {
        name = "机甲惯性",
        kind = "wag_armor",
        description = "原生目标追踪进行时本件护甲磨损降低；阶段/移动增益不再乘品质",
    },
    wagpunkhat = {
        name = "机冠惯性",
        kind = "wag_armor",
        description = "原生目标追踪进行时本件护甲磨损降低；原生阶段链保持",
    },
    spear_wathgrithr_lightning = {
        name = "雷鸣回转",
        kind = "lunge_cooldown",
        description = "本件原生冲刺冷却缩短；原生技能/目标/充能限制保持",
    },
    spear_wathgrithr_lightning_charged = {
        name = "奔雷回转",
        kind = "lunge_cooldown",
        description = "本件原生冲刺冷却缩短；充能升级身份/普通位面分量保持",
    },
    wortox_nabbag = {
        name = "满囊护缝",
        kind = "nabbag_wear",
        description = "收集袋非空档时仅普通近战攻击的次数磨损降低；拾取/灵魂/装载动态值保持",
    },
}
function M.Profile(prefab)
    return M.profiles[prefab]
end
return M
