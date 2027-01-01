local Terminal = require("randomforge/crafting/terminal_forge")

local M = {}
local workshop_id = "workshop-1909182187"
local products = {
    "armor_blue_crystal",
    "armor_medal_obsidian",
    "medal_tentaclespike",
    "sanityrock_mace",
}
local cost = {
    { "medal_origin_essence", 1 },
    { "medal_shadow_magic_stone", 1 },
    { "spice_rage_blood_sugar", 1 },
    { "medal_dustmeringue", 5 },
    { "medal_withered_royaljelly", 6 },
    { "medal_spacetime_lingshi", 66 },
}

function M.Register(add_recipe, ingredient, tech, strings, workshop_groups)
    local supported = {}
    for _, prefab in ipairs(products) do
        if workshop_groups[prefab] == workshop_id then
            supported[prefab] = true
        end
    end
    Terminal.Register(add_recipe, function(prefab, amount)
        return ingredient(prefab, amount, "images/" .. prefab .. ".xml")
    end, tech, strings, supported, cost)
end

return M
