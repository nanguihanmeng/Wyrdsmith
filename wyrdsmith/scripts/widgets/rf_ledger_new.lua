local UIAnim = require("widgets/uianim")

return function(tile)
    local flash = tile:AddChild(UIAnim())
    local anim = flash:GetAnimState()
    anim:SetBank("cookbook_newrecipe")
    anim:SetBuild("cookbook_newrecipe")
    anim:PlayAnimation("anim", true)
    anim:SetDeltaTimeMultiplier(1.25)
    flash:SetScale(0.5)
    flash:SetPosition(28, 29)
    flash:SetClickable(false)
    flash:Hide()
    return flash
end
