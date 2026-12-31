local Rules = require("randomforge/refinement/slot_rules")
local M = {}

function M.OnHit(state, weapon, target, epoch, now, can_open, killed)
    local triggered = state.kill_ready or can_open
    state.kill_ready = killed
    if triggered then
        state.combo = nil
        return true
    end

    local combo = state.combo
    if
        combo == nil
        or combo.weapon ~= weapon
        or combo.target ~= target
        or combo.epoch ~= epoch
        or now - combo.start > Rules.Window
    then
        combo = { weapon = weapon, target = target, epoch = epoch, start = now, hits = 0 }
        state.combo = combo
    end
    combo.hits = combo.hits + 1
    triggered = combo.hits == Rules.Hits
    if triggered or killed then
        state.combo = nil
    end
    return triggered
end

return M
