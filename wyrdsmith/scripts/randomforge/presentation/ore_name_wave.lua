local Catalog = require("randomforge/meteors/catalog")
local Text = require("widgets/text")

local M = {}
local RARE = 2
local MYTHIC = 3
local WAVE_SPEED = 0.3
local WAVE_STEP = 0.15
local FULL_TURN = 2 * math.pi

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
        if state.hints ~= nil then
            state.hints:Hide()
        end
        text:SetColour(text:GetColour())
        state.active = false
    end
end

local function prepare_label(parent, label, font_size, value)
    if label == nil then
        label = parent:AddChild(Text(parent.font, font_size))
        label:SetClickable(false)
    else
        label:SetFont(parent.font)
        label:SetSize(font_size)
    end
    label:SetString(value)
    label:Show()
    return label
end

local function layout(text, state, line, first, last, tier)
    local title, hints = line:match("^([^\n]*)\n(.*)$")
    title = title or line
    local segments = { line:sub(1, first - 1) }
    if tier == RARE then
        segments[#segments + 1] = line:sub(first, last)
    else
        for character in line:sub(first, last):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            segments[#segments + 1] = character
        end
    end
    local last_glyph = #segments
    segments[#segments + 1] = title:sub(last + 1)

    local size = text:GetSize()
    local font_size = size / (LOC ~= nil and LOC.GetTextScale() or 1)
    local widths = {}
    local total = 0
    local title_height = 0
    for index, segment in ipairs(segments) do
        local label = prepare_label(text, state.labels[index], font_size, segment)
        state.labels[index] = label
        local width, height = label:GetRegionSize()
        widths[index] = segment ~= "" and width or 0
        total = total + widths[index]
        title_height = math.max(title_height, height)
    end
    local title_y = 0
    if hints ~= nil and hints ~= "" then
        state.hints = prepare_label(text, state.hints, font_size, hints)
        local _, full_height = text:GetRegionSize()
        local _, hint_height = state.hints:GetRegionSize()
        state.hints:SetPosition(0, (hint_height - full_height) / 2, 0)
        title_y = (full_height - title_height) / 2
    elseif state.hints ~= nil then
        state.hints:Hide()
    end
    local left = -total / 2
    for index, width in ipairs(widths) do
        state.labels[index]:SetPosition(left + width / 2, title_y, 0)
        left = left + width
    end
    for index = #segments + 1, #state.labels do
        state.labels[index]:Hide()
    end
    state.line, state.first, state.last = line, first, last
    state.font, state.size = text.font, size
    state.last_glyph = last_glyph
    state.segments = segments
    state.tier = tier
end

local function animate_line(text, state, line, first, last, dt, tier)
    if
        not state.active
        or state.line ~= line
        or state.first ~= first
        or state.last ~= last
        or state.font ~= text.font
        or state.size ~= text:GetSize()
        or state.tier ~= tier
    then
        layout(text, state, line, first, last, tier)
    end
    state.phase = (state.phase + dt * WAVE_SPEED) % 1
    local colour = text:GetColour()
    state.labels[1]:SetColour(colour)
    state.labels[state.last_glyph + 1]:SetColour(colour)
    if state.hints ~= nil and state.hints.shown then
        state.hints:SetColour(colour)
    end
    if tier == RARE then
        state.labels[2]:SetColour(1, 0.90, 0.55, colour[4])
    else
        local glyph = 0
        for index = 2, state.last_glyph do
            if state.segments[index] == " " or state.segments[index] == "·" then
                state.labels[index]:SetColour(colour)
            else
                local angle = (glyph * WAVE_STEP - state.phase) * FULL_TURN
                state.labels[index]:SetColour(
                    0.79 + 0.21 * math.cos(angle),
                    0.79 + 0.21 * math.cos(angle - FULL_TURN / 3),
                    0.79 + 0.21 * math.cos(angle + FULL_TURN / 3),
                    colour[4]
                )
                glyph = glyph + 1
            end
        end
    end
    -- Keep the native line in place so Hoverer still measures and clamps it.
    text:SetAlpha(0)
    state.active = true
end

local function update_wave(hoverer, state, dt)
    local text = hoverer.text
    local line = hoverer.str
    if
        not hoverer.shown
        or hoverer.isFE
        or hoverer.forcehide
        or not text.shown
        or type(line) ~= "string"
        or text:GetString() ~= line
    then
        hide(text, state)
        return
    end
    local item = get_target(hoverer)
    local tier = item ~= nil and item:IsValid() and Catalog.OreTier(item.prefab)
    if tier ~= RARE and tier ~= MYTHIC then
        hide(text, state)
        return
    end
    local prefix = Catalog.OreNamePrefix(tier)
    local name = item:GetDisplayName()
    local first, last = line:match("^[^\n]*"):find(name, 1, true)
    if first ~= nil and name:sub(1, #prefix) == prefix and #name > #prefix then
        animate_line(text, state, line, first, last, dt or 0, tier)
    else
        hide(text, state)
    end
end

function M.Install(hoverer)
    local state = { labels = {}, phase = 0 }
    local update = hoverer.OnUpdate
    hoverer.OnUpdate = function(self, dt, ...)
        local result = update(self, dt, ...)
        update_wave(self, state, dt)
        return result
    end
end

return M
