local M = { interval = 2, percent = 0.01, combat_delay = 5 }

local special_kinds = {
    hambat = "perishable",
    nightstick = "fueled",
    pocketwatch_weapon = "fueled",
    lighter = "fueled",
}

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

local function can_mend(identity, state, percent)
    return identity.inst:IsValid()
        and identity.inst.components[state.kind] == state.component
        and not identity._durability_loading
        and percent > 0
        and percent < 1
end

local function schedule(identity, state, delay)
    state.task = identity.inst:DoTaskInTime(delay, function(item)
        state.task = nil
        local percent = state.component:GetPercent()
        if not can_mend(identity, state, percent) then
            return
        end
        local owner = item.components.inventoryitem and item.components.inventoryitem:GetGrandOwner()
        local combat = owner
            and owner:IsValid()
            and owner:HasTag("player")
            and not owner:HasTag("playerghost")
            and owner.components.combat
        if not combat then
            schedule(identity, state, M.interval)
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
        identity.inst:RemoveEventCallback(state.event, state.on_wear)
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
        state = { component = component, kind = kind, event = event }
        state.on_wear = function()
            if can_mend(identity, state, component:GetPercent()) then
                if state.task == nil then
                    schedule(identity, state, M.interval)
                end
            else
                stop(state)
            end
        end
        identity._reforge_mending = state
        item:ListenForEvent(event, state.on_wear)
    end
    state.on_wear()
end

return M
