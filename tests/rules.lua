package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Armor = require("randomforge/equipment/armor_rules")
local Catalog = require("randomforge/meteors/catalog")
local Profiles = require("randomforge/presentation/fx_profiles")
local Rules = require("randomforge/equipment/quality_rules")
local Slots = require("randomforge/refinement/slot_rules")
local Traits = require("randomforge/equipment/trait_rules")

assert(Traits.version == Rules.exclusive_version, "trait rules must accept the marker written to equipment saves")
local absorption, surplus = Armor.Resolve(0.8, 1)
assert(absorption == 0.8 and surplus == 0, "unmodified gear retains its base absorption")
absorption, surplus = Armor.Resolve(0.9, 4)
assert(math.abs(absorption - Armor.cap) < 1e-10 and surplus > 0, "overflow is separate from capped absorption")

for family in pairs(Catalog.Families) do
    for quality = 1, 3 do
        local ore = Catalog.OrePrefab(family, quality)
        local profile = assert(Slots.Get(Slots.ForOre(ore)), "every ore has a refinement profile")
        assert(profile.family == family and profile.quality == quality)
    end
end
assert(Slots.ForOre("rf_forge_remnant") == nil)
assert(Slots.CrystalSlot("rf_slot_crystal_2") == 2 and Slots.CrystalSlot("rf_slot_crystal_3") == 3)

for _, profile in ipairs(Profiles.list) do
    assert(Profiles.Get(profile.prefab) == profile and Profiles.ById(profile.id) == profile)
end
assert(Profiles.ById(42).prefab == "woodcarvedhat", "the existing network ID must keep its assigned prefab")

print("Wyrdsmith rules passed")
