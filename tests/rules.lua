package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Armor = require("randomforge/equipment/armor_rules")
local Catalog = require("randomforge/meteors/catalog")
local Profiles = require("randomforge/presentation/fx_profiles")
local Rules = require("randomforge/equipment/quality_rules")
local Slots = require("randomforge/refinement/slot_rules")
local Traits = require("randomforge/equipment/trait_rules")
local Lighter = require("randomforge/equipment/lighter_rules")
local LighterState = require("randomforge/equipment/lighter_state")
local can_open_station
package.loaded["randomforge/refinement/meteor_refinement"] = {
    CanOpen = function(player, station)
        return player ~= nil and station == can_open_station
    end,
}
if table.contains == nil then
    function table.contains(values, value)
        for _, candidate in ipairs(values) do
            if candidate == value then
                return true
            end
        end
        return false
    end
end
local LighterRecipe = require("randomforge/crafting/lighter_recipe")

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

local lighter = { prefab = "lighter" }
assert(not Rules.IsCraft(lighter, { name = "lighter", product = "lighter" }), "the original recipe does not forge")
LighterRecipe.Register(function(name, ingredients, tech, config, filters)
    assert(config.product == "lighter" and not config.nounlock and config.station_tag == LighterRecipe.station_tag)
    assert(tech == "shadow_manipulator" and config.builder_tag == "pyromaniac" and not config.manufactured)
    assert(
        table.concat(filters, ",") == "WEAPONS,CHARACTER,MAGIC,CRAFTING_STATION",
        "the recipe appears in native combat, character, magic and station filters"
    )
    assert(Rules.IsCraft(lighter, { name = name, product = config.product }), "the station recipe forges")
    assert(#ingredients == 4)
    assert(ingredients[1].prefab == "redgem" and ingredients[1].count == 1)
    assert(ingredients[2].prefab == "thulecite" and ingredients[2].count == 1)
    assert(ingredients[3].prefab == "livinglog" and ingredients[3].count == 1)
    assert(ingredients[4].prefab == "nightmarefuel" and ingredients[4].count == 3)
end, function(prefab, count)
    return { prefab = prefab, count = count }
end, "shadow_manipulator", { NAMES = { LIGHTER = "Willow's Lighter" }, RECIPE_DESC = {} })
local willow = { prefab = "willow", components = { builder = { recipes = {} } } }
local recipe = { name = Lighter.recipe }
can_open_station = { prefab = "researchlab3" }
assert(not LighterRecipe.CanCraft(recipe, willow, nil, nil, nil), "first craft requires the shadow manipulator")
assert(LighterRecipe.CanCraft(recipe, willow, nil, nil, can_open_station))
willow.components.builder.recipes[1] = recipe.name
assert(LighterRecipe.CanCraft(recipe, willow, nil, nil, nil), "a learned recipe works away from the station")
willow.prefab = "wilson"
assert(not LighterRecipe.CanCraft(recipe, willow, nil, nil, can_open_station), "the recipe remains Willow-only")
assert(#Lighter.range == #Rules.qualities and Lighter.empty_damage == 17)
for _, mode in pairs(Lighter.modes) do
    assert(#mode.burn == #Rules.qualities and mode.stacks <= Lighter.max_stacks and mode.fuel > 0)
end
local shot = LighterState.CaptureShot(lighter, {})
LighterState.InvalidateCombat(lighter)
assert(shot.epoch ~= LighterState.CombatEpoch(lighter), "fuel exhaustion invalidates stored combat progress")

for _, profile in ipairs(Profiles.list) do
    assert(Profiles.Get(profile.prefab) == profile and Profiles.ById(profile.id) == profile)
end
assert(Profiles.ById(42).prefab == "woodcarvedhat", "the existing network ID must keep its assigned prefab")

print("Wyrdsmith rules passed")
