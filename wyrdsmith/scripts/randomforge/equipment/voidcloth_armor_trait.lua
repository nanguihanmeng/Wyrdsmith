local Rules = require("randomforge/equipment/endgame_set_rules").void_armor
local M = {}

function M.ClearPending(state)
    state.first, state.remaining, state.budget, state.expires = nil, nil, nil, nil
end

function M.Reduce(state, damage, maximum, quality, now)
    local rule = Rules[quality]
    if rule == nil or rule.cap == nil or damage <= 0 then
        return damage
    end
    if state.remaining ~= nil and state.remaining > 0 and now < state.expires then
        local reduced = math.min(damage * rule.rate, state.budget)
        state.budget = state.budget - reduced
        state.remaining = state.remaining - 1
        return damage - reduced
    end
    if now >= (state.ready or 0) then
        if state.first ~= nil and now - state.first <= 4 then
            state.first = nil
            state.remaining, state.budget = 2, maximum * rule.cap
            state.ready, state.expires = now + 10, now + 4
        else
            state.first = now
        end
    end
    return damage
end

return M
