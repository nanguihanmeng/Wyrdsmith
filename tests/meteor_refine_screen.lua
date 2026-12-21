package.path = "wyrdsmith/scripts/?.lua;" .. package.path

-- Exercise the real screen refresh with small widget and inventory stand-ins.
function Class(base)
    return setmetatable({}, { __index = base })
end
for _, name in ipairs({
    "widgets/screen",
    "widgets/image",
    "widgets/text",
    "widgets/widget",
    "widgets/redux/templates",
    "randomforge/equipment/quality_rules",
    "randomforge/equipment/lighter_state",
    "randomforge/presentation/display_state",
    "randomforge/presentation/quality_text",
}) do
    package.loaded[name] = {}
end
package.loaded["randomforge/equipment/identity_state"] = {
    ReadRefineSlots = function()
        return 1
    end,
}
CHATFONT = "font"
math.clamp = function(value, low, high)
    return math.max(low, math.min(value, high))
end

local Screen = require("screens/rf_meteor_refine")
local function widget()
    return {
        Show = function(self)
            self.shown = true
        end,
        Hide = function(self)
            self.shown = false
        end,
        SetContent = function(self, value, tier, font, size, _, animate)
            self.value, self.tier, self.animate = value, tier, animate
        end,
        SetString = function(self, value)
            self.value = value
        end,
        SetTexture = function() end,
        SetSize = function() end,
        Enable = function() end,
        Disable = function() end,
        KillAllChildren = function() end,
    }
end
local inventory = {
    GetItems = function()
        return {}
    end,
    GetEquips = function()
        return {}
    end,
    GetOverflowContainer = function()
        return nil
    end,
}
local screen = setmetatable({
    player = { replica = { inventory = inventory } },
    items = widget(),
    mineral_grade = widget(),
    equipment = { picture = widget() },
    mineral = { picture = widget() },
    preview = { picture = widget() },
    hammer = widget(),
    description = widget(),
    previous = widget(),
    next = widget(),
    refine_slots = {},
    craft_buttons = {},
    page = 1,
    mode = "ore",
    SelectedCode = function()
        return nil
    end,
}, { __index = Screen })

local function ore(prefab)
    return {
        prefab = prefab,
        IsValid = function()
            return true
        end,
        replica = {
            inventoryitem = {
                GetAtlas = function()
                    return "atlas"
                end,
                GetImage = function()
                    return "image"
                end,
            },
        },
    }
end

screen.selected_ore = ore("rf_meteor_rocky_3")
screen:Refresh()
assert(screen.mineral_grade.shown and screen.mineral_grade.value == "「神品」")
assert(screen.mineral_grade.tier == 3 and screen.mineral_grade.animate)
assert(screen.mineral.picture.shown)

screen.selected_ore = ore("rf_meteor_rocky_2")
screen:Refresh()
assert(screen.mineral_grade.shown and screen.mineral_grade.value == "「珍品」")
assert(screen.mineral_grade.tier == 2)

screen.selected_ore = setmetatable({
    IsValid = function()
        return false
    end,
}, {
    __index = function()
        error("invalid ore must not be inspected")
    end,
})
screen:Refresh()
assert(not screen.mineral_grade.shown and screen.mineral_grade.value == "")
assert(not screen.mineral.picture.shown)

screen.selected_ore = ore("rf_slot_crystal_2")
screen:Refresh()
assert(not screen.mineral_grade.shown)

screen.selected_ore = nil
screen:Refresh()
assert(not screen.mineral_grade.shown)
print("Meteor refinement screen quality display passed.")
