local Rules = require("randomforge/equipment/coverage_extended_rules")
local MeteorRefine = require("randomforge/refinement/slot_rules")
local M = {}
local unpack = unpack
local function pack(...)
    return { n = select("#", ...), ... }
end
local function enabled(identity)
    local r = identity.record
    return r ~= nil
        and identity.quarantine == nil
        and r.versions ~= nil
        and r.versions.coverage_specials == Rules.version
end
local function owner(item)
    local c = item.components
    return c.equippable ~= nil and c.equippable:IsEquipped() and c.inventoryitem ~= nil and c.inventoryitem.owner or nil
end
local function scope(obj, key, transform, fn, ...)
    if obj == nil or type(obj[key]) ~= "function" then
        return fn(...)
    end
    local original = obj[key]
    local active = true
    local wrapper = function(self, ...)
        if active then
            return original(self, transform(...))
        end
        return original(self, ...)
    end
    obj[key] = wrapper
    local result = pack(pcall(fn, ...))
    active = false
    if obj[key] == wrapper then
        obj[key] = original
    end
    if not result[1] then
        error(result[2], 0)
    end
    return unpack(result, 2, result.n)
end
local function hook(state, obj, key, component, make)
    if obj == nil or type(obj[key]) ~= "function" then
        return false
    end
    for _, h in ipairs(state.hooks) do
        if h.obj == obj and h.key == key and obj[key] == h.wrapper then
            h.active = true
            return true
        end
        if h.obj == obj and h.key == key then
            h.active = false
        end
    end
    local h = { obj = obj, key = key, original = obj[key], active = true }
    local function active()
        return state.enabled
            and h.active
            and state.identity.inst:IsValid()
            and (component == nil or state.identity.inst.components[component] == obj)
    end
    h.wrapper = make(h.original, active)
    obj[key] = h.wrapper
    state.hooks[#state.hooks + 1] = h
    return true
end
local function eligible_enemy(p, t)
    if p == nil or t == nil or p == t or not p:IsValid() or not t:IsValid() or t:HasTag("playerghost") then
        return false
    end
    local pc, tc = p.components.combat, t.components.combat
    return pc ~= nil
        and tc ~= nil
        and t.components.health ~= nil
        and not t.components.health:IsDead()
        and not pc:IsAlly(t)
        and pc:CanTarget(t)
        and tc:CanBeAttacked(p)
end
local function wear_predicate(kind, item)
    local p = owner(item)
    if p == nil then
        return false
    end
    if kind == "stationary_armor" then
        return not p:HasTag("moving") and (p.sg == nil or not p.sg:HasStateTag("moving"))
    end
    if kind == "insanity_armor" then
        return p.components.sanity ~= nil and p.components.sanity:IsInsanityMode()
    end
    if kind == "lunar_set_armor" then
        return item.components.setbonus ~= nil and item.components.setbonus:IsEnabled()
    end
    if kind == "wag_armor" then
        local tracker = item.components.targettracker
        return tracker ~= nil and (tracker:GetTimeTracking() or 0) > 0
    end
    return false
end
function M.Remove(identity)
    local s = identity._coverage_extended
    if s == nil then
        return
    end
    s.enabled = false
    for _, h in ipairs(s.hooks) do
        h.active = false
        if h.obj[h.key] == h.wrapper then
            h.obj[h.key] = h.original
        end
    end
    if s.resist ~= nil then
        s.resist:RemoveResist("lunar_aligned", identity.inst, "rf_coverage_specials")
        s.resist = nil
    end
    if s.bound ~= nil then
        identity.inst:RemoveEventCallback("attacked", s.reactive, s.bound)
        identity.inst:RemoveEventCallback("blocked", s.reactive, s.bound)
        s.bound = nil
    end
end
function M.CanApply(identity)
    if not enabled(identity) then
        return true
    end
    local profile = Rules.Profile(identity.inst.prefab)
    if profile == nil then
        return true
    end
    local c = identity.inst.components
    local k = profile.kind
    if k == "freshness_damage" then
        return c.weapon ~= nil and c.perishable ~= nil
    end
    if k == "reflection" then
        return c.damagereflect ~= nil
    end
    if k == "lunar_resist" then
        return c.damagetyperesist ~= nil
    end
    if k == "lunge_cooldown" then
        return c.rechargeable ~= nil
    end
    if k == "native_buff_wear" or k == "nabbag_wear" then
        return c.finiteuses ~= nil and (c.weapon ~= nil or identity.inst:HasTag("broken"))
    end
    return c.armor ~= nil
end
function M.Apply(identity)
    if not enabled(identity) or Rules.Profile(identity.inst.prefab) == nil then
        M.Remove(identity)
        return true
    end
    if not M.CanApply(identity) then
        return false
    end
    local item = identity.inst
    local c = item.components
    local p = Rules.Profile(item.prefab)
    local s = identity._coverage_extended
    if s == nil then
        s = { identity = identity, hooks = {}, next_echo = 0 }
        identity._coverage_extended = s
    end
    s.enabled = true
    s.q = identity.record.quality
    s.B = Rules.Bonus(s.q)
    s.E = Rules.Economy(s.q)
    local k = p.kind
    if k == "freshness_damage" then
        hook(s, c.weapon, "GetDamage", "weapon", function(original, active)
            return function(component, ...)
                local damage, special = original(component, ...)
                if active() and s.B > 0 and type(damage) == "number" then
                    local pct = math.max(0, math.min(1, c.perishable:GetPercent()))
                    -- The base damage was already refined by the getter below this bonus.
                    local bonus = TUNING.HAMBAT_DAMAGE * (1 - pct) * s.B
                    damage = damage
                        + bonus * MeteorRefine.DamageMultiplier(MeteorRefine.Find(identity.record, "mosaic"))
                end
                return damage, special
            end
        end)
    elseif k == "reflection" then
        hook(s, c.damagereflect, "GetReflectedDamage", "damagereflect", function(original, active)
            return function(component, ...)
                local damage, special = original(component, ...)
                if active() and s.B > 0 then
                    if type(damage) == "number" then
                        damage = damage * (1 + s.B)
                    end
                    if type(special) == "table" then
                        local copy = {}
                        for channel, v in pairs(special) do
                            copy[channel] = type(v) == "number" and v * (1 + s.B) or v
                        end
                        special = copy
                    end
                end
                return damage, special
            end
        end)
    elseif k == "lunar_resist" then
        if s.resist ~= nil and s.resist ~= c.damagetyperesist then
            s.resist:RemoveResist("lunar_aligned", item, "rf_coverage_specials")
        end
        s.resist = c.damagetyperesist
        if s.E == 0 then
            s.resist:RemoveResist("lunar_aligned", item, "rf_coverage_specials")
        else
            s.resist:AddResist("lunar_aligned", item, 1 - s.E, "rf_coverage_specials")
        end
    elseif k == "lunge_cooldown" then
        hook(s, c.rechargeable, "Discharge", "rechargeable", function(original, active)
            return function(component, time, ...)
                return original(component, active() and type(time) == "number" and time * (1 - s.E) or time, ...)
            end
        end)
    elseif k == "native_buff_wear" or k == "nabbag_wear" then
        if c.weapon ~= nil then
            hook(s, c.weapon, "OnAttack", "weapon", function(original, active)
                return function(component, ...)
                    local should = active()
                        and s.E > 0
                        and (
                            k == "native_buff_wear" and item._bonusenabled == true
                            or k == "nabbag_wear" and item.nabbag_size ~= nil and item.nabbag_size ~= "_empty"
                        )
                    if not should then
                        return original(component, ...)
                    end
                    return scope(c.finiteuses, "Use", function(amount, ...)
                        return type(amount) == "number" and amount > 0 and amount * (1 - s.E) or amount, ...
                    end, original, component, ...)
                end
            end)
        end
    elseif k == "thorn_echo" or k == "fire_echo" then
        local nextowner = owner(item)
        if nextowner ~= s.bound then
            if s.bound ~= nil then
                item:RemoveEventCallback("attacked", s.reactive, s.bound)
                item:RemoveEventCallback("blocked", s.reactive, s.bound)
            end
            s.bound = nextowner
            s.reactive = function(player, data)
                if
                    not s.enabled
                    or s.B == 0
                    or owner(item) ~= player
                    or data == nil
                    or data.redirected
                    or GetTime() < s.next_echo
                then
                    return
                end
                local target = data.attacker
                local w = data.weapon
                local wc = w and w.components
                if wc ~= nil and (wc.projectile ~= nil or wc.weapon ~= nil and wc.weapon.projectile ~= nil) then
                    return
                end
                if not eligible_enemy(player, target) then
                    return
                end
                if k == "thorn_echo" and item._cdtask == nil then
                    return
                end
                if
                    k == "fire_echo"
                    and (
                        target:HasTag("thorny")
                        or target.components.burnable == nil
                        or not target.components.burnable:IsBurning()
                    )
                then
                    return
                end
                s.next_echo = GetTime() + 3
                local base = k == "thorn_echo" and TUNING.ARMORBRAMBLE_DMG or 10
                target.components.combat:GetAttacked(player, base * s.B, nil, nil, nil)
            end
            if nextowner ~= nil then
                item:ListenForEvent("attacked", s.reactive, nextowner)
                item:ListenForEvent("blocked", s.reactive, nextowner)
            end
        end
        if not s.events_installed then
            s.events_installed = true
            item:ListenForEvent("equipped", function()
                if s.enabled then
                    M.Apply(identity)
                end
            end)
            item:ListenForEvent("unequipped", function()
                if s.enabled then
                    M.Apply(identity)
                end
            end)
        end
    else
        hook(s, c.armor, "TakeDamage", "armor", function(original, active)
            return function(component, amount, ...)
                if active() and type(amount) == "number" and amount > 0 and wear_predicate(k, item) then
                    amount = amount * (1 - s.E)
                end
                return original(component, amount, ...)
            end
        end)
    end
    return true
end

return M
