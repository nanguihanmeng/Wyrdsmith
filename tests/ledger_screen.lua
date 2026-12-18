package.path = "wyrdsmith/scripts/?.lua;" .. package.path

local control = {}
local Widget = {}
Widget.__index = Widget
local function widget()
    return setmetatable({ shown = true, inst = { DoTaskInTime = function() end } }, Widget)
end
function Widget:AddChild(child)
    return child
end
function Widget:Show()
    self.shown = true
end
function Widget:Hide()
    self.shown = false
end
function Widget:Disable()
    self.disabled = true
end
function Widget:Enable()
    self.disabled = false
end
function Widget:SetString(value)
    self.value = value
end
function Widget:SetTruncatedString(value)
    self.value = value
end
function Widget:GetRegionSize()
    return #(self.value or "")
end
function Widget:SetColour(r, g, b)
    self.ink = { r, g, b }
end
function Widget:SetOnClick(fn)
    self.onclick = fn
end
function Widget:SetFocus()
    control.focus = self
end
function Widget:GetAnimState()
    return self
end
for _, method in ipairs({
    "SetPosition",
    "SetSize",
    "SetClickable",
    "SetTextures",
    "SetTint",
    "SetText",
    "SetTextColour",
    "ForceImageSize",
    "SetTooltip",
    "SetTexture",
    "SetFocusChangeDir",
    "SetRegionSize",
    "SetHAlign",
    "SetScale",
    "SetBank",
    "SetBuild",
    "PlayAnimation",
    "SetDeltaTimeMultiplier",
}) do
    Widget[method] = function() end
end

local Screen = setmetatable({ _ctor = function() end, OnControl = function() end }, { __index = Widget })
function Class(base, ctor)
    local class = setmetatable({ _base = base }, { __index = base })
    class.__index = class
    return setmetatable(class, {
        __index = base,
        __call = function(_, ...)
            local inst = setmetatable(widget(), class)
            ctor(inst, ...)
            return inst
        end,
    })
end
package.loaded["widgets/screen"] = Screen
package.loaded["widgets/image"] = widget
package.loaded["widgets/imagebutton"] = widget
package.loaded["widgets/widget"] = widget
package.loaded["widgets/text"] = widget
package.loaded["widgets/uianim"] = widget
package.loaded["widgets/redux/templates"] = {
    BackgroundTint = widget,
    ScreenRoot = widget,
    StandardButton = function(fn)
        local button = widget()
        button.onclick = fn
        return button
    end,
}
AllRecipes, STRINGS = {}, { NAMES = { SPEAR = "长矛" } }
TheSim = {
    AtlasContains = function()
        return true
    end,
}
GetInventoryItemAtlas = function()
    return "images/inventoryimages.xml"
end
MOVE_LEFT, MOVE_RIGHT, MOVE_UP, MOVE_DOWN = 1, 2, 3, 4
CONTROL_CANCEL, CONTROL_PAUSE = 5, 6

local entries = { { prefab = "spear", kind = "weapon" }, { prefab = "wathgrithr_shield", kind = "hybrid" } }
for i = 1, 23 do
    entries[#entries + 1] = { prefab = "armor_" .. i, kind = "fixed_armor" }
end
local updates = { spear = true, armor_23 = true }
local screen = require("screens/rf_forge_ledger")({}, entries, function(...)
    control.request = { ... }
end, function(prefab)
    return updates[prefab]
end)
assert(screen.tiles[24].shown and screen.page_number.value == "1 / 2")
assert(screen.tiles[1].flash.shown and not screen.tiles[2].flash.shown)
screen.next.onclick()
assert(screen.tiles[1].shown and not screen.tiles[2].shown and screen.page_number.value == "2 / 2")
assert(screen.tiles[1].flash.shown and not screen.tiles[2].flash.shown)
screen.tiles[1].onclick()
assert(control.request[1] == "browse" and control.request[4] == "armor_23")
screen:Board(screen.request, "armor_23", 7, {})
assert(screen.empty.value ~= "")
screen.back.onclick()
assert(screen.page == 2 and control.focus == screen.tiles[1])
screen.tabs.fixed_armor.onclick()
assert(screen.category == "fixed_armor" and screen.tiles[1].entry.prefab == "wathgrithr_shield")
screen.tiles[1].onclick()
assert(screen.metric == "fixed_armor")
screen:Board(
    screen.request,
    "wathgrithr_shield",
    7,
    { { quality = 8, strength = 10, forger = "A", day = 3, score = 4.5, mine = true } }
)
assert(screen.damage.shown and screen.headers[1][4].value == "防护倍率" and screen.rows[1][4].value ~= "")
assert(screen.rows[1][5].ink[1] == 0.48 and screen.rows[1][5].value == "A" and screen.rows[1][6].ink[1] == 0.21)
screen.damage.onclick()
assert(screen.headers[2][4].value == "伤害倍率")
local previous_request = screen.request
screen:RefreshBoard()
assert(screen.metric == "weapon" and screen.waiting and #screen.results == 0)
assert(screen.request ~= previous_request and control.request[4] == "wathgrithr_shield")
assert(
    not screen:Board(previous_request, "wathgrithr_shield", 7, {}),
    "an older request cannot replace the refreshed board"
)
screen.back.onclick()
assert(screen.category == "fixed_armor")
screen.tabs.fixed_armor.onclick()
assert(screen.category == nil and screen.tiles[1].entry.prefab == "spear")
print("RF_LEDGER_SCREEN_PASS")
