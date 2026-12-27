local Rules = require("randomforge/equipment/lighter_rules")
local Language = require("randomforge/language")
local Refinement = require("randomforge/refinement/meteor_refinement")

local M = { station_tag = "rf_combat_lighter_station" }

function M.CanCraft(recipe, player, _, _, station)
    local builder = player ~= nil and player.components.builder or nil
    local learned = builder ~= nil
        and builder.recipes ~= nil
        and recipe ~= nil
        and table.contains(builder.recipes, recipe.name)
    return player ~= nil and player.prefab == "willow" and (learned or Refinement.CanOpen(player, station))
end

function M.Register(add_recipe, ingredient, tech, strings)
    local key = string.upper(Rules.recipe)
    strings.NAMES[key] = strings.NAMES.LIGHTER
    strings.RECIPE_DESC[key] = Language.Text(
        "战斗用的打火机。可开槽、精炼和复铸。",
        "A lighter made for combat. It can be socketed, refined, and reforged."
    )
    add_recipe(
        Rules.recipe,
        {
            ingredient("redgem", 1),
            ingredient("thulecite", 1),
            ingredient("livinglog", 1),
            ingredient("nightmarefuel", 3),
        },
        tech,
        {
            product = "lighter",
            builder_tag = "pyromaniac",
            station_tag = M.station_tag,
            description = Rules.recipe,
            canbuild = M.CanCraft,
        },
        { "WEAPONS", "CHARACTER", "MAGIC", "CRAFTING_STATION" }
    )
end

return M
