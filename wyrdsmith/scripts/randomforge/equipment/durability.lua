local CoverageProfiles = require("randomforge/equipment/coverage_profiles")

local M = {
    version = "strength-durability-1.1",
    reforge_version = "reforge-durability-1.1",
    legacy_reforge_version = "reforge-durability-1.0",
    max_reforges = 10,
}
local RECOVERY_INTERVAL = 5
local RECOVERY_PERCENT = 0.01

function M.Multiplier(strength)
    assert(
        type(strength) == "number" and strength >= 0 and strength <= 10 and strength == math.floor(strength),
        "invalid strength"
    )
    return (5 + strength) / 5
end
function M.Enabled(record)
    return type(record) == "table"
        and type(record.versions) == "table"
        and record.versions.strength_durability == M.version
end
function M.ValidReforgeCount(count)
    return type(count) == "number" and count >= 1 and count <= M.max_reforges and count == math.floor(count)
end
function M.ReforgeCount(record)
    return record and record.versions and M.IsReforgeVersion(record.versions.reforge_durability) and record.reforges
        or 0
end
function M.IsReforgeVersion(version)
    return version == M.reforge_version or version == M.legacy_reforge_version
end
local fuel_or_spoilage = {
    nightstick = true,
    lighter = true,
    hambat = true,
    pocketwatch_weapon = true,
    bugzapper = true,
    rat_whip = true,
    scallion_whip = true,
}
function M.HasReforgeGrowth(prefab)
    return not fuel_or_spoilage[prefab]
end
function M.TracksProgress(record, prefab)
    return M.Enabled(record) or (M.HasReforgeGrowth(prefab) and M.ReforgeCount(record) > 0)
end
local function growth_weight(count)
    return count + math.max(0, count - 5)
end
function M.ReforgeGrowth(record, prefab)
    if not M.HasReforgeGrowth(prefab) then
        return 0
    end
    local count = M.ReforgeCount(record)
    if count == 0 or record.versions.reforge_durability == M.legacy_reforge_version then
        return count * 0.5
    end
    if count == M.max_reforges then
        return 5
    end
    local pivot = record.reforge_legacy_count or 0
    local prior = pivot * 0.5
    local baseline = growth_weight(pivot)
    return prior + (5 - prior) * (growth_weight(count) - baseline) / (growth_weight(M.max_reforges) - baseline)
end
function M.AdvanceReforge(record, prefab)
    local count = M.ReforgeCount(record)
    if count > 0 and count < M.max_reforges and record.versions.reforge_durability == M.legacy_reforge_version then
        record.reforge_legacy_count = count
    end
    record.reforges = math.min(count + 1, M.max_reforges)
    record.versions.reforge_durability = M.reforge_version
    if M.TracksProgress(record, prefab) then
        record.durability = { schema = 1, percent = 1 }
    end
end
function M.ValidProgress(data)
    return type(data) == "table"
        and data.schema == 1
        and type(data.percent) == "number"
        and data.percent >= 0
        and data.percent <= 1
end
local function component(identity)
    local c = identity.inst.components
    if c.armor ~= nil then
        return c.armor, "armor"
    end
    if c.finiteuses ~= nil then
        return c.finiteuses, "finiteuses"
    end
end

function M.UsesSharedPerish(prefab)
    local profile = CoverageProfiles[prefab]
    return profile ~= nil and profile.shared_perish == true
end

function M.SetSharedPerishArmor(inst, armor)
    inst._rf_shared_perish_armor = armor
end

function M.ClearSharedPerishArmor(inst, armor)
    if inst._rf_shared_perish_armor ~= armor then
        return false
    end
    inst._rf_shared_perish_armor = nil
    return true
end

function M.SharedPerishable(inst)
    local armor = inst._rf_shared_perish_armor
    if armor ~= nil and armor == inst.components.armor then
        return inst.components.perishable
    end
end

local function capture(identity)
    local c, kind = component(identity)
    if c == nil then
        return nil
    end
    local state = identity._durability
    if state == nil then
        local maximum = kind == "armor" and c.maxcondition or c.total
        if type(maximum) ~= "number" or maximum <= 0 or maximum >= math.huge then
            return nil
        end
        local perish = M.SharedPerishable(identity.inst)
        state = {
            component = c,
            kind = kind,
            base = maximum,
            perish = perish,
            base_perish_time = perish and perish.perishtime,
            wear_event = perish and "perishchange" or "percentusedchange",
        }
        identity._durability = state
    end
    if state.component ~= c then
        return nil
    end
    return state
end
function M.CanApply(identity)
    return not M.TracksProgress(identity.record, identity.inst.prefab) or capture(identity) ~= nil
end
local function setmaximum(state, maximum)
    if state.kind == "armor" then
        state.component.maxcondition = maximum
        if state.perish ~= nil then
            state.perish:SetNewMaxPerishTime(state.base_perish_time * maximum / state.base)
        end
    else
        state.component:SetMaxUses(maximum)
    end
end
local function setpercent(state, percent)
    local c = state.component
    if state.kind == "armor" then
        c:SetCondition(c.maxcondition * percent)
    else
        c:SetUses(c.total * percent)
    end
end
local function stop_recovery(state)
    if state.recovery ~= nil then
        state.recovery:Cancel()
        state.recovery = nil
    end
end
local function recovery_ready(identity, state)
    return state.active
        and state.component == component(identity)
        and not identity._durability_loading
        and state.component:GetPercent() > 0
        and state.component:GetPercent() < 1
end
local function schedule_recovery(identity, state, delay)
    local inst = identity.inst
    state.recovery = inst:DoTaskInTime(delay, function()
        state.recovery = nil
        if not recovery_ready(identity, state) then
            return
        end
        local inventoryitem = inst.components.inventoryitem
        local owner = inventoryitem and inventoryitem:GetGrandOwner()
        local combat = owner
            and owner:IsValid()
            and owner:HasTag("player")
            and not owner:HasTag("playerghost")
            and owner.components.combat
        if combat then
            local last =
                math.max(combat.laststartattacktime or 0, combat.lastdoattacktime or 0, combat.lastwasattackedtime or 0)
            local wait = last + RECOVERY_INTERVAL - GetTime()
            if wait > 0 then
                schedule_recovery(identity, state, wait)
                return
            end
            setpercent(state, math.min(1, state.component:GetPercent() + RECOVERY_PERCENT))
        end
        if state.recovery == nil and recovery_ready(identity, state) then
            schedule_recovery(identity, state, RECOVERY_INTERVAL)
        end
    end)
end
local function update_recovery(identity, state)
    local inst = identity.inst
    if M.ReforgeCount(identity.record) == M.max_reforges then
        if state.on_wear == nil then
            state.on_wear = function()
                if recovery_ready(identity, state) then
                    if state.recovery == nil then
                        schedule_recovery(identity, state, RECOVERY_INTERVAL)
                    end
                else
                    stop_recovery(state)
                end
            end
            inst:ListenForEvent(state.wear_event, state.on_wear)
        end
        state.on_wear()
    elseif state.on_wear ~= nil then
        inst:RemoveEventCallback(state.wear_event, state.on_wear)
        state.on_wear = nil
        stop_recovery(state)
    end
end
function M.Apply(identity, wreath_capacity)
    local tracks = M.TracksProgress(identity.record, identity.inst.prefab)
    local state = capture(identity)
    if state == nil then
        return not tracks
    end
    local c = state.component
    state.active = tracks
    if state.active and state.perish == nil and state.savewrapper == nil and type(c.OnSave) == "function" then
        state.original_save = c.OnSave
        state.savewrapper = function(component, ...)
            local data, refs = state.original_save(component, ...)
            if state.active and data ~= nil then
                local field = state.kind == "armor" and "condition" or "uses"
                if type(data[field]) == "number" then
                    local copy = {}
                    for k, v in pairs(data) do
                        copy[k] = v
                    end
                    local maximum = state.kind == "armor" and component.maxcondition or component.total
                    copy[field] = data[field] * state.base / maximum
                    data = copy
                end
            end
            return data, refs
        end
        c.OnSave = state.savewrapper
    end
    local strength = M.Enabled(identity.record) and M.Multiplier(identity.record.strength) or 1
    strength = wreath_capacity or strength
    local maximum = state.base * (strength + M.ReforgeGrowth(identity.record, identity.inst.prefab))
    local currentmax = state.kind == "armor" and c.maxcondition or c.total
    if currentmax ~= maximum then
        local percent = math.max(0, math.min(1, c:GetPercent()))
        setmaximum(state, maximum)
        -- Restore saved progress after both native components have loaded.
        if percent > 0 and not identity._durability_loading then
            setpercent(state, percent)
        end
    end
    update_recovery(identity, state)
    return true
end
function M.Remove(identity)
    local state = identity._durability
    if state == nil then
        return
    end
    state.active = false
    if state.on_wear ~= nil then
        identity.inst:RemoveEventCallback(state.wear_event, state.on_wear)
        state.on_wear = nil
        stop_recovery(state)
    end
    local c = state.component
    if state.savewrapper ~= nil and c.OnSave == state.savewrapper then
        c.OnSave = state.original_save
        state.savewrapper = nil
    end
    if not identity.inst:IsValid() then
        return
    end
    local maximum = state.kind == "armor" and c.maxcondition or c.total
    if maximum == state.base then
        return
    end
    local percent = math.max(0, math.min(1, c:GetPercent()))
    setmaximum(state, state.base)
    setpercent(state, percent)
end

-- Remove restores the baseline before the adapter detaches its own component.
-- The next application must capture the replacement, even on the same item.
function M.ForgetComponent(identity, removed)
    local state = identity._durability
    if state ~= nil and state.component == removed then
        identity._durability = nil
    end
end

function M.RefreshArmorBase(identity)
    local state = identity and identity._durability
    if state == nil or not state.active or state.kind ~= "armor" then
        return
    end
    local armor = identity.inst.components.armor
    if armor ~= state.component or armor.maxcondition <= 0 or armor.maxcondition >= math.huge then
        return
    end
    state.base = armor.maxcondition
    M.Apply(identity)
end
function M.Save(identity, record)
    if not M.TracksProgress(record, identity.inst.prefab) then
        return record
    end
    local state = capture(identity)
    if state ~= nil then
        record.durability = { schema = 1, percent = math.max(0, math.min(1, state.component:GetPercent())) }
    end
    return record
end
function M.BeginLoad(identity)
    identity._durability_loading = M.TracksProgress(identity.record, identity.inst.prefab)
end
function M.FinishLoad(identity)
    if not identity._durability_loading then
        return
    end
    identity._durability_loading = nil
    if identity.inst:IsValid() and M.TracksProgress(identity.record, identity.inst.prefab) then
        local state = capture(identity)
        if state ~= nil then
            setpercent(state, identity.record.durability.percent)
        end
    end
end
return M
