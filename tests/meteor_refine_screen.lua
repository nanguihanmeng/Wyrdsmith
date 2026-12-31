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
MOVE_LEFT, MOVE_RIGHT, MOVE_UP, MOVE_DOWN = 1, 2, 3, 4
math.clamp = function(value, low, high)
    return math.max(low, math.min(value, high))
end

local Screen = require("screens/rf_meteor_refine")
local function widget()
    return {
        shown = true,
        enabled = true,
        position = { x = 0, y = 0 },
        Show = function(self)
            self.shown = true
        end,
        Hide = function(self)
            self.shown = false
        end,
        IsVisible = function(self)
            return self.shown
        end,
        GetPosition = function(self)
            return self.position
        end,
        SetPosition = function(self, x, y)
            self.position = { x = x, y = y }
        end,
        ClearFocusDirs = function(self)
            self.focus_dirs = {}
        end,
        SetFocusChangeDir = function(self, direction, target)
            self.focus_dirs[direction] = target
        end,
        SetFocus = function(self)
            self.focus = true
        end,
        SetContent = function(self, value, tier, font, size, _, animate)
            self.value, self.tier, self.animate = value, tier, animate
        end,
        SetString = function(self, value)
            self.value = value
        end,
        SetTexture = function() end,
        SetSize = function() end,
        Enable = function(self)
            self.enabled = true
        end,
        Disable = function(self)
            self.enabled = false
        end,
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
    equipment = widget(),
    mineral = widget(),
    preview = widget(),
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
screen.equipment.picture = widget()
screen.mineral.picture = widget()
screen.preview.picture = widget()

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
local Refine = require("randomforge/refinement/slot_rules")
local Language = require("randomforge/language")
screen.player.prefab = "willow"
screen.player.components = {}
screen.selected_equipment = { prefab = "lighter" }
screen.numeric_preview = true
local dragonfly = Refine.ForOre("rf_meteor_dragonfly_3")
for _, locale in ipairs({ "zh", "en" }) do
    Language.Configure(locale)
    local preview = screen:DescribePreview(dragonfly)
    assert(preview:find(Refine.Describe(dragonfly), 1, true) == 1)
    assert(not preview:find("→", 1, true))
end
Language.Configure("zh")
print("Meteor refinement screen quality display passed.")
