local Rules = require("randomforge/equipment/wreath_rules")
local Language = require("randomforge/language")

local M = {}

function M.Register(add_recipe, ingredient, tech, strings)
    local key = string.upper(Rules.recipe)
    strings.NAMES[key] = strings.NAMES.GHOSTFLOWERHAT
    strings.RECIPE_DESC[key] = Language.Text("战斗用的护甲花冠。", "A protective wreath for combat.")
    add_recipe(
        Rules.recipe,
        {
            ingredient("thulecite", 4),
            ingredient("nightmarefuel", 4),
            ingredient("ghostflower", 10),
        },
        tech,
        {
            product = Rules.prefab,
            builder_skill = "wendy_ghostflower_hat",
            image = "ghostflowerhat.tex",
            description = Rules.recipe,
        },
        { "ARMOUR", "MAGIC", "CHARACTER" }
    )
end

return M
