local Rules = require("randomforge/equipment/quality_rules")
local M = {}

function M.Unbind(state)
    local old = state._bound_owner
    if old ~= nil then
        if state._owner_removed ~= nil then
            state:RemoveEventCallback("onremove", state._owner_removed, old)
        end
        if old._rf_state_entity == state then
            old._rf_state_entity = nil
            if old:IsValid() then
                old:PushEvent("randomforge_dirty")
            end
        end
    end
    state._bound_owner, state._owner_removed = nil, nil
end

function M.Bind(state, owner)
    if owner == nil or not owner:IsValid() then
        return false
    end
    if state._bound_owner ~= owner then
        M.Unbind(state)
        state._bound_owner = owner
        state._owner_removed = function()
            if state:IsValid() then
                state:Remove()
            end
        end
        state:ListenForEvent("onremove", state._owner_removed, owner)
    end
    owner._rf_state_entity = state
    owner:PushEvent("randomforge_dirty")
    return true
end

function M.Sync(state)
    if not state:IsValid() then
        return
    end
    local owner = state._direct_owner or state._owner:value()
    if owner ~= nil and owner:IsValid() then
        M.Bind(state, owner)
        state._attempts = 0
        if state._retry ~= nil then
            state._retry:Cancel()
            state._retry = nil
        end
    else
        M.Unbind(state)
        -- Bounded recovery in addition to the net dirty callback. No permanent
        -- polling, and the callback still works after this retry window expires.
        if state._retry == nil and (state._attempts or 0) < 30 then
            state._attempts = (state._attempts or 0) + 1
            state._retry = state:DoTaskInTime(0.1, function()
                state._retry = nil
                M.Sync(state)
            end)
        end
    end
end

function M.SetOwner(state, owner)
    if state._direct_owner ~= owner then
        M.Unbind(state)
    end
    state._direct_owner = owner
    state._owner:set(owner)
    state.entity:SetParent(owner.entity)
    M.Bind(state, owner)
    state:DoTaskInTime(0, function()
        if state:IsValid() and owner:IsValid() then
            state._owner:set(owner)
        end
    end)
end

function M.Remove(state)
    if state._retry ~= nil then
        state._retry:Cancel()
        state._retry = nil
    end
    M.Unbind(state)
    state._direct_owner = nil
end

function M.Read(item)
    if item ~= nil and item._rf_remnant_code ~= nil and item:IsValid() then
        return Rules.Decode(item._rf_remnant_code:value())
    end
    if item == nil or Rules.Adapter(item.prefab) == nil or not item:IsValid() then
        return nil
    end
    local state = item._rf_state_entity
    if
        state == nil
        or not state:IsValid()
        or state._bound_owner ~= item
        or not Rules.IsKnownRuleset(state._ruleset:value())
    then
        return nil
    end
    local q, s = Rules.Decode(state._code:value())
    return q, s, state._ruleset:value()
end

function M.ReadRefine(item, slot)
    local state = item ~= nil and item._rf_state_entity or nil
    if state == nil or not state:IsValid() or state._bound_owner ~= item then
        return 0
    end
    local field
    if slot == 2 then
        field = state._refine2
    elseif slot == 3 then
        field = state._refine3
    else
        field = state._refine
    end
    return field ~= nil and field:value() or 0
end

function M.ReadRefineSlots(item)
    local state = item ~= nil and item._rf_state_entity or nil
    local count = state ~= nil
            and state:IsValid()
            and state._bound_owner == item
            and state._refine_slots ~= nil
            and state._refine_slots:value()
        or 0
    return count >= 1 and count <= 3 and count or 1
end

return M
