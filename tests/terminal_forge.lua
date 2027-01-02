package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local Medal = require("randomforge/compat/medal_terminal_forge")
local Terminal = require("randomforge/crafting/terminal_forge")
local Workshop = require("randomforge/compat/workshop_equipment")

local expected_cost = {
    { "medal_origin_essence", 1 },
    { "medal_shadow_magic_stone", 1 },
    { "spice_rage_blood_sugar", 1 },
    { "medal_dustmeringue", 5 },
    { "medal_withered_royaljelly", 6 },
    { "medal_spacetime_lingshi", 66 },
}
local tech = { VAULT_REFINE = 1 }
local strings = { NAMES = {}, RECIPE_DESC = {} }
AllRecipes = { spear = { name = "spear", product = "spear" } }
local function add_recipe(name, ingredients, level, recipe)
    assert(AllRecipes[name] == nil, name)
    recipe.name, recipe.ingredients, recipe.level = name, ingredients, level
    recipe.numtogive, recipe.character_ingredients, recipe.tech_ingredients = 1, {}, {}
    AllRecipes[name] = recipe
    return recipe
end
local function ingredient(prefab, amount, atlas, _, image)
    return { type = prefab, amount = amount, atlas = atlas, image = image }
end
local function get_recipe(name)
    return AllRecipes[name]
end
GetValidRecipe = get_recipe

Terminal.Register(add_recipe, ingredient, tech, strings)
local spear = assert(AllRecipes.rf_ultimate_spear)
assert(#spear.ingredients == 6 and spear.ingredients[6].type == "nightmarefuel" and spear.ingredients[6].amount == 666)
local originals = {
    armor_blue_crystal = {},
    armor_medal_obsidian = {},
    medal_tentaclespike = { builder_tag = "tentaclemedal" },
    sanityrock_mace = { builder_tag = "traditionalbearer3" },
    neverfade = {},
}
for prefab, original in pairs(originals) do
    original.name, original.product, original.image, original.atlas = prefab, prefab, prefab .. ".tex", prefab .. ".xml"
    AllRecipes[prefab] = original
end
local _, legion = Workshop.Register({ "workshop-1392778117" })
Medal.Register(add_recipe, ingredient, tech, strings, legion)
assert(not Terminal.HasRecipe("neverfade") and not Terminal.HasRecipe("armor_blue_crystal"))
local _, groups = Workshop.Register({ "workshop-1909182187", "workshop-1392778117" })
function resolvefilepath_soft(path)
    if path ~= "images/medal_spacetime_lingshi.xml" then
        return path
    end
end
Medal.Register(add_recipe, ingredient, tech, strings, groups)
assert(Terminal.HasRecipe("spear") and AllRecipes.rf_ultimate_spear == spear)
Medal.Register(add_recipe, ingredient, tech, strings, groups)
for prefab, original in pairs(originals) do
    assert(AllRecipes[prefab] == original)
    if prefab ~= "neverfade" then
        assert(Terminal.HasRecipe(prefab))
        local recipe = assert(AllRecipes["rf_ultimate_" .. prefab])
        assert(recipe.product == prefab and recipe.builder_tag == original.builder_tag)
        assert(recipe.atlas == original.atlas and recipe.image == original.image)
        assert(recipe.level == tech and recipe.nounlock and recipe.station_tag == Terminal.station_tag)
        assert(#recipe.ingredients == #expected_cost)
        for i, row in ipairs(expected_cost) do
            local material = recipe.ingredients[i]
            assert(material.type == row[1] and material.amount == row[2])
            if row[1] == "medal_spacetime_lingshi" then
                assert(material.atlas == "images/ui.xml" and material.image == "blank.tex")
            else
                assert(material.atlas == "images/" .. row[1] .. ".xml" and material.image == nil)
            end
        end
    end
end

local stock = {}
local learned = {}
local inventory = {
    Has = function(_, prefab, amount)
        return (stock[prefab] or 0) >= amount
    end,
}
local player = { components = { inventory = inventory }, replica = { inventory = inventory } }
local station = {
    HasTag = function()
        return true
    end,
}
local replica = {
    inst = player,
    HasIngredients = function(_, recipe)
        return recipe == "ordinary"
    end,
    GetCurrentPrototyper = function()
        return station
    end,
    IsFreeBuildMode = function()
        return false
    end,
    CanLearn = function()
        return true
    end,
    KnowsRecipe = function(_, name, ignore_temp_bonus)
        assert(ignore_temp_bonus)
        return learned[name] == true
    end,
}
Terminal.InstallReplica(replica)
local crystal = assert(AllRecipes.rf_ultimate_armor_blue_crystal)
local red_crystal = assert(AllRecipes.rf_ultimate_armor_medal_obsidian)
for _, row in ipairs(expected_cost) do
    stock[row[1]] = row[2]
end
assert(not replica:HasIngredients(crystal) and not replica:HasIngredients(red_crystal))
learned.armor_blue_crystal = true
assert(not replica:HasIngredients(red_crystal))
assert(replica:HasIngredients(crystal) and not replica:HasIngredients(spear))
stock.medal_spacetime_lingshi = 65
assert(not replica:HasIngredients(crystal.name))
assert(replica:HasIngredients("ordinary"))
stock.medal_spacetime_lingshi = 66
for _, item in ipairs(spear.ingredients) do
    stock[item.type] = item.amount
end
assert(replica:HasIngredients(crystal) and replica:HasIngredients(spear))

Terminal.CanUse = function(_, current)
    return current == station
end
local builder = {
    inst = player,
    current_prototyper = station,
    CanLearn = replica.CanLearn,
    KnowsRecipe = replica.KnowsRecipe,
    HasIngredients = replica.HasIngredients,
}
Terminal.Install(builder)
learned.armor_blue_crystal = nil
assert(not builder:HasIngredients(crystal) and not builder:HasIngredients(red_crystal))
learned.armor_medal_obsidian = true
assert(not builder:HasIngredients(crystal) and builder:HasIngredients(red_crystal))
assert(not replica:HasIngredients(crystal) and replica:HasIngredients(red_crystal))
learned.armor_blue_crystal = true
assert(builder:HasIngredients(spear) and builder:HasIngredients(crystal))
crystal.ingredients[6] = ingredient("medal_spacetime_lingshi", 65)
assert(not builder:HasIngredients(crystal))
crystal.ingredients[6] = crystal.ingredients[5]
assert(not builder:HasIngredients(crystal))
crystal.ingredients[6] = { amount = 66 }
assert(not builder:HasIngredients(crystal))
crystal.ingredients[6] = ingredient("medal_spacetime_lingshi", 66)
assert(builder:HasIngredients(crystal))
builder.current_prototyper = nil
assert(not builder:HasIngredients(crystal))

print("Terminal forge recipes and material checks passed")
