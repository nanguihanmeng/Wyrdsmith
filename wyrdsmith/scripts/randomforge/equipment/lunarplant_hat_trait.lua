local Rules = require("randomforge/equipment/endgame_set_rules").lunar_hat
local M = { heal_cause = "rf_lunarplant_hat" }

function M.OnDamage(state, loss, now, hit, continued)
    if continued then
        if state.hit == hit and state.loss ~= nil then
            state.loss = state.loss + loss
        end
        return
    end
    state.loss, state.time, state.hit = loss, now, hit
end

function M.ClearPending(state)
    state.loss, state.time, state.hit = nil, nil, nil
end

function M.OnHit(state, health, quality, now)
    local rule = Rules[quality]
    if
        rule == nil
        or rule.cap == nil
        or state.time == nil
        or now - state.time > 6
        or now < (state.ready or 0)
        or (state.can_recover ~= nil and not state.can_recover())
        or health.currenthealth >= health:GetMaxWithPenalty()
    then
        return
    end
    local amount = math.min(rule.cap, state.loss * rule.rate)
    M.ClearPending(state)
    state.ready = now + 8
    health:DoDelta(amount, false, M.heal_cause)
end

return M
