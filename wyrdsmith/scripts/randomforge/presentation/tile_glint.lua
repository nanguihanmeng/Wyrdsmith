local Image = require("widgets/image")
local M = {}
function M.Stop(tile)
    local root = tile._rf_glint
    if root == nil then
        return
    end
    root:StopUpdating()
    for _, ray in ipairs(root.rays) do
        ray:Hide()
    end
    root.active = false
end
function M.Refresh(tile, q, s)
    if q ~= 8 or s ~= 10 then
        M.Stop(tile)
        return
    end
    local root = tile._rf_glint
    if root == nil then
        root = tile:AddChild(Image("images/ui.xml", "white.tex"))
        root:SetSize(0, 0)
        root:SetClickable(false)
        root.rays = {}
        for i = 1, 4 do
            local ray = root:AddChild(Image("images/ui.xml", "white.tex"))
            ray:SetSize(i <= 2 and 1 or 0.7, i <= 2 and 7 or 4)
            ray:SetRotation((i - 1) * 45)
            ray:SetClickable(false)
            ray:Hide()
            root.rays[i] = ray
        end
        root.OnUpdate = function(self, dt)
            if tile.item ~= self.item or not self.item:IsValid() then
                M.Stop(tile)
                return
            end
            -- Tags can change without identity dirty (e.g. native armor repair).
            -- Keep the qualified tile awake, hidden, so repair resumes on its own.
            if self.item:HasTag("broken") then
                for _, ray in ipairs(self.rays) do
                    ray:Hide()
                end
                return
            end
            self.elapsed = self.elapsed + dt
            -- Native percent text is centred at (5,-17). Stay above it and below bars.
            local t = self.elapsed % 6
            if t > 0.8 then
                for _, ray in ipairs(self.rays) do
                    ray:Hide()
                end
            else
                local p = t / 0.8
                self:SetPosition(26, 12 - 4 * p, 0)
                local alpha = 0.38 * math.sin(math.pi * p)
                for _, ray in ipairs(self.rays) do
                    ray:SetTint(1, 0.86, 0.57, alpha)
                    ray:Show()
                end
            end
        end
        tile._rf_glint = root
    end
    if root.active and root.item == tile.item then
        return
    end
    root.item, root.active = tile.item, true
    root.elapsed = ((tile.item.GUID or 0) % 17) / 3
    root:StartUpdating()
end
return M
