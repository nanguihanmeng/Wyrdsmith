local Widget = require("widgets/widget")
local Text = require("widgets/text")

-- A single line of text. The caller owns placement and supplies the quality.
local QualityText = Class(Widget, function(self)
    Widget._ctor(self, "QualityText")
    self.labels = {}
    self.phase = 0
end)

local function characters(value)
    return value:gmatch("[%z\1-\127\194-\244][\128-\191]*")
end

-- SetContent(value, tier, font, size, colour, animate_self) sets one line.
-- Tier 1 uses colour (white by default), 2 is pale yellow, 3 is animated.
-- Pass animate_self=true for a standalone widget. A host that owns the
-- update loop can call UpdateColour(dt, colour) instead.
-- Example: widget:SetContent("「神品」", 3, CHATFONT, 20, nil, true)
function QualityText:SetContent(value, tier, font, size, colour, animate_self)
    value = value or ""
    local rebuild = self.value ~= value or self.tier ~= tier or self.font ~= font or self.size ~= size
    self.colour = colour or { 1, 1, 1, 1 }
    self.animate_self = animate_self == true
    if rebuild then
        local segments = {}
        if tier == 3 then
            for character in characters(value) do
                segments[#segments + 1] = character
            end
        else
            segments[1] = value
        end
        local widths, width, height = {}, 0, 0
        for index, segment in ipairs(segments) do
            local label = self.labels[index]
            if label == nil then
                label = self:AddChild(Text(font, size))
                label:SetClickable(false)
                self.labels[index] = label
            end
            label:SetFont(font)
            label:SetSize(size)
            label:SetString(segment)
            label:Show()
            local w, h = label:GetRegionSize()
            widths[index] = segment ~= "" and w or 0
            width = width + widths[index]
            height = math.max(height, h)
        end
        for index = #segments + 1, #self.labels do
            self.labels[index]:Hide()
        end
        local left = -width / 2
        for index, w in ipairs(widths) do
            self.labels[index]:SetPosition(left + w / 2, 0, 0)
            left = left + w
        end
        self.value, self.tier, self.font, self.size = value, tier, font, size
        self.segments, self.width, self.height = segments, width, height
    end
    if self.animate_self and tier == 3 then
        self:StartUpdating()
    else
        self:StopUpdating()
    end
    self:UpdateColour(0, self.colour)
end

function QualityText:GetTextSize()
    return self.width or 0, self.height or 0
end

function QualityText:UpdateColour(dt, colour)
    self.colour = colour or self.colour or { 1, 1, 1, 1 }
    local alpha = self.colour[4] or 1
    self.phase = (self.phase + (dt or 0) * 0.3) % 1
    local glyph = 0
    for index, segment in ipairs(self.segments or {}) do
        local label = self.labels[index]
        if self.tier == 2 then
            label:SetColour(1, 0.90, 0.55, alpha)
        elseif self.tier == 3 and segment ~= " " and segment ~= "·" then
            local turn = 2 * math.pi
            local angle = (glyph * 0.15 - self.phase) * turn
            label:SetColour(
                0.79 + 0.21 * math.cos(angle),
                0.79 + 0.21 * math.cos(angle - turn / 3),
                0.79 + 0.21 * math.cos(angle + turn / 3),
                alpha
            )
            glyph = glyph + 1
        else
            label:SetColour(self.colour)
        end
    end
end

function QualityText:OnUpdate(dt)
    if self.animate_self then
        self:UpdateColour(dt)
    end
end

return QualityText
