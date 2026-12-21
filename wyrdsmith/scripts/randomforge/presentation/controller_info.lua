local Hover = require("randomforge/presentation/native_hover")
local Ledger = require("randomforge/presentation/ledger_client")
local Rules = require("randomforge/equipment/quality_rules")
local TextFor = require("randomforge/language").Text

local M = {}

local function describe(item)
    local block, quality, _, _, _, expanded = Hover.FormatItem(item, true)
    if block == nil or block == "" then
        return nil
    end
    if not expanded then
        local button = TheInput:GetLocalizedControl(TheInput:GetControllerID(), CONTROL_CAM_AND_INV_MODIFIER)
        block = block .. "\n" .. TextFor("按住%s查看详情", "Hold %s for details"):format(button)
    end
    return block, Rules.qualities[quality].color
end

function M.InstallInventory(bar)
    local description = bar.GetDescriptionString
    local set_colour = bar.SetTooltipColour
    local colour, focused_item
    bar.GetDescriptionString = function(self, item)
        colour = nil
        local native = description(self, item)
        if not TheInput:ControllerAttached() or not (self.open or self.actionstring.shown) then
            focused_item = nil
            return native
        end
        local block
        block, colour = describe(item)
        if block ~= nil then
            local rank = Ledger.ControllerRankLine(item, focused_item ~= item)
            focused_item = item
            return native .. "\n" .. block .. (rank ~= nil and "\n" .. rank or "")
        end
        focused_item = nil
        return native
    end
    bar.SetTooltipColour = function(self, ...)
        if colour ~= nil and TheInput:ControllerAttached() then
            return set_colour(self, unpack(colour))
        end
        return set_colour(self, ...)
    end
end

function M.InstallControls(controls)
    local highlight = controls.HighlightActionItem
    controls.HighlightActionItem = function(self, index, on_target)
        local colour
        if index ~= nil and TheInput:ControllerAttached() then
            local block
            block, colour = describe(self.owner.components.playercontroller.controller_target)
            if block ~= nil then
                local hint = on_target and self.playeractionhint or self.groundactionhint
                local lines = string.split(hint.text:GetString(), "\n")
                -- The native highlight separates the item name from the other lines.
                table.insert(lines, index + 1, block)
                hint.text:SetString(table.concat(lines, "\n"))
            end
        end
        highlight(self, index, on_target)
        if colour ~= nil then
            self.playeractionhint_itemhighlight.text:SetColour(unpack(colour))
        end
    end
end

return M
