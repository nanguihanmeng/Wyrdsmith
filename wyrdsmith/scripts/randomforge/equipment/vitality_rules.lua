local ArmorRules = require("randomforge/equipment/armor_rules")
local M = { version = "armor-overflow-health-candidate-1", rate = 0.1, cap = 0.5 }
function M.Fraction(absorption, factor)
    local _, surplus = ArmorRules.Resolve(absorption, factor)
    return math.min(M.cap, surplus * M.rate)
end
return M
