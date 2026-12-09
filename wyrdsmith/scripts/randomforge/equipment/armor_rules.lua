-- P2 development rule. A rule identifier is not a mod release version.
local M = {
    version = "armor-defense-points-candidate-1",
    factor_version = "armor-quality-factor-candidate-1",
    cap = 0.95,
}

function M.Resolve(absorption, factor)
    assert(type(absorption) == "number" and absorption >= 0 and absorption < 1, "invalid base absorption")
    assert(type(factor) == "number" and factor > 0 and factor < math.huge, "invalid armor factor")
    local points = absorption / (1 - absorption) * factor
    local limit = M.cap / (1 - M.cap)
    local capped = math.min(points, limit)
    local result = capped / (1 + capped)
    if factor == 1 and absorption <= M.cap then
        result = absorption
    end
    -- P3 consumes normalized surplus for maximum health. The three P2 bases
    -- never overflow at F <= 4.5; durability uses its separate strength rule.
    return result, math.max(0, points / limit - 1)
end

return M
