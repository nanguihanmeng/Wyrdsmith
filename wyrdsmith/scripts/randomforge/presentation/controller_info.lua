local Hover = require("randomforge/presentation/native_hover")
local Ledger = require("randomforge/presentation/ledger_client")
local Rules = require("randomforge/equipment/quality_rules")
local OreInfo = require("randomforge/presentation/ore_info")
local TextFor = require("randomforge/language").Text

local M = {}

local function is_wet(item)
    return item ~= nil and type(item.GetIsWet) == "function" and item:GetIsWet()
end

local function describe(item)
    if item == nil or (type(item.IsValid) == "function" and not item:IsValid()) then
        return nil
    end
    if OreInfo.IsOre(item.prefab) then
        if not Hover.Expanded() then
            return nil, nil, true
        end
        return OreInfo.Describe(item.prefab), nil, true
    end
    local block, quality, _, _, _, expanded = Hover.FormatItem(item, true)
    if block == nil or block == "" then
        return nil
    end
    if not expanded then
        local button = TheInput:GetLocalizedControl(TheInput:GetControllerID(), CONTROL_CAM_AND_INV_MODIFIER)
        block = block .. "\n" .. TextFor("按住%s查看详情", "Hold %s for details"):format(button)
    end
    local quality_rule = Rules.qualities[quality]
    return block, quality_rule ~= nil and quality_rule.color or nil, false
end

local function fit_inventory_hint(bar, destination)
    local hint = bar.actionstring
    local shift = destination ~= nil and (destination.x - hint:GetPosition().x) * hint.parent:GetScale().x or 0
    local lines = { bar.actionstringtitle, bar.actionstringbody }
    local left, right = math.huge, -math.huge
    for _, text in ipairs(lines) do
        local width = text:GetRegionSize() * text:GetScale().x
        local center = text:GetWorldPosition().x + shift
        left = math.min(left, center - width / 2)
        right = math.max(right, center + width / 2)
    end
    local screen_width = TheSim:GetScreenSize()
    -- Leave room for the side HUD when the native tooltip grows beyond its slot.
    local margin = screen_width * 0.05
    local min_shift, max_shift = margin - left, screen_width - margin - right
    local correction = math.max(min_shift, math.min(max_shift, 0))
    if min_shift > max_shift then
        correction = (min_shift + max_shift) / 2
    end
    if correction ~= 0 then
        local offset = correction / hint:GetScale().x
        for _, text in ipairs(lines) do
            local position = text:GetPosition()
            text:SetPosition(position.x + offset, position.y, position.z)
        end
    end
end

function M.InstallInventory(bar)
    local description = bar.GetDescriptionString
    local set_colour = bar.SetTooltipColour
    local colour, focused_item, has_details
    bar.GetDescriptionString = function(self, item)
        colour = nil
        has_details = false
        local native = description(self, item)
        if not TheInput:ControllerAttached() or not (self.open or self.actionstring.shown) then
            focused_item = nil
            return native
        end
        local block, is_ore
        block, colour, is_ore = describe(item)
        if block ~= nil then
            has_details = true
            local rank = not is_ore and Ledger.ControllerRankLine(item, focused_item ~= item) or nil
            focused_item = item
            return native .. "\n" .. block .. (rank ~= nil and "\n" .. rank or "")
        end
        focused_item = nil
        return native
    end
    bar.SetTooltipColour = function(self, ...)
        if colour ~= nil and TheInput:ControllerAttached() and not is_wet(focused_item) then
            return set_colour(self, unpack(colour))
        end
        return set_colour(self, ...)
    end
    local hint = bar.actionstring
    local move_to, update_cursor_text = hint.MoveTo, bar.UpdateCursorText
    local destination
    hint.MoveTo = function(self, start, target, ...)
        destination = target
        return move_to(self, start, target, ...)
    end
    bar.UpdateCursorText = function(self, ...)
        destination = nil
        has_details = false
        local result = update_cursor_text(self, ...)
        if has_details and hint.shown then
            fit_inventory_hint(self, destination)
        end
        return result
    end
end

function M.InstallControls(controls)
    local highlight = controls.HighlightActionItem
    controls.HighlightActionItem = function(self, index, on_target)
        local colour, target
        local highlight_index = index
        if index ~= nil and TheInput:ControllerAttached() then
            target = self.owner.components.playercontroller.controller_target
            local block
            if target ~= nil then
                block, colour = describe(target)
            end
            if block ~= nil then
                local item_index = index
                local hint = on_target and self.playeractionhint or self.groundactionhint
                local lines = string.split(hint.text:GetString(), "\n")
                -- The native highlight separates the item name from the other lines.
                item_index = math.max(1, math.min(item_index, #lines))
                highlight_index = item_index
                table.insert(lines, item_index + 1, block)
                hint.text:SetString(table.concat(lines, "\n"))
            end
        end
        highlight(self, highlight_index, on_target)
        if colour ~= nil and not is_wet(target) then
            self.playeractionhint_itemhighlight.text:SetColour(unpack(colour))
        end
    end
end

return M
