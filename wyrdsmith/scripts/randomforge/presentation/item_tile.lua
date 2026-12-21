local Image = require("widgets/image")
local Rules = require("randomforge/equipment/quality_rules")
local State = require("randomforge/equipment/identity_state")
local Glint = require("randomforge/presentation/tile_glint")
local Refine = require("randomforge/refinement/slot_rules")
local WreathRules = require("randomforge/equipment/wreath_rules")

local SLOT_ATLAS = "images/rf_slot_dots.xml"
local EMPTY_SLOT = { 0.72, 0.72, 0.72, 1 }
local MINERAL_COLOURS = {
    { 0.58, 0.88, 0.46, 1 },
    { 0.32, 0.74, 1, 1 },
    { 1, 0.77, 0.29, 1 },
}

-- The native tooltip owns the descriptive text now (D82 adds formatted lines
-- through randomforge/presentation/native_hover).
return function(tile)
    if tile._rf_installed then
        return
    end
    tile._rf_installed = true
    if tile.item.prefab == WreathRules.prefab and tile.ismastersim then
        local refresh = tile.Refresh
        tile.Refresh = function(self, ...)
            refresh(self, ...)
            if self.item._rf_wreath_installed ~= nil then
                self:SetPerishPercent(self.item.components.perishable:GetPercent())
            end
        end
        if tile.item._rf_wreath_installed ~= nil then
            tile:SetPerishPercent(tile.item.components.perishable:GetPercent())
        end
    end
    local bars = {}
    local slots = {}
    local bound, dirty, removed

    local function undo_color()
        if tile._rf_tinted then
            tile.tooltipcolour = tile._rf_under_colour
            tile._rf_tinted, tile._rf_under_colour = nil, nil
        end
    end

    local function unbind()
        if bound ~= nil then
            tile.inst:RemoveEventCallback("randomforge_dirty", dirty, bound)
            tile.inst:RemoveEventCallback("randomforge_history_dirty", dirty, bound)
            tile.inst:RemoveEventCallback("onremove", removed, bound)
        end
        bound = nil
    end

    local function bind()
        local item = tile.item
        if item ~= nil and not item:IsValid() then
            item = nil
        end
        if item == bound then
            return
        end
        unbind()
        undo_color()
        bound = item
        if bound ~= nil then
            tile.inst:ListenForEvent("randomforge_dirty", dirty, bound)
            tile.inst:ListenForEvent("randomforge_history_dirty", dirty, bound)
            tile.inst:ListenForEvent("onremove", removed, bound)
        end
    end

    local function render()
        local q, s = State.Read(tile.item)
        local equipment = q ~= nil and tile.item._rf_remnant_source == nil
        if equipment then
            Glint.Refresh(tile, q, s)
        else
            Glint.Stop(tile)
        end
        local count = equipment and State.ReadRefineSlots(tile.item) or 0
        for index = 1, count do
            local dot = slots[index]
            if dot == nil then
                dot = tile:AddChild(Image())
                dot:SetPosition(-25, 14 - (index - 1) * 10)
                dot:SetClickable(false)
                slots[index] = dot
                tile._rf_slots = slots
            end
            local profile = Refine.Get(State.ReadRefine(tile.item, index))
            local tex = profile ~= nil and "slot_filled.tex" or "slot_empty.tex"
            if dot.texture ~= tex then
                dot:SetTexture(SLOT_ATLAS, tex)
                dot:SetSize(9, 9)
            end
            dot:SetTint(unpack(profile ~= nil and MINERAL_COLOURS[profile.quality] or EMPTY_SLOT))
            dot:Show()
        end
        for index = count + 1, #slots do
            slots[index]:Hide()
        end
        if equipment and #bars == 0 then
            for i = 1, 10 do
                local bar = tile:AddChild(Image("images/ui.xml", "white.tex"))
                bar:SetSize(2, 9)
                bar:SetPosition(-18 + (i - 1) * 4, 24, 0)
                bar:SetClickable(false)
                bars[i] = bar
            end
            tile._rf_bars = bars
        end
        for i, bar in ipairs(bars) do
            if equipment and i <= s then
                bar:SetTint(unpack(Rules.StrengthColor(s)))
                bar:Show()
            else
                bar:Hide()
            end
        end
        if q ~= nil then
            tile._rf_under_colour = tile.tooltipcolour
            tile._rf_tinted = true
            tile:SetTooltipColour(unpack(Rules.qualities[q].color))
        end
    end

    -- D82 keeps the native GetDescriptionString/action hints and lets
    -- randomforge/presentation/native_hover insert its formatted lines on top of them.

    local tooltip = tile.UpdateTooltip
    tile.UpdateTooltip = function(self, ...)
        undo_color()
        bind()
        if tooltip ~= nil then
            tooltip(self, ...)
        end
        render()
    end

    dirty = function()
        tile:UpdateTooltip()
    end
    removed = function()
        unbind()
        tile:UpdateTooltip()
    end

    local gain, lose = tile.OnGainFocus, tile.OnLoseFocus
    tile.OnGainFocus = function(self, ...)
        if ThePlayer ~= nil then
            ThePlayer._rf_ui_hover_item = self.item
            ThePlayer._rf_ui_hover_tile = self
        end
        if gain ~= nil then
            return gain(self, ...)
        end
        self:UpdateTooltip()
    end
    tile.OnLoseFocus = function(self, ...)
        if
            ThePlayer ~= nil
            and (
                ThePlayer._rf_ui_hover_tile == self
                or (ThePlayer._rf_ui_hover_tile == nil and ThePlayer._rf_ui_hover_item == self.item)
            )
        then
            ThePlayer._rf_ui_hover_item = nil
            ThePlayer._rf_ui_hover_tile = nil
        end
        if lose ~= nil then
            return lose(self, ...)
        end
    end

    tile.inst:ListenForEvent("onremove", function()
        if
            ThePlayer ~= nil
            and (
                ThePlayer._rf_ui_hover_tile == tile
                or (ThePlayer._rf_ui_hover_tile == nil and ThePlayer._rf_ui_hover_item == tile.item)
            )
        then
            ThePlayer._rf_ui_hover_item = nil
            ThePlayer._rf_ui_hover_tile = nil
        end
        Glint.Stop(tile)
        unbind()
        undo_color()
    end)

    bind()
    tile:UpdateTooltip()
end
