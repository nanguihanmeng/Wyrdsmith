-- P6-03 restricted upgrade identity inheritance.
--
-- Server-side bridge between the two native item-transformation paths only:
--   * spear_wathgrithr_lightning  --(upgradeable.onupgradefn)-->  spear_wathgrithr_lightning_charged
--   * armor_lunarplant            --(crafting material)------->  armor_lunarplant_husk
--
-- This module NEVER rolls a new quality/strength. It re-encodes the source
-- identity onto the target only when the native path itself already proves the
-- two entities are the same item across a form change. Any pair outside
-- M.PAIRS is rejected; the source is never mutated in place.
--
-- Final location: scripts/randomforge/equipment/upgrade_identity.lua
-- Rules/Identity component live outside this file. The owning integration is
-- expected to:
--   * add target/base prefab profiles so Rules.NewRecord(target_prefab) works,
--   * allow record.versions.identity_upgrade == M.version in Rules.IsKnownVersions,
--   * keep Rules.IsCraft from sampling these upgrade-only products,
--   * call M.OnSpawn(inst) then M.Install(inst) after AddComponent("rf_identity").

local Rules = require("randomforge/equipment/quality_rules")
local Durability = require("randomforge/equipment/durability")

local M = {
    version = "equipment-upgrade-identity-1.0",
}

-- Exact, closed set of supported native transformation pairs. No other prefab
-- pair may transfer an identity through this module.
M.PAIRS = {
    spear_wathgrithr_lightning = "spear_wathgrithr_lightning_charged",
    armor_lunarplant = "armor_lunarplant_husk",
}

local SPEAR_SOURCE = "spear_wathgrithr_lightning"
local HUSK_TARGET = "armor_lunarplant_husk"
local HUSK_MATERIAL = "armor_lunarplant"

local unpack = unpack or table.unpack

local function pack(...)
    return { n = select("#", ...), ... }
end

local function is_server()
    return type(TheWorld) == "table" and TheWorld.ismastersim == true
end

local function valid_entity(e)
    return type(e) == "table" and type(e.IsValid) == "function" and e:IsValid()
end

-- Percent of the target's own native/enhanced progress component. The target
-- item is freshly created by the native path, so this is normally full.
local function component_percent(inst)
    local c = inst.components
    if type(c) ~= "table" then
        return nil
    end
    if c.armor ~= nil and type(c.armor.GetPercent) == "function" then
        return c.armor:GetPercent()
    end
    if c.finiteuses ~= nil and type(c.finiteuses.GetPercent) == "function" then
        return c.finiteuses:GetPercent()
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Upgrade context stack (LIFO). Only pushed by the spear-upgrade wrapper and
-- only read by M.OnSpawn. The husk path transfers directly, without a frame.

local context = {}

local function context_push(frame)
    context[#context + 1] = frame
end

local function context_pop(frame)
    local n = #context
    if n > 0 and context[n] == frame then
        context[n] = nil
        return
    end
    for i = n, 1, -1 do
        if context[i] == frame then
            table.remove(context, i)
            return
        end
    end
end

-- ---------------------------------------------------------------------------
-- Identity transfer

-- Transfer(source, target): copy the source identity onto the target.
-- Returns (bool ok, string reason).
function M.Transfer(source, target)
    if not is_server() then
        return false, "server only"
    end
    if not valid_entity(source) or not valid_entity(target) then
        return false, "invalid entity"
    end

    local expected = M.PAIRS[source.prefab]
    if expected == nil or expected ~= target.prefab then
        return false, "not an upgrade pair"
    end

    local sc = source.components
    local tc = target.components
    local si = type(sc) == "table" and sc.rf_identity or nil
    local ti = type(tc) == "table" and tc.rf_identity or nil
    if si == nil then
        return false, "source missing rf_identity"
    end
    if ti == nil then
        return false, "target missing rf_identity"
    end

    -- Never overwrite an existing target identity or quarantine.
    if ti:IsAssigned() or ti:IsQuarantined() then
        return false, "target already has identity"
    end

    -- Quarantined source: carry the unknown-rule blob across untouched. The
    -- target must end up quarantined too (native attributes only); we never
    -- launder it into a legal tier. The carry is verified, not assumed.
    if si:IsQuarantined() then
        local payload = Rules.Copy(si.quarantine)
        if Rules.ValidateRecord(payload, target.prefab) then
            payload = { schema = "quarantined", reason = "upgrade source quarantined", payload = payload }
        end
        ti:OnLoad(payload)
        ti:LoadPostPass()
        if ti:IsAssigned() then
            return false, "quarantine laundered into assigned identity"
        end
        if not ti:IsQuarantined() then
            return false, "quarantine did not carry to target"
        end
        if sc.rf_history ~= nil and tc.rf_history ~= nil then
            tc.rf_history:OnLoad(sc.rf_history:OnSave())
        end
        return true, "quarantined source"
    end

    if not si:IsAssigned() then
        -- Unassigned source: leave the target unassigned (its OnSave stays nil).
        -- No sampling, no default identity.
        return false, "unassigned source"
    end

    local old = si.record

    -- Validate the SOURCE record against its own prefab profile BEFORE
    -- re-encoding. A malformed, future-rule or wrong-profile source must be
    -- rejected outright and must never be re-encoded into a legal target
    -- record (no laundering). Rules.ValidateRecord returns (bool, reason).
    local valid, reason = Rules.ValidateRecord(old, source.prefab)
    if not valid then
        return false, "invalid source record: " .. tostring(reason)
    end

    local old_versions = type(old.versions) == "table" and old.versions or {}

    -- Re-encode: same quality/strength, target prefab profile. No RNG.
    local record = Rules.NewRecord(old.quality, old.strength, target.prefab)
    record.terminal_forge = old.terminal_forge
    record.ledger_id = old.ledger_id
    record.ledger_day = old.ledger_day
    record.ledger_checked = old.ledger_checked
    record.meteor_refine = old.meteor_refine
    record.meteor_refine2 = old.meteor_refine2
    record.meteor_refine3 = old.meteor_refine3
    record.meteor_slots = old.meteor_slots
    record.versions.identity_upgrade = M.version
    -- An upgrade must not silently opt a pre-supplement item into new traits.
    if old_versions.coverage_specials == nil then
        record.versions.coverage_specials = nil
    end

    if old_versions.strength_durability == nil then
        -- Legacy source without the D44 marker must not silently gain the
        -- durability profile on the target.
        record.versions.strength_durability = nil
        record.durability = nil
    end
    if Durability.ReforgeCount(old) > 0 then
        record.versions.reforge_durability = old_versions.reforge_durability
        record.reforges = old.reforges
        record.reforge_legacy_count = old.reforge_legacy_count
    end
    if Durability.TracksProgress(record, target.prefab) then
        -- Percent comes from the target's own native component (factory full),
        -- never from the source. The spear's native callback subsequently does
        -- SetPercent(source) anyway; the husk native craft is full.
        local percent = component_percent(target)
        record.durability = { schema = 1, percent = percent ~= nil and percent or 1 }
    end

    if old_versions.planar_defense == nil then
        -- Same reasoning for the planar rule marker (D52/rule A).
        record.versions.planar_defense = nil
    end

    ti:OnLoad(record)
    ti:LoadPostPass()

    -- Never report success unconditionally. The target's own OnLoad/LoadPostPass
    -- may have rejected the record or quarantined it (e.g. a native component it
    -- could not apply). That evidence is left in place; we only read it back.
    if ti:IsQuarantined() then
        return false, "target quarantined after load"
    end
    if not ti:IsAssigned() then
        return false, "target not assigned after load"
    end
    local loaded = ti.record
    if type(loaded) ~= "table" then
        return false, "target identity unreadable after load"
    end
    if loaded.quality ~= old.quality or loaded.strength ~= old.strength then
        return false, "target identity mismatch"
    end
    if not (type(loaded.versions) == "table" and loaded.versions.identity_upgrade == M.version) then
        return false, "identity_upgrade marker missing"
    end
    if sc.rf_history ~= nil and tc.rf_history ~= nil then
        tc.rf_history:OnLoad(sc.rf_history:OnSave())
    end
    require("randomforge/history/boss_history").TransferWeapon(source, target)
    return true, "upgraded"
end

-- ---------------------------------------------------------------------------
-- OnSpawn: consumed by the target prefab's post-init while a spear upgrade is
-- running. Only the top frame with a matching target prefab is consumed, once.

function M.OnSpawn(target)
    if type(target) ~= "table" then
        return false, "invalid target"
    end
    local frame = context[#context]
    if frame == nil then
        return false, "no active upgrade context"
    end
    if frame.consumed then
        return false, "upgrade context already consumed"
    end
    if target.prefab ~= frame.target_prefab then
        return false, "spawn does not match upgrade context"
    end
    -- Consume before attempting the transfer so a second same-name spawn in the
    -- same frame cannot inherit anything, success or failure alike.
    frame.consumed = true
    if not valid_entity(frame.source) then
        return false, "source unavailable"
    end
    return M.Transfer(frame.source, target)
end

-- ---------------------------------------------------------------------------
-- Install

-- Cleanup for the spear-source hook. The retained wrapper closure is
-- NEUTRALIZED first (hook.active = false): even if another wrapper now sits on
-- top of ours, calling through it forwards straight to the original with no
-- context push, so a stale closure cannot transfer an identity after cleanup.
-- Only restores the native callback if our wrapper is still the current one;
-- another mod's wrapper is left untouched, and only our own event listener is
-- removed.
function M._CleanupSource(inst)
    local hook = inst._rf_upgrade_identity
    if hook == nil then
        return
    end
    inst._rf_upgrade_identity = nil
    hook.active = false
    local up = hook.component
    if up ~= nil and up.onupgradefn == hook.wrapper then
        up:SetOnUpgradeFn(hook.original)
    end
    if type(inst.RemoveEventCallback) == "function" then
        inst:RemoveEventCallback("onremove", hook.onremove)
    end
end

local function install_upgrade_source(inst)
    local up = inst.components and inst.components.upgradeable
    if up == nil then
        return false, "no upgradeable component"
    end
    if inst._rf_upgrade_identity ~= nil then
        return true, "already installed"
    end
    local original = up.onupgradefn
    if type(original) ~= "function" then
        return false, "native upgrade callback missing"
    end
    local target_prefab = M.PAIRS[inst.prefab]
    if target_prefab == nil then
        return false, "not a supported upgrade source"
    end

    local hook = { component = up, original = original, wrapper = nil, active = true }

    local wrapper = function(...)
        -- After cleanup the retained closure must be inert: forward to the
        -- original directly, without pushing an upgrade context frame.
        if not hook.active then
            return original(...)
        end
        local frame = { source = inst, target_prefab = target_prefab, consumed = false }
        context_push(frame)
        -- pcall so the frame is always popped, even when the native callback
        -- raises. Return values (including nil holes) are forwarded verbatim;
        -- the original error is re-raised afterwards.
        local results = pack(pcall(original, ...))
        context_pop(frame)
        if not results[1] then
            error(results[2], 0)
        end
        return unpack(results, 2, results.n)
    end
    hook.wrapper = wrapper

    up:SetOnUpgradeFn(wrapper)
    hook.onremove = function()
        M._CleanupSource(inst)
    end
    inst._rf_upgrade_identity = hook
    inst:ListenForEvent("onremove", hook.onremove)
    return true, "installed"
end

-- Resolve a single, unambiguous armor_lunarplant material entity with total
-- amount exactly 1. Empty, multi-source, non-1 totals and invalid entities all
-- fail closed; the first hash iteration value is never taken by default.
function M.TransferFromMaterials(target, materials)
    if not valid_entity(target) then
        return false, "invalid target"
    end
    local bucket = type(materials) == "table" and materials[HUSK_MATERIAL] or nil
    if type(bucket) ~= "table" then
        return false, "no lunarplant material"
    end
    local source, count, total = nil, 0, 0
    for entity, amount in pairs(bucket) do
        count = count + 1
        if count > 1 then
            return false, "ambiguous material source"
        end
        if type(amount) ~= "number" then
            return false, "invalid material amount"
        end
        total = total + amount
        source = entity
    end
    if count ~= 1 then
        return false, "no material source"
    end
    if total ~= 1 then
        return false, "unexpected material total"
    end
    if not valid_entity(source) then
        return false, "invalid material source"
    end
    if source.prefab ~= HUSK_MATERIAL then
        return false, "wrong material source prefab"
    end
    return M.Transfer(source, target)
end

local function install_husk_target(inst)
    if inst._rf_upgrade_prebuilt ~= nil then
        return true, "already installed"
    end
    local original = inst.onPreBuilt
    local wrapper = function(self, builder, materials, recipe)
        -- The recipe must be the husk product in BOTH fields. Requiring only one
        -- of name/product would let a same-name or same-product foreign recipe
        -- slip the transfer through.
        if
            self ~= nil
            and self.prefab == HUSK_TARGET
            and type(recipe) == "table"
            and recipe.name == HUSK_TARGET
            and recipe.product == HUSK_TARGET
        then
            -- Transfer before the builder consumes the material. Repeated calls
            -- cannot re-roll or overwrite: M.Transfer rejects an assigned target.
            M.TransferFromMaterials(self, materials)
        end
        if original ~= nil then
            return original(self, builder, materials, recipe)
        end
    end
    inst.onPreBuilt = wrapper
    inst._rf_upgrade_prebuilt = { original = original, wrapper = wrapper }
    return true, "installed"
end

-- Install(inst): exactly two entry points.
--   * spear_wathgrithr_lightning -> wrap upgradeable.onupgradefn
--   * armor_lunarplant_husk      -> wrap onPreBuilt
function M.Install(inst)
    if type(inst) ~= "table" then
        return false, "invalid instance"
    end
    if not is_server() then
        return false, "server only"
    end
    if inst.prefab == SPEAR_SOURCE then
        return install_upgrade_source(inst)
    elseif inst.prefab == HUSK_TARGET then
        return install_husk_target(inst)
    end
    return false, "no upgrade identity hook for prefab"
end

return M
