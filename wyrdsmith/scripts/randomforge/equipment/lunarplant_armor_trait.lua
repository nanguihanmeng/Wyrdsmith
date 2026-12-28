local Rules = require("randomforge/equipment/endgame_set_rules").lunar_armor
local M = {}

function M.Reduce(state, damage, maximum, quality, now)
    local rule = Rules[quality]
    if rule == nil or rule.cap == nil or damage <= maximum * 0.12 or now < (state.ready or 0) then
        return damage
    end
    state.ready = now + 9
    return damage - math.min(damage * rule.rate, maximum * rule.cap)
end

return M
