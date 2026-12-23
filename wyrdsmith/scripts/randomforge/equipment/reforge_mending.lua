local M = { interval = 2, percent = 0.01, combat_delay = 5 }

local special_kinds = {
    hambat = "perishable",
    nightstick = "fueled",
    pocketwatch_weapon = "fueled",
    lighter = "fueled",
}
-- InventoryItem updates owner first, then propagates these events to nested items.
local item_owner_events = {
    "onputininventory",
    "ondropped",
    "onownerputininventory",
    "onownerdropped",
}
local owner_state_events = { "ms_becameghost", "ms_respawnedfromghost" }

function M.SpecialKind(prefab)
    return special_kinds[prefab]
end

function M.SetPercent(component, kind, percent)
    if kind == "armor" then
        component:SetCondition(component.maxcondition * percent)
    elseif kind == "finiteuses" then
        component:SetUses(component.total * percent)
    else
        component:SetPercent(percent)
    end
end

local function stop(state)
    if state.task ~= nil then
        state.task:Cancel()
        state.task = nil
    end
end

local function stop_owner(item, state)
    if item:IsValid() and state.owner ~= nil and state.on_owner_state ~= nil and state.owner:IsValid() then
        for _, event in ipairs(owner_state_events) do
            item:RemoveEventCallback(event, state.on_owner_state, state.owner)
        end
    end
    state.owner = nil
end

local function component_is_mounted(identity, state)
    local item = identity.inst
    return item:IsValid()
        and item.components[state.kind] == state.component
        and (state.perish == nil or item.components.perishable == state.perish)
end

local function current_owner(identity)
    local inventoryitem = identity.inst.components.inventoryitem
    return inventoryitem ~= nil and inventoryitem:GetGrandOwner() or nil
end

local function sync_owner(identity, state)
    local owner = current_owner(identity)
    if owner ~= nil and not owner:IsValid() then
        owner = nil
    end
    if owner == state.owner then
        return owner
    end

    local item = identity.inst
    stop_owner(item, state)
    state.owner = owner
    if owner ~= nil and owner:HasTag("player") then
        for _, event in ipairs(owner_state_events) do
            -- Let native entity removal detach the item's subscriptions.
            item:ListenForEvent(event, state.on_owner_state, owner)
        end
    end
    return owner
end

local function player_combat(owner)
    if owner ~= nil and owner:IsValid() and owner:HasTag("player") and not owner:HasTag("playerghost") then
        return owner.components.combat
    end
end

local function schedule(identity, state, delay)
    state.task = identity.inst:DoTaskInTime(delay, function()
        state.task = nil
        if not component_is_mounted(identity, state) or identity._durability_loading then
            state.on_wear()
            return
        end

        local percent = state.component:GetPercent()
        local combat = player_combat(sync_owner(identity, state))
        if percent <= 0 or percent >= 1 or combat == nil then
            state.on_wear()
            return
        end

        local last =
            math.max(combat.laststartattacktime or 0, combat.lastdoattacktime or 0, combat.lastwasattackedtime or 0)
        local wait = last + M.combat_delay - GetTime()
        if wait > 0 then
            schedule(identity, state, wait)
            return
        end

        M.SetPercent(state.component, state.kind, math.min(1, percent + M.percent))
        if identity._reforge_mending == state then
            state.on_wear()
        end
    end)
end

function M.Remove(identity)
    local state = identity._reforge_mending
    if state ~= nil then
        local item = identity.inst
        if item:IsValid() then
            item:RemoveEventCallback(state.event, state.on_wear)
            for _, event in ipairs(item_owner_events) do
                item:RemoveEventCallback(event, state.on_owner_change)
            end
        end
        stop_owner(item, state)
        stop(state)
        identity._reforge_mending = nil
    end
end

function M.Apply(identity, capped, wear)
    local item = identity.inst
    local kind = capped and (special_kinds[item.prefab] or (wear and wear.active and wear.kind))
    local component = kind and item.components[kind]
    local state = identity._reforge_mending
    if state ~= nil and state.component ~= component then
        M.Remove(identity)
        state = nil
    end
    if not component then
        return
    end
    if state == nil then
        local event = (kind == "perishable" or (wear and wear.perish ~= nil)) and "perishchange" or "percentusedchange"
        state = { component = component, kind = kind, event = event, perish = wear and wear.perish }
        state.on_wear = function()
            if not component_is_mounted(identity, state) or identity._durability_loading then
                stop_owner(item, state)
                stop(state)
                return
            end

            local percent = state.component:GetPercent()
            local combat = player_combat(sync_owner(identity, state))
            if percent > 0 and percent < 1 and combat ~= nil then
                if state.task == nil then
                    schedule(identity, state, M.interval)
                end
            else
                stop(state)
            end
        end
        state.on_owner_change = state.on_wear
        state.on_owner_state = state.on_wear
        identity._reforge_mending = state
        item:ListenForEvent(event, state.on_wear)
        for _, owner_event in ipairs(item_owner_events) do
            item:ListenForEvent(owner_event, state.on_owner_change)
        end
    end
    state.on_wear()
end

return M
