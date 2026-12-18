local Image = require("widgets/image")
local Text = require("widgets/text")
local Widget = require("widgets/widget")

local M = {}
local marker_atlas = "images/rf_meteor_map_marker.xml"
local marker_texture = "rf_meteor_map_marker.tex"
local paid_world, paid_player, paid_result

function M.Store(result)
    paid_world, paid_player, paid_result = TheWorld, ThePlayer, result
end

function M.Get()
    return paid_world == TheWorld and paid_player == ThePlayer and paid_result or nil
end

function M.IsLocal(result)
    return result ~= nil and result.local_map == true
end

function M.Attach(screen)
    local result = M.Get()
    if not M.IsLocal(result) or #result.rows == 0 then
        return
    end
    local overlay = screen.minimap:AddChild(Widget("RFMeteorMarkers"))
    overlay:SetHAnchor(ANCHOR_MIDDLE)
    overlay:SetVAnchor(ANCHOR_MIDDLE)
    overlay:SetClickable(false)
    local markers = {}
    for index = 1, #result.rows do
        local marker = overlay:AddChild(Image(marker_atlas, marker_texture))
        marker:SetSize(38, 38)
        marker:SetClickable(false)
        local number = marker:AddChild(Text(UIFONT, 23, tostring(index)))
        number:SetPosition(23, -4)
        number:SetColour(1, 0.89, 0.57, 1)
        number:SetClickable(false)
        markers[index] = marker
    end
    local function position()
        -- Match the current viewport used by native map decorations.
        local width, height = TheSim:GetScreenSize()
        for index, row in ipairs(result.rows) do
            local x, y = screen.minimap:WorldPosToMapPos(row.x, row.z, 0)
            markers[index]:SetPosition(x * width / 2, y * height / 2)
        end
    end
    local update = screen.OnUpdate
    screen.OnUpdate = function(self, dt)
        update(self, dt)
        position()
    end
    position()
end

return M
