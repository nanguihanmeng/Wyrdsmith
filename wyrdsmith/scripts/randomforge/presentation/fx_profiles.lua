-- D82/D83: immutable presentation profiles for every currently supported item.
--
-- Two separate coordinate spaces are used and never mixed:
--
--   * worn/held profiles (ox, oy, w, h) are in Follower symbol-local units.
--     They are passed to Follower:FollowSymbol(owner.GUID, anchor, x, y, 0, true)
--     and are NOT fed to Transform:SetPosition.
--   * ground profiles are in real world units and are added to the item's
--     Transform:GetWorldPosition() before Transform:SetPosition.
--
-- Native anchors are taken from the game source, not invented:
--   * weapons replace the hand symbol "swap_object" (prefabs/spear.lua:11-13).
--   * body armour replaces "swap_body" (prefabs/armor_wood.lua:10-17); native
--     glow FX follow that exact symbol
--     (prefabs/armor_lunarplant.lua:348, prefabs/armor_voidcloth.lua:203).
--   * hats replace "swap_hat"; the native top-hat shadow follows swap_hat with
--     a (0,-100) symbol offset (prefabs/hats.lua:956-959).
--   * fullhelms move the visible art to "headbase_hat" for players
--     (prefabs/hats.lua:129-141).
--   * a parasite hat FX follows swap_hat with a (0,0,0) offset
--     (prefabs/shadowthrall_parasite.lua:166-168).
--
-- FollowSymbol's 8th argument is a symbol *instance* index, used natively to
-- address separate parts of a multi-part build (armor_lunarplant.lua:348 uses
-- i-1). It is NOT a draw layer. We never pass it; FinalOffset is set on the
-- AnimState instead (orb 2, tails/armour points 1).
--
-- These profiles do not assign gameplay identity, do not replace anim symbols
-- and do not claim a precise skin silhouette mask.

local M = {
    version = "ultimate-visual-2.0",
    trail_lifetime = 0.25,
    trail_pool = 4,
    sweep_time = 0.7,
    max_distance_sq = 40 * 40,
}

-- Ground presentation is intentionally a second, independent profile set:
-- weapon items orbit with a short trail; armour items do a brief local sweep.
-- All numbers below are world units (not symbol pixels).
local GROUND_WEAPON = {
    polearm = { orbit = 0.42, height = 0.74, bob = 0.07, period = 3.4, trail = 3, scale = 0.080, tail_scale = 0.038 },
    blade = { orbit = 0.30, height = 0.58, bob = 0.05, period = 3.0, trail = 3, scale = 0.072, tail_scale = 0.034 },
    club = { orbit = 0.32, height = 0.52, bob = 0.05, period = 3.2, trail = 3, scale = 0.074, tail_scale = 0.034 },
    scythe = { orbit = 0.40, height = 0.68, bob = 0.06, period = 3.5, trail = 3, scale = 0.078, tail_scale = 0.036 },
    axe = { orbit = 0.34, height = 0.58, bob = 0.05, period = 3.3, trail = 3, scale = 0.076, tail_scale = 0.035 },
    whip = { orbit = 0.38, height = 0.60, bob = 0.06, period = 3.1, trail = 3, scale = 0.070, tail_scale = 0.032 },
    boomerang = { orbit = 0.34, height = 0.50, bob = 0.05, period = 2.8, trail = 3, scale = 0.064, tail_scale = 0.030 },
    shield = { orbit = 0.28, height = 0.50, bob = 0.04, period = 3.6, trail = 2, scale = 0.066, tail_scale = 0.030 },
}

local GROUND_ARMOR = {
    cuirass = { w = 0.86, h = 0.92, height = 0.50, period = 4.6, sweep = 0.80, points = 5, scale = 0.050 },
    plate = { w = 0.96, h = 1.02, height = 0.52, period = 3.8, sweep = 0.80, points = 5, scale = 0.055 },
    robe = { w = 0.88, h = 1.00, height = 0.52, period = 4.0, sweep = 0.80, points = 5, scale = 0.052 },
    exosuit = { w = 1.00, h = 1.06, height = 0.54, period = 3.2, sweep = 0.80, points = 6, scale = 0.058 },
    boneplate = { w = 0.94, h = 1.00, height = 0.52, period = 4.8, sweep = 0.80, points = 5, scale = 0.054 },
    bramble = { w = 0.90, h = 0.98, height = 0.52, period = 4.3, sweep = 0.80, points = 5, scale = 0.052 },
    scaleplate = { w = 1.00, h = 1.06, height = 0.54, period = 3.9, sweep = 0.80, points = 6, scale = 0.056 },
    helm = { w = 0.56, h = 0.52, height = 0.56, period = 3.8, sweep = 0.80, points = 4, scale = 0.044 },
    fullhelm = { w = 0.58, h = 0.60, height = 0.58, period = 3.7, sweep = 0.80, points = 5, scale = 0.046 },
    carvedhelm = { w = 0.56, h = 0.56, height = 0.56, period = 4.8, sweep = 0.80, points = 4, scale = 0.044 },
}

local function ground_weapon(shape)
    local g = GROUND_WEAPON[shape] or GROUND_WEAPON.club
    return {
        kind = "weapon",
        orbit = g.orbit,
        height = g.height,
        bob = g.bob,
        period = g.period,
        trail = g.trail,
        scale = g.scale,
        tail_scale = g.tail_scale,
    }
end

local function ground_armor(shape, slot)
    local g = GROUND_ARMOR[shape] or GROUND_ARMOR.plate
    return {
        kind = "armor",
        w = g.w,
        h = g.h,
        height = (slot == "head") and (g.height + 0.06) or g.height,
        period = g.period,
        sweep = g.sweep,
        points = g.points,
        scale = g.scale,
    }
end

local list = {}

local function weapon(id, prefab, shape, oy, ay, rx, orb_scale, trail_scale, adapter)
    list[#list + 1] = {
        id = id,
        prefab = prefab,
        adapter = adapter or "weapon",
        kind = "weapon",
        slot = "hands",
        anchor = "swap_object",
        shape = shape,
        ox = 0,
        oy = oy,
        rx = rx,
        ry = 0,
        ay = ay,
        orbit_turns = 1,
        period = 2.4,
        orb_scale = orb_scale,
        trail_scale = trail_scale,
        trail_count = M.trail_pool,
        ground = ground_weapon(shape),
    }
end

local function armour(id, prefab, slot, shape, oy, w, h, tilt, period, points, scale)
    list[#list + 1] = {
        id = id,
        prefab = prefab,
        adapter = "fixed_armor",
        kind = "armor",
        slot = slot,
        anchor = slot == "head" and "swap_hat" or "swap_body",
        shape = shape,
        ox = 0,
        oy = oy,
        w = w,
        h = h,
        tilt = tilt,
        period = period,
        sweep = M.sweep_time,
        points = points,
        point_scale = scale,
        orb_scale = 0.052,
        ground = ground_armor(shape, slot),
    }
end

-- 19 hand items. `wathgrithr_shield` is deliberately weapon-only even though
-- its adapter is hybrid: the native hand symbol is the weapon anchor and the
-- contract forbids stacking an armour sweep on the same item.
weapon(1, "spear", "polearm", -56, 22, 8, 0.082, 0.047)
weapon(2, "spear_wathgrithr", "polearm", -56, 22, 8, 0.082, 0.047)
weapon(3, "spear_wathgrithr_lightning", "polearm", -58, 23, 10, 0.086, 0.048)
weapon(4, "spear_wathgrithr_lightning_charged", "polearm", -58, 23, 10, 0.086, 0.048)
weapon(5, "trident", "polearm", -54, 21, 9, 0.084, 0.048)
weapon(6, "hambat", "club", -30, 13, 7, 0.074, 0.043)
weapon(7, "nightsword", "blade", -24, 11, 6, 0.070, 0.041)
weapon(8, "glasscutter", "blade", -22, 10, 5, 0.064, 0.038)
weapon(9, "sword_lunarplant", "blade", -25, 12, 6, 0.072, 0.042)
weapon(10, "voidcloth_scythe", "scythe", -52, 20, 9, 0.084, 0.047)
weapon(11, "batbat", "club", -26, 12, 6, 0.070, 0.041)
weapon(12, "nightstick", "club", -21, 10, 5, 0.064, 0.038)
weapon(13, "ruins_bat", "club", -28, 13, 7, 0.075, 0.044)
weapon(14, "shadow_battleaxe", "axe", -31, 14, 7, 0.077, 0.044)
weapon(15, "whip", "whip", -30, 15, 11, 0.072, 0.043)
weapon(16, "pocketwatch_weapon", "blade", -18, 9, 5, 0.060, 0.036)
weapon(17, "wortox_nabbag", "club", -29, 12, 6, 0.072, 0.042)
weapon(18, "boomerang", "boomerang", -15, 8, 6, 0.060, 0.034)
weapon(19, "wathgrithr_shield", "shield", -19, 8, 5, 0.062, 0.035, "hybrid")

-- 23 head/body armour items. Head offsets are symbol-local around swap_hat;
-- they are NOT height above the ground and must not add head height again.
-- Native reference: hats.lua:959 follows swap_hat with offset (0,-100) for a
-- shadow *below* the hat, so a small band around 0 is the symbol origin area.
armour(20, "armorwood", "body", "cuirass", -10, 26, 34, 0.16, 4.6, 6, 0.062)
armour(21, "armorgrass", "body", "cuirass", -8, 24, 30, 0.12, 4.2, 5, 0.058)
armour(22, "armormarble", "body", "plate", -12, 28, 40, 0.14, 3.8, 6, 0.064)
armour(23, "armordreadstone", "body", "plate", -12, 30, 44, 0.12, 3.4, 7, 0.068)
armour(24, "armor_lunarplant", "body", "plate", -12, 28, 42, 0.10, 3.6, 7, 0.066)
armour(25, "armor_lunarplant_husk", "body", "plate", -12, 28, 42, 0.10, 3.6, 7, 0.066)
armour(26, "armor_voidcloth", "body", "robe", -12, 26, 42, 0.08, 4.0, 6, 0.064)
armour(27, "armorwagpunk", "body", "exosuit", -10, 32, 44, 0.10, 3.2, 7, 0.070)
armour(28, "armorruins", "body", "plate", -10, 28, 38, 0.14, 4.4, 6, 0.064)
armour(29, "armor_sanity", "body", "boneplate", -12, 30, 40, 0.16, 4.8, 6, 0.066)
armour(30, "armor_bramble", "body", "bramble", -12, 28, 40, 0.18, 4.3, 6, 0.064)
armour(31, "armordragonfly", "body", "scaleplate", -10, 32, 44, 0.12, 3.9, 7, 0.068)
armour(32, "beehat", "head", "helm", 0, 24, 18, 0.10, 3.5, 5, 0.058)
armour(33, "cookiecutterhat", "head", "helm", 0, 24, 16, 0.08, 4.1, 5, 0.056)
armour(34, "dreadstonehat", "head", "helm", 0, 22, 25, 0.10, 3.3, 6, 0.062)
armour(35, "footballhat", "head", "helm", 0, 22, 16, 0.06, 4.7, 5, 0.056)
armour(36, "lunarplanthat", "head", "fullhelm", 0, 24, 28, 0.08, 3.7, 6, 0.062)
armour(37, "ruinshat", "head", "helm", 0, 24, 20, 0.08, 4.0, 5, 0.058)
armour(38, "voidclothhat", "head", "fullhelm", 0, 24, 30, 0.06, 3.6, 6, 0.062)
armour(39, "wagpunkhat", "head", "helm", 0, 26, 22, 0.10, 3.2, 6, 0.064)
armour(40, "wathgrithr_improvedhat", "head", "fullhelm", 0, 24, 22, 0.06, 3.9, 5, 0.060)
armour(41, "wathgrithrhat", "head", "helm", 0, 24, 18, 0.08, 4.5, 5, 0.058)
armour(42, "woodcarvedhat", "head", "carvedhelm", 0, 24, 20, 0.12, 4.8, 5, 0.058)

local by_prefab, by_id = {}, {}
-- These IDs are sent over the network. Keep existing values when editing this list.
for _, p in ipairs(list) do
    assert(p.id > 0 and p.id <= 255 and by_id[p.id] == nil, "invalid or duplicate effect ID")
    by_prefab[p.prefab] = p
    by_id[p.id] = p
end

M.list = list
M.by_prefab = by_prefab
M.by_id = by_id
M.count = #list
M.ground_weapon = GROUND_WEAPON
M.ground_armor = GROUND_ARMOR

function M.Get(prefab)
    return by_prefab[prefab]
end
function M.ById(id)
    return by_id[id]
end

return M
