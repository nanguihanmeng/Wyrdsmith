-- D52 approved defense-only A baseline; this is not a mod release version.
local M = { version = "planar-defense-A-1.0" }
function M.QualityMultiplier(quality)
    assert(type(quality) == "number" and quality > 0 and quality < math.huge, "invalid planar quality multiplier")
    return 0.75 + 0.25 * quality
end
function M.StrengthMultiplier(strength)
    assert(
        type(strength) == "number" and strength >= 0 and strength <= 10 and strength == math.floor(strength),
        "invalid planar strength"
    )
    return (40 + strength) / 40
end
function M.Multiplier(quality, strength)
    return M.QualityMultiplier(quality) * M.StrengthMultiplier(strength)
end
return M
