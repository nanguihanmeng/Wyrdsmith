local M = {}
local profiles = {
    bugzapper = { "attack", "原生额外电击伤害" },
    rat_whip = { "attack", "饱食附伤" },
    armor_glassmail = { "passive", "玻璃碎片伤害" },
    armor_reed_um = { "waterproof", "防水效能" },
    armor_sharksuit_um = { "waterproof", "防水效能" },
    um_armor_pyre_nettles = { "fire_resist", "火焰减伤幅度" },
    hat_crab_ice = { "ice_armor", "吸湿护甲增量" },
    armor_crab_maxhp = { "waterproof", "防水效能" },
    armor_crab_regen = { "regen", "原生自修速度" },
    kaleidoscope = { "expose", "位面易伤持续时间" },
    pact_sword_sanity = { "sanity_cost", "佩戴理智消耗" },
    pact_armor_sanity = { "sanity_cost", "佩戴理智消耗" },
    scallion_whip = { "sanity_hit", "命中理智回复" },
    teslabat = { "attack", "连锁电击伤害" },
    spear_poison = { "attack", "毒矛中毒伤害" },
    spear_obsidian = { "attack", "充能附伤" },
    cutlass = { "cutlass", "旋风海豹附伤" },
    armorlimestone = { "dapper", "穿戴理智回复" },
    armorcactus = { "passive", "刺甲反伤" },
    armorobsidian = { "flat_fire_resist", "火焰减伤幅度" },
    oxhat = { "waterproof", "防水效能" },
}
local attack_context
local active_damage = { bugzapper = true, rat_whip = true, teslabat = true, spear_obsidian = true }

function M.Describe(prefab, multiplier)
    local profile = profiles[prefab]
    if not profile then
        return nil
    end
    if profile[1] == "sanity_cost" then
        multiplier = 2 - multiplier
    end
    if profile[1] == "waterproof" then
        return string.format("%s ×%.2f（最高99%%）", profile[2], multiplier)
    end
    if profile[1] == "ice_armor" then
        return string.format("%s ×%.2f（原吸湿上限）", profile[2], multiplier)
    end
    if profile[1] == "flat_fire_resist" then
        return string.format("%s ×%.2f（最高100%%）", profile[2], multiplier)
    end
    return string.format("%s ×%.2f", profile[2], multiplier)
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local function with_override(object, key, value, fn, ...)
    local previous = rawget(object, key)
    object[key] = value
    local result = pack(pcall(fn, ...))
    object[key] = previous
    if not result[1] then
        error(result[2], 0)
    end
    return unpack(result, 2, result.n)
end

local function wrap_attack(inst, fn)
    local weapon = inst.components.weapon
    if not weapon or not weapon.onattack then
        return
    end
    local original = weapon.onattack
    weapon:SetOnAttack(function(item, attacker, target, ...)
        return fn(original, item, attacker, target, ...)
    end)
end

local function source_is(info, filename)
    local path = info and info.source
    return path and path:gsub("\\", "/"):lower():sub(-#filename) == filename
end

local function combat_caller()
    local level = 3
    local caller = debug.getinfo(level, "fS")
    -- Uncompromising can forward GetAttacked through its combat post-init.
    while caller and (caller.what == "tail" or source_is(caller, "/postinit/components/combat.lua")) do
        level = level + 1
        caller = debug.getinfo(level, "fS")
    end
    return caller
end

function M.InstallCombat(combat, factor)
    local original = combat.GetAttacked
    if type(original) ~= "function" then
        return
    end
    combat.GetAttacked = function(self, attacker, damage, weapon, stimulus, ...)
        local source
        local frame = attack_context
        if type(damage) == "number" and damage > 0 and attacker then
            if frame and attacker == frame.attacker and active_damage[frame.item.prefab] then
                local caller = combat_caller()
                if caller and caller.func == frame.original then
                    source = frame.item
                end
            elseif stimulus == "glass" and attacker.prefab == "armor_glassmail_shards" then
                source = attacker.WINDSTAFF_CASTER
            elseif stimulus == "thorns" and source_is(combat_caller(), "/prefabs/armor_cactus.lua") then
                local inventory = attacker.components.inventory
                local armor = inventory and inventory:GetEquippedItem(EQUIPSLOTS.BODY)
                if armor and armor.prefab == "armorcactus" then
                    source = armor
                end
            end
            if source and source:IsValid() then
                damage = damage * factor(source)
            end
        end
        return original(self, attacker, damage, weapon, stimulus, ...)
    end
end

function M.InstallPoison(poison, factor)
    local tick, apply, save, load = poison.DoPoison, poison.Poison, poison.OnSave, poison.OnLoad
    if type(tick) ~= "function" or type(apply) ~= "function" or not save or not load then
        return
    end
    local ongoing, application = 1, nil
    poison.DoPoison = function(self, ...)
        if application ~= nil then
            ongoing = application
        end
        if ongoing == 1 then
            return tick(self, ...)
        end
        return with_override(self, "damage_per_interval", self.damage_per_interval * ongoing, tick, self, ...)
    end
    poison.Poison = function(self, gas, saved_time, ...)
        local frame = attack_context
        if frame and frame.target == self.inst and frame.item.prefab == "spear_poison" then
            application = factor(frame.item)
        else
            application = saved_time and application or 1
        end
        local result = pack(pcall(apply, self, gas, saved_time, ...))
        application = nil
        if not result[1] then
            error(result[2], 0)
        end
        return unpack(result, 2, result.n)
    end
    poison.OnSave = function(self, ...)
        local data = save(self, ...)
        if data and self.poisoned and ongoing ~= 1 then
            data.rf_workshop_factor = ongoing
        end
        return data
    end
    poison.OnLoad = function(self, data, ...)
        local restored = data and data.rf_workshop_factor
        application = type(restored) == "number" and restored >= 0.9 and restored <= 1.4 and restored or nil
        local result = pack(pcall(load, self, data, ...))
        application = nil
        if not result[1] then
            error(result[2], 0)
        end
        return unpack(result, 2, result.n)
    end
end

local install = {}

function install.attack(inst, factor)
    wrap_attack(inst, function(original, item, attacker, target, ...)
        if factor(item) == 1 then
            return original(item, attacker, target, ...)
        end
        local previous = attack_context
        attack_context = { original = original, item = item, attacker = attacker, target = target }
        local result = pack(pcall(original, item, attacker, target, ...))
        attack_context = previous
        if not result[1] then
            error(result[2], 0)
        end
        return unpack(result, 2, result.n)
    end)
end

function install.waterproof(inst, factor)
    local c = inst.components.waterproofer
    if not c then
        return
    end
    local original = c.SetEffectiveness
    local base = c.effectiveness
    local function refresh()
        local f = factor(inst)
        original(c, f == 1 and base or math.min(0.99, base * f))
    end
    c.SetEffectiveness = function(_, value)
        base = value
        refresh()
    end
    inst:ListenForEvent("randomforge_dirty", refresh)
end

function install.fire_resist(inst, factor)
    local equip = inst.components.equippable
    local original = equip and equip.onequipfn
    if not original then
        return
    end
    equip:SetOnEquip(function(item, owner, ...)
        local modifiers = owner.components.health and owner.components.health.externalfiredamagemultipliers
        local f = factor(item)
        if not modifiers or f == 1 then
            return original(item, owner, ...)
        end
        local set = modifiers.SetModifier
        return with_override(modifiers, "SetModifier", function(self, source, value, ...)
            if source == item and type(value) == "number" and value > 0 and value < 1 then
                value = math.max(0, 1 - (1 - value) * f)
            end
            return set(self, source, value, ...)
        end, original, item, owner, ...)
    end)
end

function install.flat_fire_resist(inst, factor)
    local equip = inst.components.equippable
    if not equip or not equip.onequipfn or not equip.onunequipfn then
        return
    end
    local onequip, onunequip = equip.onequipfn, equip.onunequipfn
    local applied_health, applied = nil, 0
    equip:SetOnEquip(function(item, owner, ...)
        local health = owner.components.health
        local before = health and health.fire_damage_scale
        onequip(item, owner, ...)
        local f = factor(item)
        if f ~= 1 and before and owner.components.health == health then
            local native = health.fire_damage_scale
            local adjusted = math.max(math.min(native, 0), native - (before - native) * (f - 1))
            applied_health, applied = health, native - adjusted
            health.fire_damage_scale = adjusted
        end
    end)
    equip:SetOnUnequip(function(item, owner, ...)
        onunequip(item, owner, ...)
        if applied_health and owner.components.health == applied_health then
            applied_health.fire_damage_scale = applied_health.fire_damage_scale + applied
        end
        applied_health, applied = nil, 0
    end)
end

function install.ice_armor(inst, factor)
    local armor = inst.components.armor
    if not armor then
        return
    end
    local original = armor.GetAbsorption
    armor.GetAbsorption = function(self, ...)
        local a, extra = original(self, ...)
        local f = factor(inst)
        if f ~= 1 and type(a) == "number" and a > 0.4 and a <= 0.9 then
            a = math.min(0.9, 0.4 + (a - 0.4) * f)
        end
        return a, extra
    end
end

function install.regen(inst, factor)
    local armor = inst.components.armor
    if not armor then
        return
    end
    local original = armor.SetPercent
    armor.SetPercent = function(self, percent, ...)
        local f = factor(inst)
        if f ~= 1 and source_is(debug.getinfo(2, "S"), "/prefabs/armor_crab.lua") then
            local current = self:GetPercent()
            if percent > current then
                percent = current + (percent - current) * f
            end
        end
        return original(self, percent, ...)
    end
end

function install.expose(inst, factor)
    wrap_attack(inst, function(original, item, attacker, target, ...)
        local identity = item.components.rf_identity
        if not target or not identity or not identity:IsAssigned() or identity:IsQuarantined() then
            return original(item, attacker, target, ...)
        end
        local task = item.DoTaskInTime
        return with_override(item, "DoTaskInTime", function(self, delay, callback, ...)
            if delay ~= 1.5 or debug.getinfo(2, "f").func ~= original then
                return task(self, delay, callback, ...)
            end
            -- The native callback removes the mark on its task owner.
            local removal
            removal = target:DoTaskInTime(delay * factor(item), function(marked)
                if marked.planar_target == removal then
                    callback(marked)
                    marked.planar_target = nil
                end
            end)
            return removal
        end, original, item, attacker, target, ...)
    end)
end

function install.sanity_cost(inst, factor)
    local equip = inst.components.equippable
    local original = equip and equip.dapperfn
    if not original then
        return
    end
    equip.dapperfn = function(item, owner, ...)
        local value = original(item, owner, ...)
        return value < 0 and value * (2 - factor(item)) or value
    end
end

function install.sanity_hit(inst, factor)
    wrap_attack(inst, function(original, item, attacker, target, ...)
        local sanity = attacker and attacker.components.sanity
        local f = factor(item)
        if not sanity or f == 1 then
            return original(item, attacker, target, ...)
        end
        local delta = sanity.DoDelta
        return with_override(sanity, "DoDelta", function(self, amount, ...)
            if amount > 0 and debug.getinfo(2, "f").func == original then
                amount = amount * f
            end
            return delta(self, amount, ...)
        end, original, item, attacker, target, ...)
    end)
end

function install.cutlass(inst, factor)
    wrap_attack(inst, function(original, item, attacker, target, ...)
        local f = factor(item)
        if f == 1 or not target or target.prefab ~= "twister" then
            return original(item, attacker, target, ...)
        end
        return with_override(
            TUNING,
            "CUTLASS_BONUS_DAMAGE",
            TUNING.CUTLASS_BONUS_DAMAGE * f,
            original,
            item,
            attacker,
            target,
            ...
        )
    end)
end

function install.dapper(inst, factor)
    local equip = inst.components.equippable
    if not equip then
        return
    end
    local base = equip.dapperness
    inst:ListenForEvent("randomforge_dirty", function()
        equip.dapperness = base * factor(inst)
    end)
end

function M.Install(inst, factor)
    local profile = profiles[inst.prefab]
    local fn = profile and install[profile[1]]
    if fn then
        fn(inst, factor)
    end
end

return M
