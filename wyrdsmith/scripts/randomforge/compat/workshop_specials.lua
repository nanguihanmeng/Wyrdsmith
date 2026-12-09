local Specials = require("randomforge/equipment/coverage_special_rules")
local Expansion = require("randomforge/compat/workshop_expansion")

local M = {}
local profiles = {
    medal_tentaclespike = { kind = "range", label = "勋章提供的攻击距离加成" },
    sanityrock_mace = {
        kind = "chaos",
        component = "medal_chaosdamage",
        method = "GetDamage",
        label = "基础混沌伤害",
    },
    armor_medal_obsidian = {
        kind = "chaos",
        component = "medal_chaosdefense",
        method = "GetDefense",
        label = "基础混沌防御",
    },
    armor_blue_crystal = {
        kind = "chaos",
        component = "medal_chaosdefense",
        method = "GetDefense",
        label = "基础混沌防御",
    },
    neverfade = { kind = "repair", label = "庇佑无法授予时的自修量" },
    book_weather = { kind = "wetness", label = "命中溅水潮湿量" },
    shield_l_log = { kind = "counter", label = "盾反武器伤害系数" },
    shield_l_sand = { kind = "counter", label = "盾反武器伤害系数" },
    hat_elepheetle = { kind = "set_wear", label = "套装减磨损幅度" },
    armor_elepheetle = { kind = "set_wear", label = "套装减磨损幅度" },
    siving_mask = { kind = "field", field = "healpower_l", fallback = 2, label = "生命储备单次治疗量" },
    siving_mask_gold = { kind = "field", field = "healpower_l", fallback = 2, label = "生命储备单次治疗量" },
    siving_suit = { kind = "field", field = "bloodclotmult_l", fallback = 0.2, label = "攻击凝血修复量" },
    siving_suit_gold = { kind = "field", field = "bloodclotmult_l", fallback = 0.35, label = "攻击凝血修复量" },
}

function M.Multiplier(quality)
    return quality == 1 and 0.90 or 1 + (Specials.Bonus(quality) or 0)
end

function M.Describe(prefab, quality)
    local profile = profiles[prefab]
    if profile then
        return string.format("%s ×%.2f", profile.label, M.Multiplier(quality))
    end
    return Expansion.Describe(prefab, M.Multiplier(quality))
end

local function factor(inst)
    local identity = inst.components.rf_identity
    local record = identity and identity.record
    if record and not identity:IsQuarantined() and not inst:HasTag("broken") then
        return M.Multiplier(record.quality)
    end
    return 1
end

local function after_setbonus(inst, refresh)
    local set = inst.components.setbonus
    if set == nil then
        return
    end
    for _, field in ipairs({ "onenabledfn", "ondisabledfn" }) do
        local original = set[field]
        if original then
            set[field] = function(item, ...)
                original(item, ...)
                refresh(item)
            end
        end
    end
end

local function scale_field(inst, owner, field, fallback)
    local base = owner[field]
    local applied = base
    local function refresh()
        if owner[field] ~= applied then
            base = owner[field]
        end
        local multiplier = factor(inst)
        if multiplier == 1 then
            applied = base
        else
            applied = (base or fallback) * multiplier
        end
        owner[field] = applied
    end
    inst:ListenForEvent("randomforge_dirty", refresh)
    return refresh
end

local install = {}

function install.range(inst)
    local weapon = inst.components.weapon
    if weapon == nil then
        return
    end
    local original = weapon.SetRange
    local base_attack, base_hit = weapon.attackrange, weapon.hitrange
    local curr_attack, curr_hit = base_attack, base_hit
    local function refresh()
        local multiplier = factor(inst)
        local attack = curr_attack
        local hit = curr_hit
        if attack and base_attack then
            attack = attack + math.max(0, attack - base_attack) * (multiplier - 1)
        end
        if hit and base_hit then
            hit = hit + math.max(0, hit - base_hit) * (multiplier - 1)
        end
        return original(weapon, attack, hit)
    end
    weapon.SetRange = function(_, attack, hit)
        curr_attack, curr_hit = attack, hit or attack
        return refresh()
    end
    inst:ListenForEvent("randomforge_dirty", refresh)
end

function install.chaos(inst, profile)
    local component = inst.components[profile.component]
    if component == nil or type(component[profile.method]) ~= "function" or type(component.GetBonus) ~= "function" then
        return
    end
    local original = component[profile.method]
    component[profile.method] = function(self, ...)
        local value = original(self, ...)
        local multiplier = factor(inst)
        return multiplier == 1 and value or value + (value - self:GetBonus()) * (multiplier - 1)
    end
end

function install.repair(inst)
    local weapon, uses = inst.components.weapon, inst.components.finiteuses
    if weapon == nil or uses == nil then
        return
    end
    local attack_active = false
    local set_attack, repair = weapon.SetOnAttack, uses.Repair
    uses.Repair = function(self, amount, ...)
        if attack_active then
            amount = amount * factor(inst)
        end
        return repair(self, amount, ...)
    end
    weapon.SetOnAttack = function(self, fn)
        if fn == nil then
            return set_attack(self, nil)
        end
        return set_attack(self, function(...)
            local previous = attack_active
            attack_active = true
            local ok, err = pcall(fn, ...)
            attack_active = previous
            if not ok then
                error(err, 0)
            end
        end)
    end
    weapon:SetOnAttack(weapon.onattack)
end

function install.wetness(inst)
    local watery = inst.components.wateryprotection
    if watery then
        scale_field(inst, watery, "addwetness", 0)
    end
end

function install.counter(inst)
    local shield = inst.components.shieldlegion
    if shield == nil or type(shield.Counterattack) ~= "function" then
        return
    end
    local original = shield.Counterattack
    shield.Counterattack = function(self, doer, attacker, data, radius, damage_factor)
        local multiplier = factor(inst)
        if multiplier ~= 1 then
            damage_factor = (damage_factor or 1) * multiplier
        end
        return original(self, doer, attacker, data, radius, damage_factor)
    end
end

function install.set_wear(inst)
    local armor = inst.components.armor
    local list = armor and armor.conditionlossmultipliers
    if list == nil or type(list.CalculateModifierFromSource) ~= "function" then
        return
    end
    local function refresh()
        local native = list:CalculateModifierFromSource(inst, "setbonus")
        local multiplier = factor(inst)
        if native > 0 and native < 1 and multiplier ~= 1 then
            list:SetModifier(inst, (1 - (1 - native) * multiplier) / native, "rf_workshop_wear")
        else
            list:RemoveModifier(inst, "rf_workshop_wear")
        end
    end
    after_setbonus(inst, refresh)
    inst:ListenForEvent("randomforge_dirty", refresh)
end

function install.field(inst, profile)
    local refresh = scale_field(inst, inst, profile.field, profile.fallback)
    after_setbonus(inst, refresh)
end

function M.Install(inst)
    local profile = profiles[inst.prefab]
    if profile then
        install[profile.kind](inst, profile)
    end
    Expansion.Install(inst, factor)
end

function M.InstallExpansion(enabled, add_component_post_init)
    if enabled.bugzapper or enabled.teslabat or enabled.spear_obsidian then
        add_component_post_init("combat", function(combat)
            Expansion.InstallCombat(combat, factor)
        end)
    end
    if enabled.spear_poison then
        add_component_post_init("poisonable", function(poison)
            Expansion.InstallPoison(poison, factor)
        end)
    end
end

return M
