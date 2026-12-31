-- Stable profile IDs and item-specific geometry for the client-local effects.
-- Worn offsets use native swap-symbol pixels. Ground geometry uses world units.
-- Full helmets can use headbase_hat instead of swap_hat, selected by the carrier.
local Rules = require("randomforge/equipment/quality_rules")

local M = { max_distance_sq = 40 * 40 }

local GROUND_WEAPON = {
    polearm = { orbit = 0.42, height = 0.74, bob = 0.07, period = 3.4 },
    blade = { orbit = 0.30, height = 0.58, bob = 0.05, period = 3.0 },
    club = { orbit = 0.32, height = 0.52, bob = 0.05, period = 3.2 },
    scythe = { orbit = 0.40, height = 0.68, bob = 0.06, period = 3.5 },
    axe = { orbit = 0.34, height = 0.58, bob = 0.05, period = 3.3 },
    whip = { orbit = 0.38, height = 0.60, bob = 0.06, period = 3.1 },
    boomerang = { orbit = 0.34, height = 0.50, bob = 0.05, period = 2.8 },
    shield = { orbit = 0.28, height = 0.50, bob = 0.04, period = 3.6 },
}

local GROUND_ARMOR = {
    cuirass = { w = 0.86, h = 0.92, height = 0.50 },
    plate = { w = 0.96, h = 1.02, height = 0.52 },
    robe = { w = 0.88, h = 1.00, height = 0.52 },
    exosuit = { w = 1.00, h = 1.06, height = 0.54 },
    boneplate = { w = 0.94, h = 1.00, height = 0.52 },
    bramble = { w = 0.90, h = 0.98, height = 0.52 },
    scaleplate = { w = 1.00, h = 1.06, height = 0.54 },
    helm = { w = 0.56, h = 0.52, height = 0.56 },
    fullhelm = { w = 0.58, h = 0.60, height = 0.58 },
    carvedhelm = { w = 0.56, h = 0.56, height = 0.56 },
}

local list = {}

-- Grip geometry shares the native symbol origin. The watch's native strike
-- FX uses (15, 70). The shield's idle and parry symbols differ.
local GRIP = {
    polearm = { tail_y = 56, spread = 1, size = 1, curve = 2 },
    blade = { tail_y = 20, spread = 1, size = 1, curve = 2 },
    club = { tail_y = 18, spread = 1, size = 1, curve = 2 },
    scythe = { tail_y = 40, spread = 1, size = 1, curve = 3 },
    axe = { tail_y = 28, spread = 1, size = 1, curve = 3 },
    whip = { tail_y = 15, spread = 0.9, size = 0.9, curve = 2 },
    watch = { tail_y = -13, spread = 0.72, size = 0.77, curve = 1 },
    lighter = { tail_y = 21, spread = 0.74, size = 0.76, curve = 1 },
    boomerang = { tail_y = 17, spread = 0.78, size = 0.79, curve = 1 },
    shield = {
        tail_y = 72,
        spread = 1.12,
        size = 0.88,
        curve = 1,
        anchor = "lantern_overlay",
        parry_anchor = "swap_shield",
    },
}

local function weapon(id, prefab, grip, reach, radius, tip_x, ground_shape)
    list[#list + 1] = {
        id = id,
        prefab = prefab,
        kind = "weapon",
        reach = reach,
        radius = radius,
        tip_x = tip_x or 0,
        grip = GRIP[grip],
        ground = GROUND_WEAPON[ground_shape or grip],
    }
end

local function armor(id, prefab, shape, oy, w, h)
    list[#list + 1] = {
        id = id,
        prefab = prefab,
        kind = "armor",
        oy = oy,
        w = w,
        h = h,
        ground = GROUND_ARMOR[shape],
    }
end

-- 19 hand items. Reach and lateral tip offset are measured from the grip. `wathgrithr_shield` is deliberately weapon-only even though
-- its adapter is hybrid: the native hand symbol is the weapon anchor and the
-- item has only one appearance slot.
weapon(1, "spear", "polearm", 195, 22, 10)
weapon(2, "spear_wathgrithr", "polearm", 199, 23, 23)
weapon(3, "spear_wathgrithr_lightning", "polearm", 304, 25)
weapon(4, "spear_wathgrithr_lightning_charged", "polearm", 304, 25)
weapon(5, "trident", "polearm", 230, 26, 22)
weapon(6, "hambat", "club", 186, 29, 22)
weapon(7, "nightsword", "blade", 219, 23)
weapon(8, "glasscutter", "blade", 276, 20, 10)
weapon(9, "sword_lunarplant", "blade", 220, 22)
weapon(10, "voidcloth_scythe", "scythe", 233, 27, 59)
weapon(11, "batbat", "club", 225, 30, 38)
weapon(12, "nightstick", "club", 233, 23)
weapon(13, "ruins_bat", "club", 185, 29, 29)
weapon(14, "shadow_battleaxe", "axe", 192, 26, 42)
weapon(15, "whip", "whip", 161, 34)
weapon(16, "pocketwatch_weapon", "watch", -73, 29, 18, "blade")
weapon(17, "wortox_nabbag", "club", 222, 34, 36)
weapon(18, "boomerang", "boomerang", 87, 38, 24)
weapon(19, "wathgrithr_shield", "shield", 123, 42, 36)

-- 23 head/body profiles. Size and offset are relative to the native anchor.
armor(20, "armorwood", "cuirass", -10, 26, 34)
armor(21, "armorgrass", "cuirass", -8, 24, 30)
armor(22, "armormarble", "plate", -12, 28, 40)
armor(23, "armordreadstone", "plate", -12, 30, 44)
armor(24, "armor_lunarplant", "plate", -12, 28, 42)
armor(25, "armor_lunarplant_husk", "plate", -12, 28, 42)
armor(26, "armor_voidcloth", "robe", -12, 26, 42)
armor(27, "armorwagpunk", "exosuit", -10, 32, 44)
armor(28, "armorruins", "plate", -10, 28, 38)
armor(29, "armor_sanity", "boneplate", -12, 30, 40)
armor(30, "armor_bramble", "bramble", -12, 28, 40)
armor(31, "armordragonfly", "scaleplate", -10, 32, 44)
armor(32, "beehat", "helm", 0, 24, 18)
armor(33, "cookiecutterhat", "helm", 0, 24, 16)
armor(34, "dreadstonehat", "helm", 0, 22, 25)
armor(35, "footballhat", "helm", 0, 22, 16)
armor(36, "lunarplanthat", "fullhelm", 0, 24, 28)
armor(37, "ruinshat", "helm", 0, 24, 20)
armor(38, "voidclothhat", "fullhelm", 0, 24, 30)
armor(39, "wagpunkhat", "helm", 0, 26, 22)
armor(40, "wathgrithr_improvedhat", "fullhelm", 0, 24, 22)
armor(41, "wathgrithrhat", "helm", 0, 24, 18)
armor(42, "woodcarvedhat", "carvedhelm", 0, 24, 20)
weapon(43, "lighter", "lighter", 76, 28, 46, "boomerang")
armor(44, "ghostflowerhat", "helm", 0, 23, 17)

-- Optional equipment uses its existing forge adapter and two shared IDs.
-- This keeps the carrier layout independent of which optional mods are loaded.
local default_weapon = {
    id = 45,
    kind = "weapon",
    grip = GRIP.blade,
    reach = 156,
    radius = 24,
    tip_x = 0,
    ground = GROUND_WEAPON.blade,
}
local default_armor = { id = 46, kind = "armor", oy = -8, w = 25, h = 24, ground = GROUND_ARMOR.plate }
local fallback = { weapon = default_weapon, hybrid = default_weapon, fixed_armor = default_armor }

local by_prefab, by_id = {}, { [default_weapon.id] = default_weapon, [default_armor.id] = default_armor }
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

function M.Get(prefab)
    return by_prefab[prefab] or fallback[Rules.Adapter(prefab)]
end
function M.ById(id)
    return by_id[id]
end

return M
