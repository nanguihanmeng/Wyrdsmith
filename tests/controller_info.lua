package.path = "wyrdsmith/scripts/?.lua;" .. package.path

CONTROL_CAM_AND_INV_MODIFIER = 11
CONTROL_FORCE_INSPECT = 12
KEY_SHIFT = 21
KEY_LSHIFT = 22
KEY_RSHIFT = 23

local controls_down, keys_down = {}, {}
local localized_control
TheInput = {
    ControllerAttached = function()
        return true
    end,
    IsControlPressed = function(_, control)
        return controls_down[control] == true
    end,
    IsKeyDown = function(_, key)
        return keys_down[key] == true
    end,
    GetControllerID = function()
        return 1
    end,
    GetLocalizedControl = function(_, _, control)
        localized_control = control
        return "L1"
    end,
}

local quality_colour = { 0.2, 0.4, 0.8, 1 }
package.loaded["randomforge/equipment/quality_rules"] = {
    qualities = { [3] = { color = quality_colour } },
    Adapter = function()
        return "weapon"
    end,
}
package.loaded["randomforge/equipment/identity_state"] = {
    Read = function(item)
        return item.quality or 3, 1, "code"
    end,
    ReadRefineSlots = function()
        return 1
    end,
    ReadRefine = function()
        return nil
    end,
}
package.loaded["randomforge/history/history_state"] = { Read = function() end }
package.loaded["randomforge/presentation/display_state"] = {
    Get = function()
        return nil
    end,
    Request = function() end,
}
package.loaded["randomforge/presentation/tooltip"] = {
    Format = function()
        return "quality detail"
    end,
}
package.loaded["randomforge/refinement/slot_rules"] = {
    Get = function()
        return nil
    end,
}
package.loaded["randomforge/refinement/reforge"] = {
    prefab = "rf_reforge",
    CanOffer = function()
        return false
    end,
}
package.loaded["randomforge/presentation/ledger_client"] = {
    RankLine = function()
        return nil
    end,
    ControllerRankLine = function()
        return nil
    end,
}
package.loaded["randomforge/presentation/ore_info"] = {
    IsOre = function()
        return false
    end,
}
package.loaded["randomforge/language"] = {
    Text = function(chinese)
        return chinese
    end,
}

if string.split == nil then
    function string.split(value, separator)
        local result, start = {}, 1
        while true do
            local first, last = value:find(separator, start, true)
            if first == nil then
                result[#result + 1] = value:sub(start)
                return result
            end
            result[#result + 1] = value:sub(start, first - 1)
            start = last + 1
        end
    end
end

local Hover = require("randomforge/presentation/native_hover")
controls_down[CONTROL_CAM_AND_INV_MODIFIER] = true
assert(Hover.Expanded(), "controller details use the native inventory/camera modifier")
controls_down[CONTROL_CAM_AND_INV_MODIFIER] = false
controls_down[CONTROL_FORCE_INSPECT] = true
assert(not Hover.Expanded(), "force inspect is not the details modifier")
TheInput.ControllerAttached = function()
    return false
end
controls_down[CONTROL_FORCE_INSPECT] = false
keys_down[KEY_SHIFT] = true
assert(Hover.Expanded(), "keyboard details use Shift")
keys_down[KEY_SHIFT] = false
assert(not Hover.Expanded())
TheInput.ControllerAttached = function()
    return true
end

Hover.FormatItem = function(item)
    return "quality detail", item.quality or 3, nil, nil, nil, false
end
local ControllerInfo = require("randomforge/presentation/controller_info")

local function item(wet)
    return {
        quality = 3,
        GetIsWet = function()
            return wet
        end,
    }
end

local native_colour = { 0.1, 0.2, 0.3, 1 }
local bar = {
    open = true,
    actionstring = { shown = false },
    GetDescriptionString = function(_, item)
        return item == nil and "" or "native description"
    end,
    SetTooltipColour = function(self, r, g, b, a)
        self.colour = { r, g, b, a }
    end,
}
ControllerInfo.InstallInventory(bar)
assert(bar:GetDescriptionString(nil) == "", "nil inventory target preserves the native empty description")
assert(bar:GetDescriptionString(item(true)):find("quality detail", 1, true))
assert(localized_control == CONTROL_CAM_AND_INV_MODIFIER, "the displayed button uses the same native modifier")
bar:SetTooltipColour(unpack(native_colour))
assert(bar.colour[1] == native_colour[1], "wet inventory tooltip keeps native wet colour")
assert(bar:GetDescriptionString(item(false)):find("quality detail", 1, true))
bar:SetTooltipColour(unpack(native_colour))
assert(bar.colour[1] == quality_colour[1], "dry inventory tooltip uses quality colour")

local function text(initial)
    return {
        value = initial,
        GetString = function(self)
            return self.value
        end,
        SetString = function(self, value)
            self.value = value
        end,
        SetColour = function(self, r, g, b, a)
            self.colour = { r, g, b, a }
        end,
    }
end

local target = item(true)
local hint = { text = text("spear") }
local highlight = { text = text("") }
local controls = {
    owner = { components = { playercontroller = { controller_target = target } } },
    playeractionhint = { text = text("Move\nInspect\nspear") },
    groundactionhint = hint,
    playeractionhint_itemhighlight = highlight,
    HighlightActionItem = function(self, index, on_target)
        self.native_index = index
        local current_hint = on_target and self.playeractionhint or self.groundactionhint
        local lines = string.split(current_hint.text:GetString(), "\n")
        self.native_item_line = lines[index]
        table.remove(lines, index)
        current_hint.text:SetString(table.concat(lines, "\n"))
        self.native_action_colour = target ~= nil and target:GetIsWet() and native_colour or { 1, 1, 1, 1 }
        self.playeractionhint_itemhighlight.text:SetColour(unpack(self.native_action_colour))
    end,
}
ControllerInfo.InstallControls(controls)
controls:HighlightActionItem(2, false)
assert(controls.native_index == 1, "the native single-line index is clamped with the insertion index")
assert(controls.native_item_line == "spear", "one-line item hint stays at the native index")
assert(hint.text:GetString():find("^quality detail\n按住L1查看详情$"), "details remain after the item line")
assert(highlight.text.colour[1] == native_colour[1], "wet item highlight keeps native wet colour")

target = item(false)
controls.owner.components.playercontroller.controller_target = target
controls.playeractionhint.text:SetString("Move\nInspect\nspear")
controls:HighlightActionItem(3, true)
assert(controls.native_index == 3, "normal multi-line native index remains unchanged")
assert(controls.native_item_line == "spear", "combined ground commands keep the final item index")
assert(controls.playeractionhint.text:GetString():find("^Move\nInspect\nquality detail\n按住L1查看详情$"))
assert(highlight.text.colour[1] == quality_colour[1], "dry item highlight uses quality colour")

target = nil
controls.owner.components.playercontroller.controller_target = nil
controls.groundactionhint.text:SetString("拾取")
controls:HighlightActionItem(1, false)
assert(controls.native_index == 1 and controls.native_item_line == "拾取", "an empty controller target stays native")

TheInput.ControllerAttached = function()
    return false
end
TheInput.IsKeyDown = function()
    return false
end
local world_target = item(true)
world_target.prefab = "spear"
world_target.IsValid = function()
    return true
end
TheInput.GetHUDEntityUnderMouse = function()
    return nil
end
TheInput.GetWorldEntityUnderMouse = function()
    return world_target
end
TheInput.GetScreenPosition = function()
    return { x = 0, y = 0 }
end
local owner = {
    IsActionsVisible = function()
        return true
    end,
    components = {
        playercontroller = {
            UsingMouse = function()
                return true
            end,
            GetHoverTextOverride = function() end,
        },
    },
    HUD = { controls = { GetTooltip = function() end } },
}
local hover_text = text("")
hover_text.Show = function(self)
    self.shown = true
end
local hoverer = {
    owner = owner,
    shown = true,
    text = hover_text,
    OnUpdate = function(self)
        self.str = "Pick up"
        self.text:SetString(self.str)
        self.text:SetColour(unpack(native_colour))
        return "native"
    end,
}
Hover.InstallHoverer(hoverer)
assert(hoverer:OnUpdate(0) == "native")
assert(hover_text:GetString() == "Pick up\nquality detail")
assert(hover_text.colour[1] == native_colour[1], "wet ground text keeps the native wet colour")

world_target = item(false)
world_target.prefab = "spear"
world_target.IsValid = function()
    return true
end
hoverer:OnUpdate(0)
assert(hover_text.colour[1] == quality_colour[1], "dry ground text uses quality colour")
print("Controller details, native line index, and wet colour passed.")
