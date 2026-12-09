-- randomforge/equipment/coverage_specials.lua
--
-- P7-04 "crafted combat specials" coverage module (proposal artifact).
-- Lua 5.1.  No game/production dependencies; every game global is optional
-- and guarded.  Does not modify TUNING, does not patch vanilla scripts,
-- does not add save state.
--
-- Lua 5.1 correction: functions are NOT tables and cannot carry fields, and
-- rawget/rawset reject a function argument (error #1 to rawget:
-- "table expected, got function").  All wrapper metadata therefore lives in a
-- module-local weak-keyed registry (fn_meta) keyed by the wrapper function
-- itself.  No debug.setmetatable, no global function metatable and no
-- rawget/rawset override is used anywhere; rawget/rawset are only ever applied
-- to real tables (component instances and plain field tables).
--
-- Integration contract (see task):
--   identity.inst        : real entity (has .components, .prefab)
--   identity.record      : { quality=1..8, strength=0..10, versions={...} }
--   identity.quarantine  : quarantine payload or nil
-- Production runs ordinary Q*S / armor / capacity / planar rules first, then
-- calls Specials.CanApply(identity) and Specials.Apply(identity); on
-- downgrade / quarantine / cleanup it calls Specials.Remove(identity).
-- Apply and Remove are idempotent.  Old wrappers that another system placed
-- on top of ours are preserved; our own stale wrappers (tracked in fn_meta)
-- are always neutralised, even when an external wrapper captured a reference
-- to them.  Every installed closure consults a live enable flag before it
-- changes behaviour.

local Rules = require("randomforge/equipment/coverage_special_rules")

local Specials = {}
Specials.version = Rules.version

local unpack = table.unpack or unpack

----------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------

-- Packing with an explicit count so trailing nils and multiple returns survive.
local function pack(...)
    return { n = select("#", ...), ... }
end

-- Module-local weak-key metadata registry, keyed by wrapper function.
local fn_meta = setmetatable({}, { __mode = "k" })

local function meta_of(fn)
    if type(fn) ~= "function" then
        return nil
    end
    return fn_meta[fn]
end

-- True when fn is a wrapper this module installed for `key`.
local function is_our_wrapper(fn, key)
    local m = meta_of(fn)
    return m ~= nil and m.key == key
end

-- Flip a registered wrapper's live enable flag (no-op for foreign functions).
local function set_enabled(fn, enabled)
    local m = meta_of(fn)
    if m ~= nil then
        m.enabled = enabled and true or false
    end
end

-- Neutralise any wrapper this module registered (possibly from an earlier
-- Apply at another tier, or a legacy wrapper object retained externally) so it
-- becomes a pure pass-through.  Foreign functions are left untouched: with a
-- module-local registry only our own wrapper objects can be recognised, which
-- is why the former "function carries a metadata attribute" behaviour is gone.
local function neutralise_fn(fn)
    set_enabled(fn, false)
end

local function resolve_field(comp, name)
    if type(comp) ~= "table" then
        return nil
    end
    local v = rawget(comp, name)
    if v == nil then
        v = comp[name]
    end
    return v
end

local function resolve_fn(comp, name)
    local f = resolve_field(comp, name)
    return type(f) == "function" and f or nil
end

local function resolve_value(comp, name)
    return resolve_field(comp, name)
end

-- Per-identity bookkeeping.  Weak keys so a dropped identity never leaks.
local states = setmetatable({}, { __mode = "k" })

-- Synchronous "this tentacle was spawned by this ruins_bat" context.
local summon_ctx = nil

----------------------------------------------------------------------------
-- scoped shims (single synchronous call scope, always restored)
----------------------------------------------------------------------------

-- Every shim is built by a maker returning function(orig, scope) -> shim.
-- The shim checks scope.active on every call, so if the native callback (or an
-- external wrapper around it) captured the shim while it was installed, the
-- captured copy becomes a pure pass-through once the scope ends.
local function make_positive_shim(factor)
    return function(orig, scope)
        return function(self, amount, ...)
            if scope.active and type(amount) == "number" and amount > 0 then
                amount = amount * factor
            end
            return orig(self, amount, ...)
        end
    end
end

local function make_negative_shim(factor)
    return function(orig, scope)
        return function(self, amount, ...)
            if scope.active and type(amount) == "number" and amount < 0 then
                amount = amount * factor
            end
            return orig(self, amount, ...)
        end
    end
end

local function make_plain_shim(factor)
    return function(orig, scope)
        return function(self, amount, ...)
            if scope.active and type(amount) == "number" then
                amount = amount * factor
            end
            return orig(self, amount, ...)
        end
    end
end

local function make_use_shim(factor)
    return function(orig, scope)
        return function(self, num, ...)
            if not scope.active then
                return orig(self, num, ...)
            end
            local n = (type(num) == "number") and num or 1
            return orig(self, n * factor, ...)
        end
    end
end

-- Temporarily replace comp[field] with make_shim(orig, scope); run fn(); always
-- restore, and clear the scope even if fn() raises (so a failing native
-- callback can never leak an active scope).  Returns fn()'s results with
-- trailing nil / count preserved.
local function with_shim(comp, field, make_shim, fn)
    local had = rawget(comp, field) ~= nil
    local orig = resolve_field(comp, field)
    local scope = { active = true }
    local shim = make_shim(orig, scope)
    rawset(comp, field, shim)

    local r = pack(pcall(fn))

    scope.active = false
    if rawget(comp, field) == shim then
        if had then
            rawset(comp, field, orig)
        else
            rawset(comp, field, nil)
        end
    end

    if not r[1] then
        error(r[2], 0)
    end
    return unpack(r, 2, r.n)
end

----------------------------------------------------------------------------
-- wrapper installation
----------------------------------------------------------------------------

-- Install (or re-enable) a wrapper on comp[method].  The wrapper is a single
-- generic vararg function, so it works both for class methods called as
-- comp:m(...) and for plain function fields called as comp.fn(...).
-- apply_fn receives (orig, ...) where "..." are the wrapper's call arguments,
-- so a method applier simply names its first parameter `self`.
-- Returns wrapper, is_new.
local function install_method(comp, method, key, state, apply_fn)
    local cur = resolve_field(comp, method)

    if is_our_wrapper(cur, key) then
        local md = meta_of(cur)
        md.enabled = true
        md.state = state
        md.apply_fn = apply_fn
        return cur, false
    end

    -- Anything else that is one of ours (different key / earlier tier) must not
    -- stay active underneath the new wrapper.
    neutralise_fn(cur)

    local orig = cur
    if type(orig) ~= "function" then
        return nil, false
    end

    local wrapper
    wrapper = function(...)
        local md = fn_meta[wrapper]
        if
            md ~= nil
            and md.enabled
            and md.state ~= nil
            and md.state.enabled
            and (md.slot == nil or md.inst.components[md.slot] == md.comp and not md.inst:HasTag("broken"))
        then
            return md.apply_fn(md.orig, ...)
        end
        return orig(...)
    end

    fn_meta[wrapper] = {
        key = key,
        orig = orig,
        enabled = true,
        state = state,
        apply_fn = apply_fn,
        method = method,
    }
    rawset(comp, method, wrapper)
    return wrapper, true
end

----------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------

local function key_for(state, effect)
    return Rules.version .. "|" .. tostring(state.prefab) .. "|" .. effect
end

local function install_tracked(state, inst, slot, method, effect, apply_fn)
    local comp = inst.components[slot]
    if type(comp) ~= "table" then
        return false
    end
    for i = 1, #state.wrappers do
        local w = state.wrappers[i]
        if w.comp == comp and w.method == method and resolve_field(comp, method) ~= w.wrapper then
            neutralise_fn(w.wrapper)
        end
    end
    local wrapper, is_new = install_method(comp, method, key_for(state, effect), state, apply_fn)
    if wrapper == nil then
        return false
    end
    local metadata = meta_of(wrapper)
    metadata.slot = slot
    metadata.inst = inst
    metadata.comp = comp
    if is_new then
        table.insert(state.wrappers, { comp = comp, slot = slot, method = method, wrapper = wrapper })
    end
    return true
end

-- Additive value change (whip ranges).  Idempotent per component instance; the
-- restore closure runs at most once.
local function record_additive(state, inst, slot, field, delta)
    local comp = inst.components[slot]
    if type(comp) ~= "table" then
        return false
    end
    state.values[comp] = state.values[comp] or {}
    if state.values[comp][field] ~= nil then
        return true
    end
    local orig = resolve_value(comp, field)
    if type(orig) ~= "number" then
        return false
    end
    local rec = { slot = slot, field = field, done = false }
    rec.restore = function()
        if not rec.done then
            rec.done = true
            local cur = comp[field]
            if type(cur) == "number" then
                comp[field] = cur - delta
            end
        end
    end
    state.values[comp][field] = rec
    comp[field] = orig + delta
    return true
end

-- Multiplicative value change guarded by sign.  Restores the original value.
local function record_scaled(state, inst, slot, field, factor, sign)
    local comp = inst.components[slot]
    if type(comp) ~= "table" then
        return false
    end
    state.values[comp] = state.values[comp] or {}
    if state.values[comp][field] ~= nil then
        return true
    end
    local had = rawget(comp, field) ~= nil
    local orig = resolve_value(comp, field)
    if type(orig) ~= "number" then
        return false
    end
    if sign == "neg" and orig >= 0 then
        return false
    end
    if sign == "pos" and orig <= 0 then
        return false
    end
    local rec = { slot = slot, field = field, done = false }
    rec.restore = function()
        if not rec.done then
            rec.done = true
            if had then
                comp[field] = orig
            else
                rawset(comp, field, nil)
            end
        end
    end
    state.values[comp][field] = rec
    comp[field] = orig * factor
    return true
end

-- Multiplicative change over a resolved base (native value or a fallback such
-- as a TUNING default).  Restores the raw original (possibly nil).
local function record_resolved_scale(state, inst, slot, field, factor, resolve)
    local comp = inst.components[slot]
    if type(comp) ~= "table" then
        return false
    end
    state.values[comp] = state.values[comp] or {}
    if state.values[comp][field] ~= nil then
        return true
    end
    local had = rawget(comp, field) ~= nil
    local orig = resolve_value(comp, field)
    local base = resolve(orig)
    if type(base) ~= "number" then
        return false
    end
    local rec = { slot = slot, field = field, done = false }
    rec.restore = function()
        if not rec.done then
            rec.done = true
            if had then
                comp[field] = orig
            else
                rawset(comp, field, nil)
            end
        end
    end
    state.values[comp][field] = rec
    comp[field] = base * factor
    return true
end

----------------------------------------------------------------------------
-- per-kind appliers.  Each returns a boolean; false means "not installed
-- (fully) here" and Apply will roll the partial effects back.
----------------------------------------------------------------------------

local function apply_summon_echo(state, inst, m)
    state.factor = 1 + m
    return install_tracked(
        state,
        inst,
        "weapon",
        "OnAttack",
        "summon",
        function(orig, self, attacker, target, projectile)
            local prev = summon_ctx
            summon_ctx = { state = state }
            local r = pack(pcall(orig, self, attacker, target, projectile))
            summon_ctx = prev
            if not r[1] then
                error(r[2], 0)
            end
            return unpack(r, 2, r.n)
        end
    )
end

local function apply_lifesteal_echo(state, inst, m)
    local factor = 1 + m
    return install_tracked(
        state,
        inst,
        "weapon",
        "OnAttack",
        "lifesteal",
        function(orig, self, attacker, target, projectile)
            local health = type(attacker) == "table"
                    and type(attacker.components) == "table"
                    and attacker.components.health
                or nil
            if type(health) ~= "table" or resolve_fn(health, "DoDelta") == nil then
                return orig(self, attacker, target, projectile)
            end
            return with_shim(health, "DoDelta", make_positive_shim(factor), function()
                return orig(self, attacker, target, projectile)
            end)
        end
    )
end

local function apply_range_extend(state, inst, m)
    local ok_attack = record_additive(state, inst, "weapon", "attackrange", m)
    local ok_hit = record_additive(state, inst, "weapon", "hitrange", m)
    if not (ok_attack and ok_hit) then
        return false
    end
    return install_tracked(state, inst, "weapon", "SetRange", "range", function(orig, self, attack, hit)
        if type(attack) ~= "number" then
            return orig(self, attack, hit)
        end
        local newhit = (type(hit) == "number") and (hit + m) or nil
        return orig(self, attack + m, newhit)
    end)
end

local function apply_wet_electric(state, inst, m)
    local factor = 1 + m
    return record_resolved_scale(state, inst, "weapon", "electric_wet_damage_mult", factor, function(raw)
        if type(raw) == "number" then
            return raw
        end
        local tuning = rawget(_G, "TUNING")
        if type(tuning) == "table" and type(tuning.ELECTRIC_WET_DAMAGE_MULT) == "number" then
            return tuning.ELECTRIC_WET_DAMAGE_MULT
        end
        return nil
    end)
end

local function apply_fuel_thrift(state, inst, m)
    local factor = 1 - m
    return install_tracked(state, inst, "weapon", "OnAttack", "fuel", function(orig, self, attacker, target, projectile)
        local fueled = inst.components.fueled
        if type(fueled) ~= "table" or resolve_fn(fueled, "DoDelta") == nil then
            return orig(self, attacker, target, projectile)
        end
        return with_shim(fueled, "DoDelta", make_negative_shim(factor), function()
            return orig(self, attacker, target, projectile)
        end)
    end)
end

local function apply_attack_wear_thrift(state, inst, m)
    local factor = 1 - m
    return install_tracked(state, inst, "weapon", "OnAttack", "wear", function(orig, self, attacker, target, projectile)
        local finiteuses = inst.components.finiteuses
        local level = inst.level
        if
            type(finiteuses) ~= "table"
            or resolve_fn(finiteuses, "Use") == nil
            or type(level) ~= "number"
            or level <= 1
        then
            return orig(self, attacker, target, projectile)
        end
        return with_shim(finiteuses, "Use", make_use_shim(factor), function()
            return orig(self, attacker, target, projectile)
        end)
    end)
end

local function find_spell_field(comp)
    if type(comp) ~= "table" then
        return nil
    end
    local candidates = { "spell", "spellfn" }
    for i = 1, #candidates do
        if resolve_fn(comp, candidates[i]) ~= nil then
            return candidates[i]
        end
    end
    return nil
end

local function apply_spell_wear_thrift(state, inst, m)
    local factor = 1 - m
    local field = find_spell_field(inst.components.spellcaster)
    if field == nil then
        return false
    end
    return install_tracked(state, inst, "spellcaster", field, "spell", function(orig, ...)
        local finiteuses = inst.components.finiteuses
        if type(finiteuses) ~= "table" or resolve_fn(finiteuses, "Use") == nil then
            return orig(unpack(pack(...), 1, select("#", ...)))
        end
        local a = pack(...)
        return with_shim(finiteuses, "Use", make_use_shim(factor), function()
            return orig(unpack(a, 1, a.n))
        end)
    end)
end

local function apply_conditional_wear_thrift(state, inst, m)
    local factor = 1 - m
    return install_tracked(
        state,
        inst,
        "weapon",
        "OnAttack",
        "condwear",
        function(orig, self, attacker, target, projectile)
            local bonus = 1
            local dtb = inst.components.damagetypebonus
            if type(dtb) == "table" and type(target) == "table" and resolve_fn(dtb, "GetBonus") ~= nil then
                local okc, v = pcall(dtb.GetBonus, dtb, target)
                if okc and type(v) == "number" then
                    bonus = v
                end
            end
            local finiteuses = inst.components.finiteuses
            if bonus <= 1 or type(finiteuses) ~= "table" or resolve_fn(finiteuses, "Use") == nil then
                return orig(self, attacker, target, projectile)
            end
            return with_shim(finiteuses, "Use", make_use_shim(factor), function()
                return orig(self, attacker, target, projectile)
            end)
        end
    )
end

local function apply_dapper_negative(state, inst, m)
    return record_scaled(state, inst, "equippable", "dapperness", 1 - m, "neg")
end

local function apply_dapper_positive(state, inst, m)
    return record_scaled(state, inst, "equippable", "dapperness", 1 + m, "pos")
end

local function apply_sanity_thrift(state, inst, m)
    local factor = 1 - m
    return install_tracked(state, inst, "armor", "ontakedamage", "sanity", function(orig, armor_inst, damage)
        local owner = type(armor_inst) == "table"
                and type(armor_inst.components) == "table"
                and armor_inst.components.inventoryitem
                and armor_inst.components.inventoryitem.owner
            or nil
        local sanity = type(owner) == "table" and type(owner.components) == "table" and owner.components.sanity or nil
        if type(sanity) ~= "table" or resolve_fn(sanity, "DoDelta") == nil then
            return orig(armor_inst, damage)
        end
        return with_shim(sanity, "DoDelta", make_negative_shim(factor), function()
            return orig(armor_inst, damage)
        end)
    end)
end

local function apply_resist_wear_thrift(state, inst, m)
    local factor = 1 - m
    return install_tracked(state, inst, "resistance", "onresistdamage", "resist", function(orig, hat_inst, damage, ...)
        local extra = pack(...)
        local armor = type(hat_inst) == "table" and type(hat_inst.components) == "table" and hat_inst.components.armor
            or nil
        if type(armor) ~= "table" or resolve_fn(armor, "TakeDamage") == nil then
            return orig(hat_inst, damage, unpack(extra, 1, extra.n))
        end
        return with_shim(armor, "TakeDamage", make_plain_shim(factor), function()
            return orig(hat_inst, damage, unpack(extra, 1, extra.n))
        end)
    end)
end

local function apply_waterproof_extend(state, inst, m)
    local wp = inst.components.waterproofer
    if type(wp) ~= "table" then
        return false
    end
    state.values[wp] = state.values[wp] or {}
    local field = "effectiveness"
    if state.values[wp][field] ~= nil then
        return true
    end

    local had = rawget(wp, field) ~= nil
    local orig_field = resolve_value(wp, field)
    local base = orig_field
    local getter = resolve_fn(wp, "GetEffectiveness")
    if type(base) ~= "number" and getter ~= nil then
        local okc, v = pcall(getter, wp)
        if okc and type(v) == "number" then
            base = v
        end
    end
    if type(base) ~= "number" then
        return false
    end

    local setter = resolve_fn(wp, "SetEffectiveness")
    local newval = base + (1 - base) * m

    local rec = { slot = "waterproofer", field = field, done = false }
    rec.restore = function()
        if rec.done then
            return
        end
        rec.done = true
        if setter ~= nil then
            pcall(setter, wp, base)
        end
        if had then
            wp[field] = orig_field
        else
            rawset(wp, field, nil)
        end
    end
    state.values[wp][field] = rec

    if setter ~= nil then
        setter(wp, newval)
    end
    wp[field] = newval
    return true
end

----------------------------------------------------------------------------
-- dispatch
----------------------------------------------------------------------------

local APPLIERS = {
    summon_echo = apply_summon_echo,
    lifesteal_echo = apply_lifesteal_echo,
    range_extend = apply_range_extend,
    wet_electric = apply_wet_electric,
    fuel_thrift = apply_fuel_thrift,
    attack_wear_thrift = apply_attack_wear_thrift,
    spell_wear_thrift = apply_spell_wear_thrift,
    conditional_wear_thrift = apply_conditional_wear_thrift,
    dapper_negative = apply_dapper_negative,
    dapper_positive = apply_dapper_positive,
    sanity_thrift = apply_sanity_thrift,
    resist_wear_thrift = apply_resist_wear_thrift,
    waterproof_extend = apply_waterproof_extend,
}

local function multiplier_for(scale, q)
    if scale == "bonus" then
        return Rules.Bonus(q)
    elseif scale == "economy" then
        return Rules.Economy(q)
    elseif scale == "range" then
        return Rules.Range(q)
    end
    return nil
end

-- Structural requirements.  A missing native component means "not covered",
-- never a crash and never an effect on an unrelated item.
local function has_required(inst, profile)
    local c = inst.components
    local kind = profile.kind

    if
        kind == "summon_echo"
        or kind == "lifesteal_echo"
        or kind == "fuel_thrift"
        or kind == "attack_wear_thrift"
        or kind == "conditional_wear_thrift"
    then
        return type(c.weapon) == "table" and resolve_fn(c.weapon, "OnAttack") ~= nil
    elseif kind == "range_extend" then
        return type(c.weapon) == "table"
            and resolve_fn(c.weapon, "SetRange") ~= nil
            and type(resolve_value(c.weapon, "attackrange")) == "number"
    elseif kind == "wet_electric" then
        return type(c.weapon) == "table"
    elseif kind == "spell_wear_thrift" then
        return type(c.spellcaster) == "table"
            and find_spell_field(c.spellcaster) ~= nil
            and type(c.finiteuses) == "table"
            and resolve_fn(c.finiteuses, "Use") ~= nil
    elseif kind == "dapper_negative" or kind == "dapper_positive" then
        return type(c.equippable) == "table" and type(resolve_value(c.equippable, "dapperness")) == "number"
    elseif kind == "sanity_thrift" then
        return type(c.armor) == "table" and resolve_fn(c.armor, "ontakedamage") ~= nil
    elseif kind == "resist_wear_thrift" then
        return type(c.resistance) == "table"
            and resolve_fn(c.resistance, "onresistdamage") ~= nil
            and type(c.armor) == "table"
            and resolve_fn(c.armor, "TakeDamage") ~= nil
    elseif kind == "waterproof_extend" then
        return type(c.waterproofer) == "table"
    end
    return false
end

----------------------------------------------------------------------------
-- state cleanup
----------------------------------------------------------------------------

local function neutralize_state(state)
    for i = 1, #state.wrappers do
        local w = state.wrappers[i]
        local comp = w.comp
        if comp ~= nil then
            local cur = resolve_field(comp, w.method)
            if cur == w.wrapper then
                local md = meta_of(w.wrapper)
                local orig = md and md.orig or nil
                if orig ~= nil then
                    rawset(comp, w.method, orig)
                else
                    rawset(comp, w.method, nil)
                end
            end
        end
        -- any retained reference must become a pure pass-through regardless of
        -- whether the field was ours (unlinked) or covered by an outer wrapper.
        neutralise_fn(w.wrapper)
    end
    state.wrappers = {}

    for comp, fields in pairs(state.values) do
        for field, rec in pairs(fields) do
            if rec.restore ~= nil then
                rec.restore()
            end
            fields[field] = nil
        end
        state.values[comp] = nil
    end
    state.values = {}
    state.enabled = false
    state.applied = false
end

-- Neutralise wrappers/values that belong to a component instance which is no
-- longer the live component for its slot (component rebuild after repair).
local function refresh_stale(state, inst)
    for i = 1, #state.wrappers do
        local w = state.wrappers[i]
        if inst.components[w.slot] ~= w.comp then
            neutralise_fn(w.wrapper)
        end
    end
    for comp, fields in pairs(state.values) do
        for field, rec in pairs(fields) do
            if rec.slot ~= nil and inst.components[rec.slot] ~= comp then
                if rec.restore ~= nil then
                    rec.restore()
                end
                fields[field] = nil
            end
        end
    end
end

----------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------

function Specials.CanApply(identity)
    if type(identity) ~= "table" then
        return false
    end
    if identity.quarantine ~= nil then
        return false
    end
    local inst = identity.inst
    if type(inst) ~= "table" or type(inst.components) ~= "table" then
        return false
    end
    local record = identity.record
    if type(record) ~= "table" then
        return false
    end
    if type(record.quality) ~= "number" or type(record.strength) ~= "number" then
        return false
    end
    local versions = record.versions
    if type(versions) ~= "table" or versions.coverage_specials ~= Rules.version then
        return false
    end
    local profile = Rules.Profile(inst.prefab)
    if profile == nil then
        return false
    end
    return has_required(inst, profile)
end

-- Returns the actual outcome: false when ineligible, when the applier cannot
-- install its effect, or when part of it failed (the failed partial effects are
-- rolled back before returning false).  The neutral tier is a true no-op.
function Specials.Apply(identity)
    if not Specials.CanApply(identity) then
        return false
    end

    local inst = identity.inst
    local record = identity.record
    local profile = Rules.Profile(inst.prefab)
    local q, s = record.quality, record.strength
    local m = multiplier_for(profile.scale, q)

    if m == nil or m == 0 then
        -- Neutral tier (q=1, q=2): guarantee nothing is active.  Also handles a
        -- downgrade reaching Apply without an intervening Remove.
        local existing = states[identity]
        if existing ~= nil then
            neutralize_state(existing)
        end
        return true
    end

    local state = states[identity]
    if state == nil then
        state = { identity = identity, wrappers = {}, values = {}, applied = false, enabled = false }
        states[identity] = state
    end
    state.profile = profile
    state.prefab = inst.prefab

    -- Quality/strength changed without an intervening Remove: the installed
    -- closures captured the old multiplier, so tear them down and rebuild.
    if state.applied and (state.q ~= q or state.s ~= s or state.m ~= m) then
        neutralize_state(state)
    end

    refresh_stale(state, inst)

    local applier = APPLIERS[profile.kind]
    local ok = false
    if applier ~= nil then
        ok = applier(state, inst, m) and true or false
    end

    if not ok then
        neutralize_state(state)
        state.q, state.s, state.m = q, s, m
        return false
    end

    state.enabled = true
    state.applied = true
    state.q, state.s, state.m = q, s, m
    return true
end

function Specials.Remove(identity)
    local state = states[identity]
    if state == nil then
        return
    end
    neutralize_state(state)
    states[identity] = nil
end

-- Host installs this via AddPrefabPostInit("shadowtentacle", Specials.OnSpawn).
-- Only a tentacle spawned synchronously inside this ruins_bat's native
-- Weapon.OnAttack is enhanced, and only its ordinary damage.  The enhancer
-- consults the ruins_bat state's live enabled/factor flags, so a later Remove
-- neutralises it without touching the tentacle's combat callback.
function Specials.OnSpawn(inst)
    local ctx = summon_ctx
    if ctx == nil or ctx.state == nil then
        return
    end
    local state = ctx.state
    if not state.enabled then
        return
    end
    if type(inst) ~= "table" or type(inst.components) ~= "table" then
        return
    end
    local combat = inst.components.combat
    if type(combat) ~= "table" or resolve_fn(combat, "CalcDamage") == nil then
        return
    end
    local factor = state.factor
    if type(factor) ~= "number" or factor == 1 then
        return
    end

    install_method(
        combat,
        "CalcDamage",
        Rules.version .. "|shadowtentacle|summon_damage",
        state,
        function(orig, self, target, weapon, mult)
            local damage, spdamage = orig(self, target, weapon, mult)
            if state.enabled and type(state.factor) == "number" and type(damage) == "number" then
                damage = damage * state.factor
            end
            return damage, spdamage
        end
    )
end

return Specials
