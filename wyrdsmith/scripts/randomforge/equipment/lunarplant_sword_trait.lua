local Rules = require("randomforge/equipment/endgame_set_rules").sword
local M = {}

function M.Multiplier(quality, sanity, paired)
    local ratio = 0.5
    if sanity ~= nil and not sanity:IsLunacyMode() then
        ratio = math.min(1, math.max(0, sanity:GetPercentWithPenalty()))
    end
    return 1 + (Rules[quality] or 0) * (0.2 + 0.8 * ratio) * (paired and 1.25 or 1)
end

return M
