local M = {}

-- The station recipe produces the native prefab. Only that recipe rolls an identity.
M.recipe = "rf_combat_lighter"
-- Added to the owner's native melee attack range, in world units.
M.range = { -0.10, 0, 0.10, 0.22, 0.40, 0.68, 1.15, 2.00 }
M.max_stacks = 10
M.empty_damage = 17
M.planar = 6
-- Native weapon attack and hit ranges for the Lunar projectile, in world units.
M.lunar_attack_range = 8
M.lunar_hit_range = 10
M.lunar_targets = 2
M.lunar_radius = 5
M.lunar_splash = 0.5
M.guard_time = 4
M.guard_cooldown = 8
M.guard_ratio = 0.3
M.guard_limit = 60

-- Mode fuel is paid per successful hit. Durations are in seconds and burn
-- entries are the damage per second at ten stacks, before fire resistance.
local ordinary_burn = { 19, 31, 36, 39, 45, 54, 69, 95 }
M.modes = {
    normal = { damage = 47, fuel = 24, stacks = 1, duration = 4, vulnerability = 0.015, burn = ordinary_burn },
    lunar = { damage = 47 * 0.6, fuel = 48, stacks = 1, duration = 4, vulnerability = 0.015, burn = ordinary_burn },
    shadow = {
        damage = 47,
        fuel = 24,
        stacks = 2,
        duration = 6,
        vulnerability = 0.02,
        burn = { 15, 26, 30, 33, 37, 45, 58, 79 },
    },
}
return M
