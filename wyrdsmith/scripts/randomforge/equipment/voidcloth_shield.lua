local Rules = require("randomforge/equipment/endgame_set_rules").shield
local M = {}

local function reserve(state, vitality, amount, current, in_health_delta)
    state.pledged = math.max(0, (state.pledged or 0) + amount)
    vitality:SetLifeReserve(state.pledged, current, in_health_delta)
end

function M.Clear(state, vitality, in_health_delta)
    if state.pledged ~= nil and state.pledged > 0 then
        reserve(state, vitality, -state.pledged, nil, in_health_delta)
    end
    state.amount, state.quality, state.last_combat, state.maximum = 0, nil, nil, nil
end

function M.Refresh(state, vitality, quality, now, in_health_delta)
    if
        state.quality ~= nil
        and (
            quality ~= state.quality
            or now - state.last_combat >= 90
            or math.abs(vitality:GetUnreservedMax() - state.maximum) > 1e-6
        )
    then
        M.Clear(state, vitality, in_health_delta)
    end
end

function M.Touch(state, now)
    if state.quality ~= nil then
        state.last_combat = now
    end
end

function M.OnHit(state, health, vitality, quality, now)
    local rule = Rules[quality]
    if rule == nil or rule.rate == nil then
        return
    end
    M.Refresh(state, vitality, quality, now)
    M.Touch(state, now)
    local maximum = vitality:GetUnreservedMax()
    local available = math.max(0, health.currenthealth - maximum * 0.25)
    local room = math.max(0, maximum * rule.cap - (state.amount or 0))
    local payment = math.min(available, room / rule.rate, maximum * 0.015)
    if payment <= 1e-7 then
        return
    end
    state.amount = (state.amount or 0) + payment * rule.rate
    state.quality, state.last_combat, state.maximum = quality, now, maximum
    reserve(state, vitality, payment, health.currenthealth - payment)
end

function M.Absorb(state, player, vitality, damage, now, in_health_delta)
    if (state.amount or 0) <= 0 or damage <= 0 then
        return damage
    end
    M.Touch(state, now)
    local used = math.min(state.amount, damage)
    local refunded = state.pledged * used / state.amount
    state.amount = state.amount - used
    reserve(state, vitality, -refunded, nil, in_health_delta)
    if state.amount <= 1e-7 then
        M.Clear(state, vitality, in_health_delta)
    end
    if damage == used then
        local fx = SpawnPrefab("shadow_shield3")
        if fx ~= nil then
            fx.entity:SetParent(player.entity)
        end
    end
    return damage - used
end

return M
