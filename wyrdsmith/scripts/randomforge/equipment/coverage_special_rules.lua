-- randomforge/equipment/coverage_special_rules.lua
--
-- P7-04 "crafted combat specials" coverage rules (proposal artifact).
-- Lua 5.1. Pure data + pure functions: no game globals, no production deps.
--
-- Scope: the 17 explicitly listed melee weapons / armor / hats only.
-- Rule marker written to identity.record.versions.coverage_specials is
-- Rules.version.  Ordinary quality q=2 (and q=1) are neutral for every
-- table, so those tiers can never change native behaviour.

local Rules = {}

Rules.version = "crafted-combat-specials-1.0"

-- Eight crafted quality tiers, index 1..8 (1 = coarse/粗糙 .. 8 = ultimate/逆天).
-- Values are fractions (0..1).  Neutral tiers (q=1, q=2) are exactly 0.
local BONUS = { 0, 0, 0.04, 0.07, 0.12, 0.18, 0.28, 0.40 }
local ECONOMY = { 0, 0, 0.025, 0.05, 0.08, 0.12, 0.20, 0.30 }
local RANGE = { 0, 0, 0.10, 0.18, 0.30, 0.45, 0.65, 0.90 }

local function pick(tbl, q)
    if type(q) ~= "number" then
        return nil
    end
    if q < 1 or q > 8 or q ~= math.floor(q) then
        return nil
    end
    return tbl[q]
end

-- B: additive bonus used as (1 + B) on an existing positive quantity.
function Rules.Bonus(q)
    return pick(BONUS, q)
end

-- E: economy used as (1 - E) on an existing cost/wear/penalty.
function Rules.Economy(q)
    return pick(ECONOMY, q)
end

-- L: flat additive range extension (already a fraction of base range units).
function Rules.Range(q)
    return pick(RANGE, q)
end

-- Explicit in-scope list.  Deliberately closed: nothing outside these 17
-- prefabs may return a profile.
Rules.SCOPE = {
    "ruins_bat",
    "batbat",
    "whip",
    "nightstick",
    "pocketwatch_weapon",
    "shadow_battleaxe",
    "trident",
    "glasscutter",
    "nightsword",
    "armorruins",
    "armor_sanity",
    "woodcarvedhat",
    "beehat",
    "cookiecutterhat",
    "footballhat",
    "wathgrithrhat",
    "wathgrithr_improvedhat",
}

-- ---------------------------------------------------------------------------
-- Explicit profile table.
--
-- Fields:
--   prefab : prefab name (also the PROFILES key)
--   name   : Chinese effect name (说明字符串)
--   cn     : full Chinese description string
--   kind   : dispatch key consumed by coverage_specials.lua
--   slot   : primary component slot owning the hook
--   scale  : "bonus" | "economy" | "range" -- which table drives the effect
--   family : optional shared family label (waterproof hats)
-- ---------------------------------------------------------------------------

local PROFILES = {

    ruins_bat = {
        prefab = "ruins_bat",
        name = "影触共鸣",
        kind = "summon_echo",
        slot = "weapon",
        scale = "bonus",
        cn = "影触共鸣：仅在本件原生 Weapon.OnAttack 内由本件成功召出的原生影触手才被识别，"
            .. "其普通攻击伤害变为原生的 (1+B) 倍；不改变触发概率、幸运判定、生成位置、"
            .. "目标控制与本件自身的攻击消耗。",
    },

    batbat = {
        prefab = "batbat",
        name = "血翼回响",
        kind = "lifesteal_echo",
        slot = "weapon",
        scale = "bonus",
        cn = "血翼回响：原生合法生命汲取产生的正回血变为 (1+B) 倍；原生理智代价保持不变，"
            .. "对不能汲取的目标不会产生任何额外回血。",
    },

    whip = {
        prefab = "whip",
        name = "鞭梢延展",
        kind = "range_extend",
        slot = "weapon",
        scale = "range",
        cn = "鞭梢延展：原生攻击距离与命中距离各 +L；皮肤、幸运与威吓逻辑保持，"
            .. "未来任何 SetRange 动态变化仍在原生值之后叠加 +L，Remove 恢复。",
    },

    nightstick = {
        prefab = "nightstick",
        name = "湿电导流",
        kind = "wet_electric",
        slot = "weapon",
        scale = "bonus",
        cn = "湿电导流：本件 electric_wet_damage_mult 在原生系数(含原生默认)之上乘以 (1+B)；"
            .. "干系 electric_damage_mult、燃料与电池逻辑不改。",
    },

    pocketwatch_weapon = {
        prefab = "pocketwatch_weapon",
        name = "时隙节流",
        kind = "fuel_thrift",
        slot = "weapon",
        scale = "economy",
        cn = "时隙节流：仅本件原生攻击消耗产生的负燃料 DoDelta 乘以 (1-E)；"
            .. "加燃料与角色年龄链保持原样。",
    },

    shadow_battleaxe = {
        prefab = "shadow_battleaxe",
        name = "噬魂磨砺",
        kind = "attack_wear_thrift",
        slot = "weapon",
        scale = "economy",
        cn = "噬魂磨砺：原生等级 level>1 时，仅本件武器攻击产生的 finiteuses 消耗乘以 (1-E)；"
            .. "砍树、修复、真实 Boss 击杀计数与升级逻辑不改。",
    },

    trident = {
        prefab = "trident",
        name = "潮汐回流",
        kind = "spell_wear_thrift",
        slot = "spellcaster",
        scale = "economy",
        cn = "潮汐回流：仅本件原生 spellcaster 施法执行中产生的 finiteuses 消耗乘以 (1-E)；"
            .. "地面/海洋普通伤害与原生施法目标过滤保留。",
    },

    glasscutter = {
        prefab = "glasscutter",
        name = "影晶韧刃",
        kind = "conditional_wear_thrift",
        slot = "weapon",
        scale = "economy",
        cn = "影晶韧刃：当原生 damagetypebonus:GetBonus(target) > 1 时，本件攻击产生的 "
            .. "finiteuses 消耗乘以 (1-E)；原生加伤与原生磨损优惠保留，不修改普通伤害 getter。",
    },

    nightsword = {
        prefab = "nightsword",
        name = "噩梦定心",
        kind = "dapper_negative",
        slot = "equippable",
        scale = "economy",
        cn = "噩梦定心：本件装备的负 equippable.dapperness 变为 (1-E) 倍(更接近 0)；"
            .. "不修改人物理智整体或其他理智来源。",
    },

    armorruins = {
        prefab = "armorruins",
        name = "古铥回响",
        kind = "dapper_positive",
        slot = "equippable",
        scale = "bonus",
        cn = "古铥回响：本件装备的正 equippable.dapperness 变为 (1+B) 倍；"
            .. "不修改人物其他来源。",
    },

    armor_sanity = {
        prefab = "armor_sanity",
        name = "夜幕定心",
        kind = "sanity_thrift",
        slot = "armor",
        scale = "economy",
        cn = "夜幕定心：仅本件 armor.TakeDamage 原生回调造成的负 sanity:DoDelta 乘以 (1-E)；"
            .. "其他理智变化不改。",
    },

    woodcarvedhat = {
        prefab = "woodcarvedhat",
        name = "木纹卸力",
        kind = "resist_wear_thrift",
        slot = "resistance",
        scale = "economy",
        cn = "木纹卸力：仅原生 resistance.onresistdamagefn 执行中本件 armor.TakeDamage 消耗乘以 (1-E)；"
            .. "原生抵抗标签不扩展。",
    },

    -- 封边疏水 family: same mechanic, per-item name.
    beehat = {
        prefab = "beehat",
        name = "蜂蜡封边",
        kind = "waterproof_extend",
        slot = "waterproofer",
        scale = "bonus",
        family = "封边疏水",
        cn = "蜂蜡封边(封边疏水族)：仅本件 waterproofer 的原生防水率 r 提升为 r+(1-r)*B；"
            .. "蜂帽原生仅对 bee 生效的护甲吸收与标签不可扩展，普通品质原样。",
    },

    cookiecutterhat = {
        prefab = "cookiecutterhat",
        name = "甲壳封边",
        kind = "waterproof_extend",
        slot = "waterproofer",
        scale = "bonus",
        family = "封边疏水",
        cn = "甲壳封边(封边疏水族)：仅本件 waterproofer 的原生防水率 r 提升为 r+(1-r)*B；"
            .. "普通品质原样，不影响其他同类物品。",
    },

    footballhat = {
        prefab = "footballhat",
        name = "硬纹封边",
        kind = "waterproof_extend",
        slot = "waterproofer",
        scale = "bonus",
        family = "封边疏水",
        cn = "硬纹封边(封边疏水族)：仅本件 waterproofer 的原生防水率 r 提升为 r+(1-r)*B；"
            .. "普通品质原样，不影响其他同类物品。",
    },

    wathgrithrhat = {
        prefab = "wathgrithrhat",
        name = "战痕封边",
        kind = "waterproof_extend",
        slot = "waterproofer",
        scale = "bonus",
        family = "封边疏水",
        cn = "战痕封边(封边疏水族)：仅本件 waterproofer 的原生防水率 r 提升为 r+(1-r)*B；"
            .. "原生技能/耐久等机制不改，普通品质原样。",
    },

    wathgrithr_improvedhat = {
        prefab = "wathgrithr_improvedhat",
        name = "淬战封边",
        kind = "waterproof_extend",
        slot = "waterproofer",
        scale = "bonus",
        family = "封边疏水",
        cn = "淬战封边(封边疏水族)：仅本件 waterproofer 的原生防水率 r 提升为 r+(1-r)*B；"
            .. "原生技能/位面/耐久等机制不改，普通品质原样。",
    },
}

-- Return a copy so callers cannot mutate the canonical profile table.
function Rules.Profile(prefab)
    if type(prefab) ~= "string" then
        return nil
    end
    local p = PROFILES[prefab]
    if p == nil then
        return nil
    end
    local copy = {}
    for k, v in pairs(p) do
        copy[k] = v
    end
    return copy
end

return Rules
