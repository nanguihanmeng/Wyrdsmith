local M = {
    prefab = "ghostflowerhat",
    version = "wraith-wreath-1.3",
    absorption = 0.60,
    wear_capacity = 157.5,
    waterproofness = 0.30,
    summer_insulation = 60,
    followup_window = 5,
    followup_wear = 0.20,
    max_wear_fraction = 0.25,
    bonuses = {
        { sanity = 0, elixir = 0, health = 0, damage = 0, planar = 0, reduction_points = 0 },
        { sanity = 0, elixir = 0, health = 0, damage = 0, planar = 0, reduction_points = 0 },
        { sanity = 0.05, elixir = 0.05, health = 0.05, damage = 0.05, planar = 0, reduction_points = 1 },
        { sanity = 0.10, elixir = 0.08, health = 0.08, damage = 0.08, planar = 0, reduction_points = 2.5 },
        { sanity = 0.15, elixir = 0.10, health = 0.12, damage = 0.12, planar = 0, reduction_points = 5 },
        { sanity = 0.25, elixir = 0.15, health = 0.16, damage = 0.18, planar = 2, reduction_points = 9 },
        { sanity = 0.35, elixir = 0.20, health = 0.20, damage = 0.26, planar = 4, reduction_points = 15 },
        { sanity = 0.50, elixir = 0.25, health = 0.25, damage = 0.34, planar = 6, reduction_points = 30 },
    },
}

function M.Capacity(quality_multiplier, strength_multiplier)
    return (0.75 + 0.25 * quality_multiplier) * strength_multiplier
end

function M.DamageReduction(quality, strength)
    return (M.bonuses[quality].reduction_points + strength) / 100
end

return M
