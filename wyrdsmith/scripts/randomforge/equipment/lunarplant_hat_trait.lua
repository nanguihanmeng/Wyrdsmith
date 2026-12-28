local Rules = require("randomforge/equipment/endgame_set_rules").lunar_hat
local M = {}

function M.OnDamage(state, loss, now)
    state.loss, state.time = loss, now
end

function M.ClearPending(state)
    state.loss, state.time = nil, nil
end

function M.OnHit(state, health, quality, now)
    local rule = Rules[quality]
    if
        rule == nil
        or rule.cap == nil
        or state.time == nil
        or now - state.time > 6
        or now < (state.ready or 0)
        or health.currenthealth >= health:GetMaxWithPenalty()
    then
        return
    end
    local amount = math.min(rule.cap, state.loss * rule.rate)
    M.ClearPending(state)
    state.ready = now + 8
    health:DoDelta(amount, false, "rf_lunarplant_hat")
end

return M
