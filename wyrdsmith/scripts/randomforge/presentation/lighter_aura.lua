local State = require("randomforge/equipment/lighter_state")

local function clear(item)
    local fx = item._rf_lighter_aura
    if fx ~= nil and fx:IsValid() then
        fx:Remove()
    end
    item._rf_lighter_aura = nil
end

local function refresh(item)
    local wearer = State.GetWearer(item)
    if
        State.Record(item) == nil
        or (wearer == nil and item:IsInLimbo())
        or (wearer ~= nil and wearer:HasTag("equipmentmodel"))
    then
        clear(item)
        return
    end

    local fx = item._rf_lighter_aura
    if fx == nil or not fx:IsValid() then
        -- The same world effect Maxwell's magic top hat spawns, independent
        -- of the lighter's skin, held flame, and remaining fuel.
        fx = SpawnPrefab("tophat_shadow_fx")
        item._rf_lighter_aura = fx
    end
    if fx == nil or fx.entity:GetParent() == (wearer or item) then
        return
    end
    if wearer ~= nil then
        fx.entity:SetParent(wearer.entity)
        fx.Follower:FollowSymbol(wearer.GUID, "swap_object", 0, -50, 0)
    else
        fx.Follower:StopFollowing()
        fx.entity:SetParent(item.entity)
        fx.Transform:SetPosition(0, 0, 0)
    end
end

return function(item)
    item:ListenForEvent("randomforge_dirty", refresh)
    item:ListenForEvent("equipped", refresh)
    item:ListenForEvent("unequipped", refresh)
    item:ListenForEvent("enterlimbo", refresh)
    item:ListenForEvent("exitlimbo", refresh)
    item:ListenForEvent("onremove", clear)
end
