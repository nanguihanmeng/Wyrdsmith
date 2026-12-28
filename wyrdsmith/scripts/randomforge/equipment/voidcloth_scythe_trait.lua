local Rules = require("randomforge/equipment/endgame_set_rules").scythe
local M = {}
local checkpoints = { { 1, 0 }, { 0.75, 0.15 }, { 0.5, 0.45 }, { 0.25, 1 } }

local function low_health_progress(ratio)
    ratio = math.min(1, ratio)
    for index = 2, #checkpoints do
        local high, low = checkpoints[index - 1], checkpoints[index]
        if ratio >= low[1] then
            return high[2] + (low[2] - high[2]) * (high[1] - ratio) / (high[1] - low[1])
        end
    end
    return 1
end

function M.Refresh(state, item, quality, paired, now)
    local rule = Rules[quality]
    if not (rule and rule.single) then
        item = nil
    end
    if item ~= state.item or now - (state.last_hit or -math.huge) >= 12 then
        state.layers = 0
    end
    state.item = item
    state.limit = item ~= nil and (paired and rule.full or rule.single) or 0
    state.layers = math.min(state.layers or 0, state.limit)
end

function M.Multiplier(state, quality, hp_ratio)
    local rule = Rules[quality]
    if state.item == nil or rule == nil or rule.high == nil then
        return 1
    end
    return 1 + rule.high + (rule.low - rule.high) * low_health_progress(hp_ratio) + state.layers * rule.per
end

function M.OnHit(state, paired, now)
    state.layers = math.min(state.limit, state.layers + (paired and 2 or 1))
    state.last_hit = now
end

function M.Clear(state)
    state.layers = 0
end

return M
