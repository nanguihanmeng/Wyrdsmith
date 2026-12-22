local Catalog = require("randomforge/meteors/catalog")
local OreInfo = require("randomforge/presentation/ore_info")
local QualityText = require("randomforge/presentation/quality_text")

local M = {}

local function get_target(hoverer)
    local owner = hoverer.owner
    local controls = owner and owner.HUD and owner.HUD.controls
    local controller = owner and owner.components and owner.components.playercontroller
    if controls == nil or controller == nil then
        return nil
    end
    if controls:GetTooltip() ~= nil then
        local tile = owner._rf_ui_hover_tile
        return tile ~= nil and tile.focus and tile.item or nil
    end
    if TheInput:GetHUDEntityUnderMouse() == nil and controller:GetHoverTextOverride() == nil then
        return TheInput:GetWorldEntityUnderMouse()
    end
end

local function hide(text, state)
    if state.active then
        for _, label in ipairs(state.labels) do
            label:Hide()
        end
        text:SetColour(text:GetColour())
        state.active = false
    end
end

local function layout(text, state, line, first, last, tier, quality_line, grade)
    local lines = {}
    for row in (line .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = row
    end
    local size = text:GetSize()
    local font_size = size / (LOC ~= nil and LOC.GetTextScale() or 1)
    local _, full_height = text:GetRegionSize()
    local line_height = full_height / #lines
    local count = 0
    local function row_layout(row, spans)
        local widths, total = {}, 0
        for index, span in ipairs(spans) do
            count = count + 1
            local label = state.labels[count]
            if label == nil then
                label = text:AddChild(QualityText())
                state.labels[count] = label
            end
            label:SetContent(span[1], span[2], text.font, font_size, text:GetColour(), false)
            label:Show()
            local width = label:GetTextSize()
            widths[index], total = width, total + width
        end
        local left = -total / 2
        local start = count - #spans
        for index, width in ipairs(widths) do
            state.labels[start + index]:SetPosition(left + width / 2, full_height / 2 - (row - 0.5) * line_height, 0)
            left = left + width
        end
    end
    for row, value in ipairs(lines) do
        if row == 1 then
            row_layout(row, { { value:sub(1, first - 1) }, { value:sub(first, last), tier }, { value:sub(last + 1) } })
        elseif quality_line ~= nil and value == quality_line then
            local prefix = value:sub(1, #value - #grade)
            row_layout(row, { { prefix }, { grade, tier } })
        else
            row_layout(row, { { value } })
        end
    end
    for index = count + 1, #state.labels do
        state.labels[index]:Hide()
    end
    state.line, state.first, state.last = line, first, last
    state.font, state.size, state.tier = text.font, size, tier
end

local function update_wave(hoverer, state, dt)
    local text = hoverer.text
    local line = text:GetString()
    if
        not hoverer.shown
        or hoverer.isFE
        or hoverer.forcehide
        or not text.shown
        or type(hoverer.str) ~= "string"
        or type(line) ~= "string"
    then
        hide(text, state)
        return
    end
    local item = get_target(hoverer)
    local tier = item ~= nil and item:IsValid() and Catalog.OreTier(item.prefab)
    if tier ~= 2 and tier ~= 3 then
        hide(text, state)
        return
    end
    local name = item:GetDisplayName()
    local first, last = line:match("^[^\n]*"):find(name, 1, true)
    if first == nil then
        hide(text, state)
        return
    end
    if
        not state.active
        or state.line ~= line
        or state.first ~= first
        or state.last ~= last
        or state.font ~= text.font
        or state.size ~= text:GetSize()
        or state.tier ~= tier
    then
        local prefix, grade = OreInfo.QualityLine(item.prefab)
        layout(text, state, line, first, last, tier, prefix and (prefix .. grade), grade)
    end
    local colour = text:GetColour()
    for _, label in ipairs(state.labels) do
        if label.shown then
            label:UpdateColour(dt, colour)
        end
    end
    -- Preserve native measurement and placement.
    text:SetAlpha(0)
    state.active = true
end

function M.Install(hoverer)
    local state = { labels = {} }
    local update = hoverer.OnUpdate
    hoverer.OnUpdate = function(self, dt, ...)
        local result = update(self, dt, ...)
        update_wave(self, state, dt or 0)
        return result
    end
end

return M
